use anyhow::{Context, Result};
use std::path::{Path, PathBuf};
use tracing::{info, warn};
use windows::core::HSTRING;
use windows::Win32::Foundation::{ERROR_FILE_NOT_FOUND, ERROR_SUCCESS};
use windows::Win32::Networking::WinInet::{
    InternetSetOptionW, INTERNET_OPTION_REFRESH, INTERNET_OPTION_SETTINGS_CHANGED,
};
use windows::Win32::System::Registry::{
    RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegQueryValueExW, RegSetValueExW,
    HKEY_CURRENT_USER, KEY_READ, KEY_WRITE, REG_DWORD, REG_SZ,
};

const REG_PATH: &str = r"Software\Microsoft\Windows\CurrentVersion\Internet Settings";

/// 擷取期間保存原代理設定的備份檔名，位於 `ca::data_dir()` 底下。
const BACKUP_FILE_NAME: &str = "proxy_backup.txt";

/// 代理程式狀態快照，用於恢復原始設定。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SavedProxyState {
    pub enable: u32,
    pub server: Option<String>,
}

/// 備份檔內容：擷取時寫進系統代理的位址，與擷取前的原設定。
#[derive(Debug, Clone, PartialEq, Eq)]
struct ProxyBackup {
    /// 我們寫進 registry 的代理位址；連接埠由系統配發，靠這個認出殘留設定。
    ours: String,
    /// 擷取前的代理設定。
    saved: SavedProxyState,
}

/// 啟動清理時對殘留代理設定要採取的動作。
#[derive(Debug, PartialEq, Eq)]
enum StaleAction {
    /// registry 仍指向我們，照備份還原。
    Restore(SavedProxyState),
    /// registry 仍指向我們，但備份的原設定也指向我們（不該發生），關閉代理。
    Disable,
    /// 有備份但 registry 已被改過，保留現況、只刪備份檔。
    DropBackupOnly,
    /// 無事可做。
    Nothing,
}

impl StaleAction {
    /// log 用的動作名稱；不用 `{:?}`，那會印出備份裡的代理位址。
    fn label(&self) -> &'static str {
        match self {
            StaleAction::Restore(_) => "restore",
            StaleAction::Disable => "disable",
            StaleAction::DropBackupOnly => "drop_backup_only",
            StaleAction::Nothing => "nothing",
        }
    }
}

/// 把備份編成檔案內容：`ours=<位址>`、`enable=<n>`，`server` 有值時再加一行 `server=<值>`。
fn encode_backup(backup: &ProxyBackup) -> String {
    let state = &backup.saved;
    let head = format!("ours={}\nenable={}\n", backup.ours, state.enable);
    match &state.server {
        Some(server) => format!("{head}server={server}\n"),
        None => head,
    }
}

/// 解析備份檔內容；格式不符（含沒有結尾換行的截斷檔、`ours` 空白、`enable` 不是 0 或 1）回 `None`。
fn decode_backup(text: &str) -> Option<ProxyBackup> {
    if !text.ends_with('\n') {
        return None;
    }
    let mut lines = text.lines();
    let ours = lines
        .next()?
        .strip_prefix("ours=")
        .filter(|v| !v.is_empty())?
        .to_owned();
    let enable = lines
        .next()?
        .strip_prefix("enable=")?
        .parse()
        .ok()
        .filter(|n| *n <= 1)?;
    let server = match lines.next() {
        Some(line) => Some(line.strip_prefix("server=")?.to_owned()),
        None => None,
    };
    if lines.next().is_some() {
        return None;
    }
    Some(ProxyBackup {
        ours,
        saved: SavedProxyState { enable, server },
    })
}

/// 把備份寫入備份檔，上層資料夾不存在時建立。先寫暫存檔再改名，寫到一半被中止時舊檔不受影響。
fn write_backup(path: &Path, backup: &ProxyBackup) -> Result<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)
            .with_context(|| format!("failed to create proxy backup dir: {}", dir.display()))?;
    }
    let tmp = path.with_extension("tmp");
    std::fs::write(&tmp, encode_backup(backup))
        .with_context(|| format!("failed to write proxy backup: {}", tmp.display()))?;
    std::fs::rename(&tmp, path)
        .with_context(|| format!("failed to replace proxy backup: {}", path.display()))
}

