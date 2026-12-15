use crate::api::capture::CapturedRedirect;
use crate::frb_generated::StreamSink;
use anyhow::{Context, Result};
use bytes::Bytes;
use http_body_util::BodyExt;
use hudsucker::{
    certificate_authority::RcgenAuthority,
    decode_response,
    hyper::{
        header::{CONTENT_ENCODING, CONTENT_LENGTH},
        HeaderMap, Method, Request, Response, StatusCode, Uri,
    },
    rcgen::{Issuer, KeyPair},
    rustls::{crypto::aws_lc_rs, ClientConfig},
    Body, HttpContext, HttpHandler, Proxy, RequestOrResponse,
};
use hyper_rustls::{ConfigBuilderExt, HttpsConnectorBuilder};
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::watch;

/// 白銀之城抽卡網域的共同結尾，例如 `pd-release-asia-gacha.silverpalacegame.com`。
const GACHA_HOST_SUFFIX: &str = "-gacha.silverpalacegame.com";

/// 破幕紀錄入口頁的 path（精確等值）。
const REDIRECT_PATH: &str = "/gacha/redirect";

/// MITM 執行緒的拆除把手；drop 時通知關閉並等執行緒結束。
pub struct MitmServerGuard {
    /// 拆除訊號：drop 時 send(true)，同時觸發 hudsucker graceful shutdown 與 thread block_on。
    shutdown_tx: Option<watch::Sender<bool>>,
    /// MITM runtime 所在的執行緒。
    handle: Option<std::thread::JoinHandle<()>>,
}

impl Drop for MitmServerGuard {
    fn drop(&mut self) {
        if let Some(tx) = self.shutdown_tx.take() {
            let _ = tx.send(true);
        }
        // join 有界：thread 收到訊號後以 shutdown_timeout(2s) 強制結束 runtime。
        if let Some(h) = self.handle.take() {
            tracing::info!(target: "mitm", "joining mitm runtime thread");
            let _ = h.join();
            tracing::info!(target: "mitm", "mitm runtime thread joined");
        }
    }
}

/// host（不分大小寫）是否為白銀之城抽卡網域：以 `-gacha.silverpalacegame.com` 結尾，前綴非空且不含 `.`。
fn is_gacha_host(host: &str) -> bool {
    host.to_ascii_lowercase()
        .strip_suffix(GACHA_HOST_SUFFIX)
        .is_some_and(|prefix| !prefix.is_empty() && !prefix.contains('.'))
}

/// 是否為要攔的破幕紀錄入口：GET＋抽卡網域＋path 剛好是 `/gacha/redirect`。
fn is_redirect_request(method: &Method, uri: &Uri) -> bool {
    method == Method::GET && uri.host().is_some_and(is_gacha_host) && uri.path() == REDIRECT_PATH
}

/// 同步 bind 本機回環位址上由系統配發的空閒連接埠並設成 non-blocking；
/// 不用固定埠，避開被其他程式佔用或落在 Windows（Hyper-V、WSL）保留範圍的情況。
pub(crate) fn bind_listener() -> std::io::Result<std::net::TcpListener> {
    let listener = std::net::TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, 0))?;
    listener.set_nonblocking(true)?;
    Ok(listener)
}

/// 原始 body 讀不出來時回給遊戲的空回應：拿掉長度與壓縮標頭，避免與空 body 對不上。
fn empty_body_response(mut parts: hudsucker::hyper::http::response::Parts) -> Response<Body> {
    parts.headers.remove(CONTENT_LENGTH);
    parts.headers.remove(CONTENT_ENCODING);
    Response::from_parts(parts, Body::empty())
}

/// 依回應的 `Content-Encoding` 解壓原始 bytes，回傳 HTML 字串；不認得的編碼回 `Err`。
async fn read_redirect_html(status: StatusCode, headers: &HeaderMap, raw: Bytes) -> Result<String> {
    let mut res = Response::new(Body::from(raw));
    *res.status_mut() = status;
    *res.headers_mut() = headers.clone();
    let bytes = decode_response(res)
        .context("decode redirect response failed")?
        .into_body()
        .collect()
        .await
        .context("collect decoded redirect body failed")?
        .to_bytes();
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}

// hudsucker 對每個請求 `self.clone().proxy(req)`，同一份副本先 handle_request 再 handle_response
// （hudsucker-0.25.0/src/proxy/internal.rs 的 serve_stream 與 proxy），所以普通欄位就能把請求和回應對上。
/// 攔下破幕紀錄入口頁的 handler；每個請求各用一份副本。
#[derive(Clone)]
struct LogHandler {
    /// 攔到的入口頁送往 Dart 的 stream。
    sink: StreamSink<CapturedRedirect>,
    /// 本副本的請求是入口頁時記下其 URI，等回應時取用。
    redirect_uri: Option<Uri>,
}

