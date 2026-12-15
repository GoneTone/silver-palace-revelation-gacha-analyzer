use crate::frb_generated::StreamSink;
use crate::{ca, cert_store, mitm, sys_proxy};
use anyhow::{anyhow, Result};
use flutter_rust_bridge::frb;
use once_cell::sync::Lazy;
use std::net::SocketAddr;
use std::sync::Mutex;

/// 主程式 hudsucker MITM 監聽位址。
const PROXY_ADDR: &str = "127.0.0.1:18090";

/// 攔到的破幕紀錄入口頁（`GET /gacha/redirect`，狀態 200）。
#[derive(Clone)]
#[frb]
pub struct CapturedRedirect {
    /// 入口頁完整網址，query 含 `pool_id`、`role_id`、`lang` 等；Rust 端不印。
    pub url: String,
    /// 解壓後的 HTML，含單池 `GACHA_ACCESS_TOKEN`；Rust 端絕不印其原文。
    pub html: String,
    /// 攔到的時間（Unix 毫秒）。
    pub timestamp_ms: i64,
}

/// 擷取會話；欄位依宣告順序 drop：先停 MITM，再還原系統代理。
struct Session {
    /// drop 時 MITM graceful shutdown。
    _mitm: mitm::MitmServerGuard,
    /// drop 時把系統代理還原成擷取前的設定。
    _proxy: sys_proxy::SysProxyGuard,
}

static SESSION: Lazy<Mutex<Option<Session>>> = Lazy::new(|| Mutex::new(None));

/// 啟動捕獲會話；啟動失敗以 stream 錯誤事件回報，函式本身一律回 Ok。
pub fn start_capture(sink: StreamSink<CapturedRedirect>) -> Result<()> {
    // FRB 產生的 Dart 端以 unawaited 呼叫本函式，回傳 Err 只會變成 Zone uncaught、呼叫端收不到；
    // 改送進 stream。外層持有的 sink clone 讓 stream 在送出錯誤前不會因 mitm drop 而先關閉。
    if let Err(e) = start_session(sink.clone()) {
        let _ = sink.add_error(e);
    }
    Ok(())
}

/// 依序備妥 CA、安裝憑證、bind 監聽埠、起 MITM、改系統代理，全部成功才登記為目前會話；
/// 失敗訊息以 `<code>: <原因>` 開頭，供 Dart 對應錯誤訊息。
fn start_session(sink: StreamSink<CapturedRedirect>) -> Result<()> {
    let mut guard = SESSION.lock().unwrap_or_else(|e| e.into_inner());
    if guard.is_some() {
        return Err(anyhow!("capture already running"));
    }

    crate::api::logging::init_tracing_once();

    let root = ca::load_or_generate().map_err(|e| tag("start_failed", e))?;
    cert_store::install_to_current_user_root(&root.cert_der)
        .map_err(|e| tag("cert_install_failed", e))?;

    let addr: SocketAddr = PROXY_ADDR
        .parse()
        .map_err(|e| tag("start_failed", anyhow!("{e}")))?;
    let listener = mitm::bind_listener(addr).map_err(|e| tag(bind_error_code(&e), e.into()))?;
    let mitm = mitm::start(listener, &root.cert_pem, &root.key_pem, sink)
        .map_err(|e| tag("start_failed", e))?;

    let proxy = sys_proxy::apply(PROXY_ADDR).map_err(|e| tag("proxy_apply_failed", e))?;

    *guard = Some(Session {
        _mitm: mitm,
        _proxy: proxy,
    });
    Ok(())
}

/// 在錯誤前加上原因代碼，訊息成為 `<code>: <原因鏈>`。
pub(crate) fn tag(code: &str, e: anyhow::Error) -> anyhow::Error {
    anyhow!("{code}: {e:#}")
}

/// bind 失敗的原因代碼：埠被佔用為 `port_in_use`，其他為 `start_failed`。
pub(crate) fn bind_error_code(e: &std::io::Error) -> &'static str {
    if e.kind() == std::io::ErrorKind::AddrInUse {
        "port_in_use"
    } else {
        "start_failed"
    }
}

/// 停止擷取：drop 目前會話，回傳時系統代理已還原。
pub fn stop_capture() -> Result<()> {
    let mut guard = SESSION.lock().unwrap_or_else(|e| e.into_inner());
    *guard = None;
    Ok(())
}

/// 還原上次擷取中途結束時殘留的系統代理，回傳是否動到 registry。
pub fn cleanup_stale_proxy() -> Result<bool> {
    crate::api::logging::init_tracing_once();
    sys_proxy::cleanup_stale(PROXY_ADDR)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tag_prefixes_code() {
        assert_eq!(
            tag("cert_install_failed", anyhow!("boom")).to_string(),
            "cert_install_failed: boom"
        );
    }
}