/// 讀取備份檔原文；不存在或讀不出來回 `None`。
fn read_backup_text(path: &Path) -> Option<String> {
    std::fs::read_to_string(path).ok()
}

/// 讀取備份檔；不存在或格式不符都回 `None`。
#[cfg(test)]
fn read_backup(path: &Path) -> Option<ProxyBackup> {
    decode_backup(&read_backup_text(path)?)
}

/// 刪除備份檔；檔案本來就不存在視為成功。
fn remove_backup(path: &Path) -> Result<()> {
    match std::fs::remove_file(path) {
        Err(e) if e.kind() != std::io::ErrorKind::NotFound => {
            Err(e).with_context(|| format!("failed to remove proxy backup: {}", path.display()))
        }
        _ => Ok(()),
    }
}

/// 備份檔內容仍是 `seen`（先前讀到的原文）時才刪除；期間被新的擷取改寫過就保留。
fn remove_backup_if_unchanged(path: &Path, seen: Option<&str>) -> Result<()> {
    if seen.is_some() && read_backup_text(path).as_deref() == seen {
        remove_backup(path)?;
    }
    Ok(())
}

/// 代理是否啟用且指向 `target`。
fn points_to(state: &SavedProxyState, target: &str) -> bool {
    state.enable == 1 && state.server.as_deref() == Some(target)
}

/// 依 registry 現況與備份檔決定啟動清理的動作；沒有備份就認不出我們的位址，不動 registry。
fn decide_stale(current: &SavedProxyState, backup: Option<ProxyBackup>) -> StaleAction {
    match backup {
        Some(b) if points_to(current, &b.ours) => {
            if points_to(&b.saved, &b.ours) {
                StaleAction::Disable
            } else {
                StaleAction::Restore(b.saved)
            }
        }
        Some(_) => StaleAction::DropBackupOnly,
        None => StaleAction::Nothing,
    }
}

/// 啟用全系統 proxy 指向 `addr`，回傳 RAII guard，drop 時自動還原到啟動前狀態。
///
/// 改 registry 前先把 `addr` 與原設定寫進備份檔（`proxy_backup.txt`），擷取中途當掉時，下次啟動的
/// `cleanup_stale` 能認出殘留的位址並照備份還原。連接埠每次由系統配發，沒有備份就認不出來，
/// 所以備份檔寫不進去時不改 registry、直接回錯。
///
/// 開始前先跑一次 `cleanup_stale`：上次的還原若失敗，registry 仍指向舊位址、備份也還記著它，
/// 必須先照那份備份還原，否則改寫備份後就再也認不出舊位址。清不掉就不擷取。
/// 任何步驟失敗都先嘗試回復原設定，回復成功才刪備份；回復也失敗時留著備份，交給下次啟動處理。
pub fn apply(addr: &str) -> Result<SysProxyGuard> {
    cleanup_stale().context("failed to clean up a leftover proxy before capture")?;
    let saved = read_state().context("failed to read current proxy settings")?;
    let backup = ProxyBackup {
        ours: addr.to_owned(),
        saved: saved.clone(),
    };
    let backup_path = backup_path()?;
    write_backup(&backup_path, &backup)?;
    let applied = write_state(1, Some(addr))
        .context("failed to write proxy settings")
        .and_then(|()| broadcast_change().context("failed to broadcast proxy settings change"));
    if let Err(e) = applied {
        if write_state(saved.enable, saved.server.as_deref()).is_ok() {
            let _ = remove_backup(&backup_path);
        }
        let _ = broadcast_change();
        return Err(e);
    }
    info!(target: "proxy", "proxy applied, previous enable={}", saved.enable);
    Ok(SysProxyGuard {
        saved: Some(saved),
        backup_path,
    })
}