impl HttpHandler for LogHandler {
    async fn should_intercept_connect(&mut self, _ctx: &HttpContext, req: &Request<Body>) -> bool {
        req.uri().host().is_some_and(is_gacha_host)
    }

    async fn handle_request(
        &mut self,
        _ctx: &HttpContext,
        req: Request<Body>,
    ) -> RequestOrResponse {
        if is_redirect_request(req.method(), req.uri()) {
            self.redirect_uri = Some(req.uri().clone());
        }
        req.into()
    }

    async fn handle_response(&mut self, _ctx: &HttpContext, res: Response<Body>) -> Response<Body> {
        let Some(uri) = self.redirect_uri.take() else {
            return res;
        };
        let host = uri.host().unwrap_or("");
        let path = uri.path();
        let status = res.status();
        if status != StatusCode::OK {
            tracing::info!(target: "mitm", "redirect not captured host={host} path={path} status={status}");
            return res;
        }

        let (parts, body) = res.into_parts();
        let raw = match body.collect().await {
            Ok(collected) => collected.to_bytes(),
            Err(e) => {
                tracing::warn!(target: "mitm", "read redirect body failed host={host} path={path}: {e}");
                return empty_body_response(parts);
            }
        };
        match read_redirect_html(parts.status, &parts.headers, raw.clone()).await {
            Ok(html) => {
                tracing::info!(
                    target: "mitm",
                    "redirect captured host={host} path={path} status={status} body_len={}",
                    raw.len()
                );
                let _ = self.sink.add(CapturedRedirect {
                    url: uri.to_string(),
                    html,
                    timestamp_ms: chrono::Utc::now().timestamp_millis(),
                });
            }
            Err(e) => {
                tracing::warn!(target: "mitm", "decode redirect body failed host={host} path={path}: {e:#}");
            }
        }
        // 不論解析成敗，遊戲都拿到原始（未解壓）的回應。
        Response::from_parts(parts, Body::from(raw))
    }
}

