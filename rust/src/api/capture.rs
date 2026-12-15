use crate::frb_generated::StreamSink;
use crate::{ca, cert_store, mitm};
use anyhow::{anyhow, Result};
use flutter_rust_bridge::frb;
use once_cell::sync::Lazy;
use std::net::SocketAddr;
use std::sync::Mutex;

/// 主程式 hudsucker MITM 監聽位址。
const PROXY_ADDR: &str = "127.0.0.1:18080";

#[derive(Clone)]
#[frb]
pub struct CapturedRequest {
    pub method: String,
    pub url: String,
    pub host: String,
    pub timestamp_ms: i64,
    /// 攔到的 POST 請求 body 原文（JSON 字串）。鳴潮喚取憑證在此（playerId 等），
    /// Dart 端用 `GachaCredential.fromCapturedBody` 解析；Rust 端絕不印其原文。
    pub body: String,
}

struct Session {
    /// drop 時 MITM graceful shutdown。
    _mitm: mitm::MitmServerGuard,
}

static SESSION: Lazy<Mutex<Option<Session>>> = Lazy::new(|| Mutex::new(None));

/// 啟動捕獲會話；啟動失敗以 stream 錯誤事件回報，函式本身一律回 Ok。
pub fn start_capture(sink: StreamSink<CapturedRequest>) -> Result<()> {
    // FRB 產生的 Dart 端以 unawaited 呼叫本函式，回傳 Err 只會變成 Zone uncaught、呼叫端收不到；
    // 改送進 stream。外層持有的 sink clone 讓 stream 在送出錯誤前不會因 mitm drop 而先關閉。
    if let Err(e) = start_session(sink.clone()) {
        let _ = sink.add_error(e);
    }
    Ok(())
}

/// 起 MITM，成功才登記為目前會話。
fn start_session(sink: StreamSink<CapturedRequest>) -> Result<()> {
    let mut guard = SESSION.lock().unwrap_or_else(|e| e.into_inner());
    if guard.is_some() {
        return Err(anyhow!("capture already running"));
    }

    crate::api::logging::init_tracing_once();

    let root = ca::load_or_generate()?;
    cert_store::install_to_current_user_root(&root.cert_der)?;

    let addr: SocketAddr = PROXY_ADDR.parse()?;
    let mitm = mitm::start(addr, &root.cert_pem, &root.key_pem, sink)?;

    *guard = Some(Session { _mitm: mitm });
    Ok(())
}

pub fn stop_capture() -> Result<()> {
    let mut guard = SESSION.lock().unwrap_or_else(|e| e.into_inner());
    *guard = None;
    Ok(())
}