/// 啟動時清理擷取中途當掉留下的代理設定，回傳是否動到 registry。
///
/// 只有 registry 仍指向備份檔記下的位址才動 registry，照備份還原。
/// registry 已不指向我們時代表使用者或其他工具改過，保留現況、只刪備份檔。
pub fn cleanup_stale() -> Result<bool> {
    // 先讀備份再讀 registry：guard drop 是先還原 registry 才刪檔，這個順序下讀到「沒有備份」時
    // registry 必定已不指向我們，不會在取消逾時的清理與 guard drop 交錯時誤把剛還原的代理關掉。
    let path = backup_path().ok();
    let seen = path.as_deref().and_then(read_backup_text);
    let backup = seen.as_deref().and_then(decode_backup);
    let state = read_state().context("failed to read proxy settings")?;
    let action = decide_stale(&state, backup);
    info!(target: "proxy", "stale proxy cleanup action={}", action.label());
    let changed = match action {
        StaleAction::Restore(saved) => {
            write_state(saved.enable, saved.server.as_deref())
                .context("failed to restore proxy settings")?;
            broadcast_change().context("failed to broadcast proxy settings change")?;
            true
        }
        StaleAction::Disable => {
            write_state(0, None).context("failed to disable proxy")?;
            broadcast_change().context("failed to broadcast proxy settings change")?;
            true
        }
        StaleAction::DropBackupOnly | StaleAction::Nothing => false,
    };
    // 各情況都刪檔（已還原、registry 已被改過、或檔案解不開），免得每次啟動都卡著；
    // 但期間被新的擷取改寫過就不刪（逾時清理可能和新的擷取同時進行）。
    // 刪檔失敗不影響已完成的還原，只記 warning；下次啟動會再刪一次。
    if let Some(p) = &path {
        if let Err(e) = remove_backup_if_unchanged(p, seen.as_deref()) {
            warn!(target: "proxy", error = %format!("{e:#}"), "proxy backup remove failed during stale cleanup");
        }
    }
    Ok(changed)
}

/// RAII guard：drop 時自動將代理設定恢復到 `saved` 的狀態，成功才刪備份檔。
pub struct SysProxyGuard {
    /// 擷取前的代理設定。
    saved: Option<SavedProxyState>,
    /// 備份檔路徑。
    backup_path: PathBuf,
}

impl Drop for SysProxyGuard {
    fn drop(&mut self) {
        if let Some(saved) = self.saved.take() {
            match write_state(saved.enable, saved.server.as_deref()) {
                Ok(()) => {
                    info!(target: "proxy", "proxy restored, enable={}", saved.enable);
                    if let Err(e) = remove_backup(&self.backup_path) {
                        warn!(target: "proxy", error = %format!("{e:#}"), "proxy backup remove failed after restore");
                    }
                }
                Err(e) => {
                    warn!(target: "proxy", error = %format!("{e:#}"), "proxy restore on capture stop failed; keeping backup for next startup");
                }
            }
            let _ = broadcast_change();
        }
    }
}

/// 備份檔的完整路徑。
fn backup_path() -> Result<PathBuf> {
    Ok(crate::ca::data_dir()?.join(BACKUP_FILE_NAME))
}

// ── 內部 helpers ───────────────────────────────────────────────────────────

/// 讀取目前的代理設定狀態。
fn read_state() -> Result<SavedProxyState> {
    // SAFETY:
    // - HKEY_CURRENT_USER 為有效的預定義 HKEY 常數，生命週期為程式執行期間。
    // - phkresult 指向本地變數，RegOpenKeyExW 成功後才使用其內容。
    // - RegCloseKey 在使用完 hkey 後立刻呼叫，不存在 use-after-close。
    let hkey = unsafe {
        let mut hkey = std::mem::zeroed();
        RegOpenKeyExW(
            HKEY_CURRENT_USER,
            &HSTRING::from(REG_PATH),
            None,
            KEY_READ,
            &mut hkey,
        )
        .ok()
        .context("RegOpenKeyExW (read) failed")?;
        hkey
    };

    let enable = read_dword(hkey, "ProxyEnable").unwrap_or(0);
    let server = read_string(hkey, "ProxyServer").ok();

    // SAFETY: hkey 由 RegOpenKeyExW 取得且尚未關閉。
    unsafe {
        let _ = RegCloseKey(hkey);
    }

    Ok(SavedProxyState { enable, server })
}

