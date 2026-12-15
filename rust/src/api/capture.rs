use crate::frb_generated::StreamSink;
use crate::{ca, cert_store, mitm, sys_proxy};
use anyhow::{anyhow, Result};
use flutter_rust_bridge::frb;
use once_cell::sync::Lazy;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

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

/// 最近一次 `start_capture` 的世代編號，每次啟動加一。
static START_GEN: AtomicU64 = AtomicU64::new(0);

/// `stop_capture` 被呼叫時已發出的最大世代編號；世代不大於它的啟動（例如還卡在 Windows
/// 憑證確認視窗）都已被取消，改系統代理前看到就中止。只增不減，不必清除。
static CANCELLED_GEN: AtomicU64 = AtomicU64::new(0);

/// 啟動捕獲會話；啟動失敗以 stream 錯誤事件回報，函式本身一律回 Ok。
pub fn start_capture(sink: StreamSink<CapturedRedirect>) -> Result<()> {
    // FRB 產生的 Dart 端以 unawaited 呼叫本函式，回傳 Err 只會變成 Zone uncaught、呼叫端收不到；
    // 改送進 stream。外層持有的 sink clone 讓 stream 在送出錯誤前不會因 mitm drop 而先關閉。
    let generation = next_start_generation();
    if let Err(e) = start_session(sink.clone(), generation) {
        let _ = sink.add_error(e);
    }
    Ok(())
}

/// 依序備妥 CA、安裝憑證、bind 系統配發的監聽埠、起 MITM、改系統代理，全部成功才登記為目前會話；
/// 失敗訊息以 `<code>: <原因>` 開頭，供 Dart 對應錯誤訊息。
fn start_session(sink: StreamSink<CapturedRedirect>, generation: u64) -> Result<()> {
    let mut guard = SESSION.lock().unwrap_or_else(|e| e.into_inner());
    if guard.is_some() {
        return Err(anyhow!("capture already running"));
    }

    crate::api::logging::init_tracing_once();

    let root = ca::load_or_generate().map_err(|e| tag("start_failed", e))?;
    cert_store::install_to_current_user_root(&root.cert_der)
        .map_err(|e| tag("cert_install_failed", e))?;

    let listener = mitm::bind_listener().map_err(|e| tag("start_failed", e.into()))?;
    let addr = listener
        .local_addr()
        .map_err(|e| tag("start_failed", e.into()))?
        .to_string();
    let mitm = mitm::start(listener, &root.cert_pem, &root.key_pem, sink)
        .map_err(|e| tag("start_failed", e))?;

    ensure_not_cancelled(generation)?;
    let proxy = sys_proxy::apply(&addr).map_err(|e| tag("proxy_apply_failed", e))?;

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

/// 取得新的啟動世代編號。
fn next_start_generation() -> u64 {
    START_GEN.fetch_add(1, Ordering::SeqCst) + 1
}

/// 世代 `generation` 的啟動已被 `stop_capture` 取消時回錯，不再改系統代理。
fn ensure_not_cancelled(generation: u64) -> Result<()> {
    if CANCELLED_GEN.load(Ordering::SeqCst) >= generation {
        tracing::info!(target: "capture", "stop requested during start; proxy left untouched");
        return Err(anyhow!("start_failed: stop requested during start"));
    }
    Ok(())
}

/// 停止擷取：drop 目前會話，回傳時系統代理已還原。
pub fn stop_capture() -> Result<()> {
    CANCELLED_GEN.fetch_max(START_GEN.load(Ordering::SeqCst), Ordering::SeqCst);
    let mut guard = SESSION.lock().unwrap_or_else(|e| e.into_inner());
    *guard = None;
    Ok(())
}

/// 還原上次擷取中途結束時殘留的系統代理，回傳是否動到 registry。
pub fn cleanup_stale_proxy() -> Result<bool> {
    crate::api::logging::init_tracing_once();
    sys_proxy::cleanup_stale()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stop_cancels_only_starts_issued_before_it() {
        let first = next_start_generation();
        assert!(ensure_not_cancelled(first).is_ok());
        stop_capture().unwrap();
        assert!(ensure_not_cancelled(first).is_err());
        let second = next_start_generation();
        assert!(ensure_not_cancelled(second).is_ok());
    }

    #[test]
    fn tag_prefixes_code() {
        assert_eq!(
            tag("cert_install_failed", anyhow!("boom")).to_string(),
            "cert_install_failed: boom"
        );
    }
}