/// 在已 bind 好的 [listener] 上啟動 MITM，只解密抽卡網域；回傳的 guard drop 時有界關閉。
pub fn start(
    listener: std::net::TcpListener,
    cert_pem: &str,
    key_pem: &str,
    sink: StreamSink<CapturedRedirect>,
) -> Result<MitmServerGuard> {
    let key_pair = KeyPair::from_pem(key_pem).context("rcgen KeyPair::from_pem failed")?;
    let issuer =
        Issuer::from_ca_cert_pem(cert_pem, key_pair).context("Issuer::from_ca_cert_pem failed")?;

    let provider = aws_lc_rs::default_provider();
    let ca = RcgenAuthority::new(issuer, 1_000, provider);

    // with_http_connector lets us supply a ClientConfig with ALPN h2 + http/1.1
    // (the default with_rustls_connector skips ALPN, breaking h2-only servers).
    let tls_config = ClientConfig::builder_with_provider(Arc::new(aws_lc_rs::default_provider()))
        .with_safe_default_protocol_versions()
        .context("rustls ClientConfig: no supported protocol versions")?
        .with_webpki_roots()
        .with_no_client_auth();

    let https_connector = HttpsConnectorBuilder::new()
        .with_tls_config(tls_config)
        .https_or_http()
        .enable_http1()
        .enable_http2()
        .build();

    let rt = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .context("build tokio runtime for mitm failed")?;
    let listener = {
        let _guard = rt.enter();
        tokio::net::TcpListener::from_std(listener).context("register mitm listener failed")?
    };

    // 單一拆除訊號：graceful shutdown future 與 thread 的 block_on 各持一個 receiver，一次觸發兩邊。
    let (shutdown_tx, shutdown_rx) = watch::channel(false);
    let mut graceful_rx = shutdown_rx.clone();
    let mut block_rx = shutdown_rx;

    let handler = LogHandler {
        sink,
        redirect_uri: None,
    };
    let proxy = Proxy::builder()
        .with_listener(listener)
        .with_ca(ca)
        .with_http_connector(https_connector)
        .with_http_handler(handler)
        .with_graceful_shutdown(async move {
            let _ = graceful_rx.wait_for(|stop| *stop).await;
        })
        .build()
        .context("hudsucker proxy build failed")?;

    rt.spawn(async move {
        if let Err(e) = proxy.start().await {
            tracing::error!(target: "mitm", "mitm proxy stopped: {e}");
        }
    });

    let handle = std::thread::spawn(move || {
        rt.block_on(async move {
            let _ = block_rx.wait_for(|stop| *stop).await;
        });
        tracing::info!(target: "mitm", "mitm teardown requested, forcing runtime shutdown");
        // 給進行中的連線最多 2 秒；逾時強制結束 runtime，讓 drop 的 join 必定有界。
        rt.shutdown_timeout(Duration::from_secs(2));
        tracing::info!(target: "mitm", "mitm runtime shut down");
    });

    Ok(MitmServerGuard {
        shutdown_tx: Some(shutdown_tx),
        handle: Some(handle),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use hudsucker::hyper::header::{HeaderValue, CONTENT_TYPE};

    #[test]
    fn gacha_host_matches_region_subdomains() {
        for h in [
            "pd-release-asia-gacha.silverpalacegame.com",
            "PD-Release-Asia-Gacha.SilverPalaceGame.com",
        ] {
            assert!(is_gacha_host(h), "{h}");
        }
    }

    #[test]
    fn gacha_host_rejects_spoofs() {
        for h in [
            "evil-gacha.silverpalacegame.com.attacker",
            "x-gacha.silverpalacegame.comevil.com",
            "gacha.silverpalacegame.com",
            "-gacha.silverpalacegame.com",
            "a.b-gacha.silverpalacegame.com",
            "silverpalacegame.com",
            "www.google.com",
        ] {
            assert!(!is_gacha_host(h), "{h}");
        }
    }

    #[test]
    fn redirect_request_requires_get_and_exact_path() {
        let ok: Uri =
            "https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect?pool_id=1001"
                .parse()
                .unwrap();
        assert!(is_redirect_request(&Method::GET, &ok));
        assert!(!is_redirect_request(&Method::POST, &ok));
        // HTTP/1.1 經 CONNECT 進來時，hudsucker 用 CONNECT 的 authority 改寫 URI，會帶 :443。
        let with_port: Uri =
            "https://pd-release-asia-gacha.silverpalacegame.com:443/gacha/redirect?pool_id=1001"
                .parse()
                .unwrap();
        assert!(is_redirect_request(&Method::GET, &with_port));
        for url in [
            "https://pd-release-asia-gacha.silverpalacegame.com/gacha/redirect/x",
            "https://pd-release-asia-gacha.silverpalacegame.com/server/index.php/gacha/get_list",
            "https://evil-gacha.silverpalacegame.com.attacker/gacha/redirect",
        ] {
            assert!(
                !is_redirect_request(&Method::GET, &url.parse().unwrap()),
                "{url}"
            );
        }
    }

    #[test]
    fn connect_authority_host_is_matched() {
        let uri: Uri = "pd-release-asia-gacha.silverpalacegame.com:443"
            .parse()
            .unwrap();
        assert!(uri.host().is_some_and(is_gacha_host));
    }

    #[test]
    fn bind_listener_gets_a_free_loopback_port_each_time() {
        let a = bind_listener().unwrap();
        let b = bind_listener().unwrap();
        let (a, b) = (a.local_addr().unwrap(), b.local_addr().unwrap());
        assert!(a.ip().is_loopback() && b.ip().is_loopback());
        assert_ne!(a.port(), 0);
        assert_ne!(a.port(), b.port());
    }

    #[test]
    fn empty_body_response_drops_length_and_encoding() {
        let mut res = Response::new(Body::empty());
        res.headers_mut()
            .insert(CONTENT_ENCODING, HeaderValue::from_static("gzip"));
        res.headers_mut()
            .insert(CONTENT_LENGTH, HeaderValue::from_static("1011"));
        res.headers_mut()
            .insert(CONTENT_TYPE, HeaderValue::from_static("text/html"));
        let (parts, _) = res.into_parts();
        let out = empty_body_response(parts);
        assert!(out.headers().get(CONTENT_ENCODING).is_none());
        assert!(out.headers().get(CONTENT_LENGTH).is_none());
        assert_eq!(out.headers().get(CONTENT_TYPE).unwrap(), "text/html");
    }

    #[tokio::test]
    async fn read_redirect_html_passes_identity_body() {
        let html = r#"<script>window.GACHA_ACCESS_TOKEN = "t";</script>"#;
        let got = read_redirect_html(StatusCode::OK, &HeaderMap::new(), Bytes::from(html))
            .await
            .unwrap();
        assert_eq!(got, html);
    }

    #[tokio::test]
    async fn read_redirect_html_errors_on_unknown_encoding() {
        let mut headers = HeaderMap::new();
        headers.insert(CONTENT_ENCODING, HeaderValue::from_static("x-unknown"));
        assert!(
            read_redirect_html(StatusCode::OK, &headers, Bytes::from_static(b"abc"))
                .await
                .is_err()
        );
    }
}