/// 將代理設定寫入登錄。
/// - `enable`：寫入 ProxyEnable DWORD。
/// - `server`：`Some(s)` 寫入 ProxyServer REG_SZ；`None` 刪除 ProxyServer 值。
fn write_state(enable: u32, server: Option<&str>) -> Result<()> {
    // SAFETY:
    // - HKEY_CURRENT_USER 為有效預定義常數。
    // - phkresult 指向本地變數，函式成功後才讀取。
    // - RegCloseKey 在所有寫入完成後才呼叫。
    let hkey = unsafe {
        let mut hkey = std::mem::zeroed();
        RegOpenKeyExW(
            HKEY_CURRENT_USER,
            &HSTRING::from(REG_PATH),
            None,
            KEY_WRITE,
            &mut hkey,
        )
        .ok()
        .context("RegOpenKeyExW (write) failed")?;
        hkey
    };

    // 寫入 ProxyEnable DWORD
    // SAFETY:
    // - hkey 有效，由上方 RegOpenKeyExW 取得。
    // - enable_bytes 為本地 [u8; 4]，生命週期覆蓋 FFI 呼叫。
    // - Option<&[u8]> 傳入 Some(&enable_bytes[..])，長度為 4。
    let enable_bytes = enable.to_le_bytes();
    let write_enable_result = unsafe {
        RegSetValueExW(
            hkey,
            &HSTRING::from("ProxyEnable"),
            None,
            REG_DWORD,
            Some(&enable_bytes),
        )
        .ok()
    };

    let write_server_result = match server {
        Some(s) => {
            // 將 UTF-8 字串編碼為 UTF-16 含 null 結尾
            let wide: Vec<u16> = s.encode_utf16().chain(std::iter::once(0u16)).collect();
            // SAFETY:
            // - `wide` 在整個 FFI 呼叫期間保持有效（本地 Vec，借用於此 unsafe 區塊）。
            // - `as_ptr() as *const u8` 合法：u16 對齊 ≥ u8，且 from_raw_parts 的長度以位元組計。
            // - 長度 = wide.len() * 2 精確表示字串的位元組數（含 null 結尾）。
            let byte_slice =
                unsafe { std::slice::from_raw_parts(wide.as_ptr() as *const u8, wide.len() * 2) };
            unsafe {
                RegSetValueExW(
                    hkey,
                    &HSTRING::from("ProxyServer"),
                    None,
                    REG_SZ,
                    Some(byte_slice),
                )
                .ok()
            }
        }
        None => {
            // SAFETY: hkey 有效；字串 "ProxyServer" 透過 HSTRING 傳遞，生命週期覆蓋呼叫。
            let result = unsafe { RegDeleteValueW(hkey, &HSTRING::from("ProxyServer")) };
            // ERROR_FILE_NOT_FOUND 表示值本不存在，視為成功。
            if result == ERROR_SUCCESS || result == ERROR_FILE_NOT_FOUND {
                Ok(())
            } else {
                result.ok()
            }
        }
    };

    // Close before propagating errors to avoid leaking hkey on failure paths.
    // SAFETY: hkey 有效且尚未關閉。
    unsafe {
        let _ = RegCloseKey(hkey);
    }

    write_enable_result.context("RegSetValueExW ProxyEnable failed")?;
    write_server_result.context("RegSetValueExW/RegDeleteValueW ProxyServer failed")?;
    Ok(())
}

/// 通知 Windows 網際網路設定已變更，使所有程式立即套用。
fn broadcast_change() -> Result<()> {
    // SAFETY:
    // - 第一個參數 None 表示全域設定（非特定 session）。
    // - lpbuffer 為 None（INTERNET_OPTION_SETTINGS_CHANGED 不需要資料）。
    // - dwbufferlength 為 0，與 None buffer 一致。
    unsafe {
        InternetSetOptionW(None, INTERNET_OPTION_SETTINGS_CHANGED, None, 0)
            .context("InternetSetOptionW SETTINGS_CHANGED failed")?;
        InternetSetOptionW(None, INTERNET_OPTION_REFRESH, None, 0)
            .context("InternetSetOptionW REFRESH failed")?;
    }
    Ok(())
}

/// 讀取指定值名稱的 DWORD。
fn read_dword(hkey: windows::Win32::System::Registry::HKEY, name: &str) -> Result<u32> {
    let mut data = [0u8; 4];
    let mut data_len = 4u32;
    // SAFETY:
    // - hkey 由呼叫端保證有效且未關閉。
    // - data 與 data_len 為本地變數，FFI 呼叫期間有效。
    // - lptype 傳 None（不需要驗證型別）。
    unsafe {
        RegQueryValueExW(
            hkey,
            &HSTRING::from(name),
            None,
            None,
            Some(data.as_mut_ptr()),
            Some(&mut data_len),
        )
        .ok()
        .context("RegQueryValueExW DWORD failed")?;
    }
    Ok(u32::from_le_bytes(data))
}

/// 讀取指定值名稱的 REG_SZ 字串。
fn read_string(hkey: windows::Win32::System::Registry::HKEY, name: &str) -> Result<String> {
    // 先查詢所需緩衝區大小
    let mut data_len = 0u32;
    // SAFETY:
    // - hkey 由呼叫端保證有效。
    // - lpdata 傳 None 以查詢所需大小，這是 Win32 API 的標準用法。
    unsafe {
        RegQueryValueExW(
            hkey,
            &HSTRING::from(name),
            None,
            None,
            None,
            Some(&mut data_len),
        )
        .ok()
        .context("RegQueryValueExW size query failed")?;
    }

    // 分配緩衝區並讀取資料（data_len 為位元組數）
    let mut buf = vec![0u8; data_len as usize];
    // SAFETY:
    // - buf 已分配足夠空間（data_len 位元組）。
    // - buf.as_mut_ptr() 在 FFI 呼叫期間有效（buf 存活於此 unsafe 後）。
    unsafe {
        RegQueryValueExW(
            hkey,
            &HSTRING::from(name),
            None,
            None,
            Some(buf.as_mut_ptr()),
            Some(&mut data_len),
        )
        .ok()
        .context("RegQueryValueExW string read failed")?;
    }

    // 將位元組緩衝區解析為 UTF-16，去除 null 結尾後轉換為 String
    // SAFETY:
    // - buf 的長度為偶數（REG_SZ 以 UTF-16 存儲，每個字元 2 位元組）。
    // - from_raw_parts 的指標對齊需求：u8 對齊 ≤ u16；透過複製至新 Vec<u16> 避免對齊問題。
    let wide_len = buf.len() / 2;
    let mut wide = vec![0u16; wide_len];
    for (i, chunk) in buf.as_chunks::<2>().0.iter().enumerate() {
        wide[i] = u16::from_le_bytes(*chunk);
    }
    // 去除尾部 null 字元
    while wide.last() == Some(&0) {
        wide.pop();
    }
    String::from_utf16(&wide).context("REG_SZ UTF-16 decode failed")
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 擷取時寫進系統代理的位址（由系統配發的連接埠）。
    const OURS: &str = "127.0.0.1:50123";

    /// 建立測試用的代理狀態。
    fn s(enable: u32, server: Option<&str>) -> SavedProxyState {
        SavedProxyState {
            enable,
            server: server.map(str::to_owned),
        }
    }

    /// 建立指向 [`OURS`] 的備份。
    fn b(saved: SavedProxyState) -> ProxyBackup {
        ProxyBackup {
            ours: OURS.to_owned(),
            saved,
        }
    }

    #[test]
    fn backup_roundtrip_enabled() {
        let bk = b(s(1, Some("127.0.0.1:7890")));
        assert_eq!(
            encode_backup(&bk),
            "ours=127.0.0.1:50123\nenable=1\nserver=127.0.0.1:7890\n"
        );
        assert_eq!(decode_backup(&encode_backup(&bk)), Some(bk));
    }

    #[test]
    fn backup_roundtrip_no_server() {
        let bk = b(s(0, None));
        assert_eq!(encode_backup(&bk), "ours=127.0.0.1:50123\nenable=0\n");
        assert_eq!(decode_backup(&encode_backup(&bk)), Some(bk));
    }

    #[test]
    fn backup_roundtrip_disabled_with_server() {
        let bk = b(s(0, Some("127.0.0.1:7890")));
        assert_eq!(decode_backup(&encode_backup(&bk)), Some(bk));
    }

    #[test]
    fn backup_roundtrip_server_with_equals() {
        let bk = b(s(1, Some("http=1.2.3.4:80;https=1.2.3.4:443")));
        assert_eq!(decode_backup(&encode_backup(&bk)), Some(bk));
    }

    #[test]
    fn decode_accepts_crlf() {
        assert_eq!(
            decode_backup("ours=127.0.0.1:50123\r\nenable=1\r\nserver=a:1\r\n"),
            Some(b(s(1, Some("a:1"))))
        );
    }

    #[test]
    fn decode_rejects_malformed() {
        for bad in [
            "",
            "enable=1\n",
            "ours=\nenable=1\n",
            "ours=a:1\n",
            "ours=a:1\nenable=x\n",
            "ours=a:1\nserver=a:1\n",
            "ours=a:1\nenable=1\nfoo=bar\n",
            "ours=a:1\nenable=1\nserver=a\nextra\n",
            "ours=a:1\nenable=1\nserver=127.0.0",
            "ours=a:1\nenable=1",
            "ours=a:1\nenable=7\n",
        ] {
            assert_eq!(decode_backup(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn backup_file_write_read_remove() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join(BACKUP_FILE_NAME);
        assert_eq!(read_backup(&p), None);
        write_backup(&p, &b(s(1, Some("a:1")))).unwrap();
        assert_eq!(read_backup(&p), Some(b(s(1, Some("a:1")))));
        remove_backup(&p).unwrap();
        assert!(!p.exists());
        remove_backup(&p).unwrap();
    }

    #[test]
    fn read_backup_malformed_file_is_none() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join(BACKUP_FILE_NAME);
        std::fs::write(&p, "garbage").unwrap();
        assert_eq!(read_backup(&p), None);
    }

    #[test]
    fn write_backup_creates_missing_parent_dir() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join("nested").join(BACKUP_FILE_NAME);
        write_backup(&p, &b(s(0, None))).unwrap();
        assert_eq!(read_backup(&p), Some(b(s(0, None))));
    }

    #[test]
    fn remove_backup_if_unchanged_keeps_a_newer_backup() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join(BACKUP_FILE_NAME);
        std::fs::write(&p, "newer").unwrap();
        remove_backup_if_unchanged(&p, Some("older")).unwrap();
        assert!(p.exists());
        remove_backup_if_unchanged(&p, Some("newer")).unwrap();
        assert!(!p.exists());
        remove_backup_if_unchanged(&p, None).unwrap();
    }

    #[test]
    fn write_backup_replaces_existing_file_without_leftovers() {
        let dir = tempfile::tempdir().unwrap();
        let p = dir.path().join(BACKUP_FILE_NAME);
        write_backup(&p, &b(s(1, Some("a:1")))).unwrap();
        write_backup(&p, &b(s(0, None))).unwrap();
        assert_eq!(read_backup(&p), Some(b(s(0, None))));
        assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
    }

    #[test]
    fn stale_ours_with_backup_restores() {
        assert_eq!(
            decide_stale(&s(1, Some(OURS)), Some(b(s(1, Some("a:1"))))),
            StaleAction::Restore(s(1, Some("a:1")))
        );
    }

    #[test]
    fn stale_backup_but_not_ours_drops_backup_only() {
        assert_eq!(
            decide_stale(&s(1, Some("b:2")), Some(b(s(1, Some("a:1"))))),
            StaleAction::DropBackupOnly
        );
        assert_eq!(
            decide_stale(&s(0, Some(OURS)), Some(b(s(1, Some("a:1"))))),
            StaleAction::DropBackupOnly
        );
    }

    #[test]
    fn stale_backup_pointing_at_us_disables() {
        assert_eq!(
            decide_stale(&s(1, Some(OURS)), Some(b(s(1, Some(OURS))))),
            StaleAction::Disable
        );
    }

    #[test]
    fn stale_without_backup_leaves_registry_alone() {
        // 沒有備份就認不出是不是我們的位址（連接埠由系統配發），不動 registry。
        assert_eq!(decide_stale(&s(1, Some(OURS)), None), StaleAction::Nothing);
        assert_eq!(decide_stale(&s(0, None), None), StaleAction::Nothing);
    }
}
