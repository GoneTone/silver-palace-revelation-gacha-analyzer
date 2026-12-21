"""在 Android 模擬器上拍 Play 商店截圖（也是 README 的 Android 截圖）。

每個語言 × 裝置拍 8 張，依序是：綜合、限時劇目、限時劇目的時間軸與 5★ 一覽、限時獨白、物品詳情、
分享圖設定、等待擷取、設定。輸出到
`docs/images/play-store/screenshots/<語言>/<裝置>/1–8.png`（24 位元 PNG，無 alpha）。
規格與拍法的來龍去脈見 `docs/Android移植筆記.md` #56。

事前準備（腳本不會幫你做）：
  1. 只開一台模擬器（adb 只看得到它），裝好除錯版或 profile 版 App。要用最新版 Android 的映像
     （Android 14 以上工作列是暫時性的，平板截圖才不會多出工作列，7 吋平板也才不會掉進手機版面）。
     Play 映像沒有 root：先在 App 裡配對好無線偵錯，系統跳「允許這個網路的無線偵錯？」時勾「一律允許」，
     否則等待畫面會多出這個對話框。Google APIs 映像（可 root）則直接走 root。
  2. 放入要拍的紀錄：電腦版「匯出資料」→ 推到模擬器 →「匯入資料」，或用 `run-as` 把
     `<UID>.records.json` 複製到 App 的 `files/gacha_data/`。切到要拍的帳號，並在設定頁打開「遮蔽介面中的 UID」。
  3. 系統是深色主題（`cmd uimode night yes`）、App 的外觀是「跟隨系統」。
  4. 模擬器上要有 `com.elementagames.silverpalace.google` 套件（可用 aapt2 做一個只有 LAUNCHER activity 的空殼），
     不然等待畫面會變成「找不到遊戲」。
  5. 不要放 `<UID>.cred.json`：存過的網址過期時，等待畫面會多一行提示。
  6. 紀錄裡要有 [CHARACTER_ID] 這個 5★（限時劇目時間軸上會點開它的詳情）；換資料時改成資料裡有的角色。

用法：
  python tool/capture_store_screenshots.py                        # 四種語言 × 四種裝置
  python tool/capture_store_screenshots.py --langs en --devices phone tablet-10

拍攝期間會關掉 Wi-Fi 與行動數據擋廣告，並把通知延後（Android 16 以上展示模式藏不掉通知圖示）。
拍完會還原解析度、密度、網路、通知橫幅、狀態列與無線偵錯，App 語言改回 zh-TW；資料語言停在最後拍的語言。
"""

import argparse
import html
import io
import json
import os
import re
import subprocess
import tempfile
import time
from pathlib import Path

import numpy as np
from PIL import Image

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / 'docs' / 'images' / 'play-store' / 'screenshots'
PKG = 'tw.reh.silverpalace.gacha'
GAME_PKG = 'com.elementagames.silverpalace.google'
# 時間軸上要點開詳情的 5★（厄什栗）；名稱依資料語言從 App 快取的物品目錄查
CHARACTER_ID = '11051501'

# 商店語言資料夾 → (ARB 檔, App 語言, 資料語言代碼)
LANGS = {
    'zh-TW': ('app_zh', 'zh-TW', 'zh-Hant'),
    'en': ('app_en', 'en', 'en'),
    'ja': ('app_ja', 'ja', 'ja'),
    'zh-CN': ('app_zh_Hans', 'zh-CN', 'zh-Hans'),
}
# 資料語言代碼 → 選單上的名稱，從 App 的選項清單讀，避免兩邊不同步
DATA_LANG_LABELS = dict(re.findall(r"code: '([^']+)', label: '([^']+)'",
                                   (REPO / 'lib/services/data_language.dart').read_text('utf-8')))
# 裝置資料夾 → (wm size, wm density)；Play 平板與 Chromebook 要 16:9、手機 9:16
DEVICES = {
    'phone': ('1080x1920', 420),
    'tablet-7': ('1920x1080', 280),
    'tablet-10': ('2560x1440', 288),
    'chromebook': ('2560x1440', 213),
}
MENU = r'^(開啟導覽選單|Open navigation menu|ナビゲーション メニューを開く|打开导航菜单)$'
NOW = r'^(現在|Now|现在) '  # 時間軸最左邊的「現在」節點；時間軸標題被併進大元件，無法單獨定位
VALIDATOR_BLUE = (26, 115, 232)  # AdMob 原生廣告驗證器 Dismiss 按鈕的顏色
ORDER = ['O', 'R', 'T', 'M', 'D', 'Sh', 'W', 'St']


def adb(*args, binary=False):
    """執行 adb 指令並回傳輸出。"""
    r = subprocess.run(['adb', *args], capture_output=True, env=dict(os.environ, MSYS_NO_PATHCONV='1'))
    return r.stdout if binary else r.stdout.decode('utf-8', 'replace')


def network(state):
    """開關 Wi-Fi 與行動數據（state 為 'enable'／'disable'）；模擬器有行動數據時只關 Wi-Fi 擋不住廣告。"""
    adb('shell', 'svc', 'wifi', state)
    adb('shell', 'svc', 'data', state)


def hide_notifications():
    """把目前的通知全部延後十分鐘：Android 16 以上的展示模式藏不掉狀態列的通知圖示。"""
    for key in adb('shell', 'cmd', 'notification', 'list').split():
        # key 含 `|`，要加引號，否則裝置端的 shell 會當成管線
        adb('shell', f"cmd notification snooze --for 600000 '{key}'")


def screencap():
    """抓目前畫面；偶爾會抓到空資料，重試幾次。"""
    for _ in range(5):
        data = adb('exec-out', 'screencap', '-p', binary=True)
        try:
            return Image.open(io.BytesIO(data)).convert('RGB')
        except Exception:
            time.sleep(1)
    raise SystemExit('screencap failed')


def nodes():
    """用 uiautomator 讀畫面上的元件：[(文字或描述, (x1, y1, x2, y2))]。"""
    # 畫面一直在動（例如等待擷取的進度條）時 dump 會失敗且不報錯，先刪掉舊檔才不會讀到上一次的結果
    adb('shell', 'rm', '-f', '/sdcard/ui.xml')
    adb('shell', 'uiautomator', 'dump', '/sdcard/ui.xml')
    out = []
    for m in re.finditer(r'<node [^>]*>', adb('shell', 'cat', '/sdcard/ui.xml')):
        n = m.group(0)
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n)
        for attr in ('text', 'content-desc'):
            v = re.search(attr + r'="([^"]*)"', n)
            if b and v and v.group(1):
                out.append((html.unescape(v.group(1)).replace('\n', ' '), tuple(map(int, b.groups()))))
    return out


def press(x, y, wait):
    """點座標後等一下。"""
    adb('shell', 'input', 'tap', str(x), str(y))
    time.sleep(wait)


def tap(pattern, wait=2.0):
    """點第一個文字符合 pattern 的元件；畫面還在動畫時 dump 會讀不到，重試幾次。"""
    for _ in range(4):
        hits = [b for l, b in nodes() if re.search(pattern, l)]
        if hits:
            break
        time.sleep(1)
    else:
        raise SystemExit(f'not found: {pattern}')
    x1, y1, x2, y2 = hits[0]
    press((x1 + x2) // 2, (y1 + y2) // 2, wait)


def tap_avatar(name, wait):
    """點時間軸上露出最寬的那個角色節點的頭像一帶（節點下半部是空白，點了沒反應）。"""
    hits = [b for l, b in nodes() if name in l]
    if not hits:
        raise SystemExit(f'not found: {name}')
    x1, y1, x2, y2 = max(hits, key=lambda b: b[2] - b[0])
    press((x1 + x2) // 2, y1 + (y2 - y1) * 2 // 5, wait)


def exact(s):
    """完全相符的 regex。"""
    return '^' + re.escape(s) + '$'


def strings(arb_file):
    """讀 ARB 字串（缺的 key 由繁中補）。"""
    base = json.loads((REPO / 'lib/l10n/app_zh.arb').read_text('utf-8'))
    base.update(json.loads((REPO / f'lib/l10n/{arb_file}.arb').read_text('utf-8')))
    return base


def screen_size():
    """目前畫面寬高。"""
    s = adb('shell', 'wm', 'size')
    m = re.search(r'Override size: (\d+)x(\d+)', s) or re.search(r'Physical size: (\d+)x(\d+)', s)
    return int(m.group(1)), int(m.group(2))


def demo_mode():
    """狀態列展示模式：12:00、電量滿、只顯示 Wi-Fi、不顯示通知圖示。"""
    adb('shell', 'settings', 'put', 'global', 'sysui_demo_allowed', '1')
    adb('shell', 'am', 'broadcast', '-a', 'com.android.systemui.demo', '-e', 'command', 'exit')
    for c in (['enter'], ['clock', '-e', 'hhmm', '1200'], ['battery', '-e', 'level', '100', '-e', 'plugged', 'false'],
              ['network', '-e', 'wifi', 'show', '-e', 'level', '4', '-e', 'fully', 'true', '-e', 'mobile', 'hide',
               '-e', 'airplane', 'hide', '-e', 'nosim', 'hide'], ['notifications', '-e', 'visible', 'false']):
        adb('shell', 'am', 'broadcast', '-a', 'com.android.systemui.demo', '-e', 'command', *c)
    time.sleep(1)


def restart_app():
    """重開 App 並重設狀態列。"""
    adb('shell', 'am', 'force-stop', PKG)
    adb('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
    time.sleep(7)
    demo_mode()


def dismiss_validator():
    """關掉 AdMob 驗證器提示：從截圖找它的藍色 Dismiss 按鈕（平板上讀不到它的文字）。"""
    for _ in range(4):
        a = np.asarray(screencap()).astype(int)
        m = np.all(np.abs(a - VALIDATOR_BLUE) < 6, axis=-1)
        ys, xs = m.nonzero()
        if len(xs) < 2000:
            return
        # 同一頁有兩則廣告時會同時跳出兩個提示框，取平均會點在兩顆按鈕中間；一次只點最上面那個框。
        # 同一列的藍色還有「What is this?」連結（點了會開說明頁），取像素最多的那塊才是實心的 Dismiss 按鈕
        band = ys < ys.min() + 120
        cols = np.unique(xs[band])
        groups = np.split(cols, np.nonzero(np.diff(cols) > 20)[0] + 1)
        best = max(groups, key=lambda g: np.count_nonzero(band & (xs >= g[0]) & (xs <= g[-1])))
        sel = band & (xs >= best[0]) & (xs <= best[-1])
        press(int(xs[sel].mean()), int(ys[sel].mean()), 1.2)


def wait_gone(pattern, timeout):
    """等符合 pattern 的元件消失（例如分享圖預覽產生完），逾時就中止。"""
    end = time.time() + timeout
    while any(re.search(pattern, l) for l, _ in nodes()):
        if time.time() > end:
            raise SystemExit(f'still showing after {timeout}s: {pattern}')
        time.sleep(1)
    time.sleep(1)


def scroll_to(pattern, frac):
    """慢速拖曳，讓符合 pattern 的元件頂端停在畫面高度 frac 處；20px 內的拖曳會被當成點擊，所以容許 40px 誤差。"""
    w, h = screen_size()
    for _ in range(6):
        # 連網時廣告捲進畫面才載入，驗證器提示框會在捲動途中跳出、擋住拖曳
        dismiss_validator()
        hit = [b for l, b in nodes() if re.search(pattern, l)]
        step = h // 2
        if hit:
            dy = hit[0][1] - int(h * frac)
            if abs(dy) < 40:
                return
            step = max(-h // 2, min(h // 2, dy))
        y0 = h * 3 // 4 if step > 0 else h // 4
        adb('shell', 'input', 'swipe', str(w // 2), str(y0), str(w // 2), str(y0 - step), '1500')
        time.sleep(1.2)
    if not any(re.search(pattern, l) for l, _ in nodes()):
        shot = Path(tempfile.gettempdir()) / 'scroll_to_failed.png'
        screencap().save(shot)
        raise SystemExit(f'scroll_to failed: {pattern} (screen saved to {shot})')


class Shooter:
    """一個語言的操作：切頁、轉換資料語言、拍一組。"""

    def __init__(self, lang):
        """依 [lang] 準備 ARB 字串與名稱。"""
        arb_file, self.app_locale, self.data_code = LANGS[lang]
        self.data_name = DATA_LANG_LABELS[self.data_code]
        self.lang = lang
        self.s = strings(arb_file)
        self.character = None

    def nav(self, key):
        """切到 ARB key 對應的頁面：手機與 7 吋平板開抽屜點文字，10 吋平板與 Chromebook 直接點側欄文字。"""
        label = self.s[key]
        dismiss_validator()
        if any(re.search(MENU, l) for l, _ in nodes()):
            tap(MENU, wait=1.2)
        tap(exact(label), wait=3)

    def convert_data_language(self):
        """在設定頁把資料語言轉成這個語言（手機尺寸下操作），再從物品目錄查出要點開的角色名稱。"""
        self.nav('navSettings')
        scroll_to(exact(self.s['settingsDataLanguage']), 0.15)
        ns = nodes()
        ty = [b for l, b in ns if l == self.s['settingsDataLanguage']][0][1]
        names = {v.split()[0] for v in DATA_LANG_LABELS.values()}
        field = min((b for l, b in ns if l.split()[0] in names and b[1] > ty), key=lambda b: b[1])
        press((field[0] + field[2]) // 2, (field[1] + field[3]) // 2, 1.5)
        # 選單會把目前選中的項目疊在欄位正上方（座標和欄位相同，不能用座標排除欄位本身），
        # 欄位靠近畫面頂端時排在前面的選項會被捲到選單外，找不到就把選單往上捲
        for _ in range(3):
            opts = [b for l, b in nodes() if l == self.data_name]
            if opts:
                break
            adb('shell', 'input', 'swipe', '540', str(field[3]), '540', str(field[3] + 600), '400')
            time.sleep(1)
        else:
            raise SystemExit(f'data language option not shown: {self.data_name}')
        opt = opts[-1]
        press((opt[0] + opt[2]) // 2, (opt[1] + opt[3]) // 2, 3)
        tap(exact(self.s['settingsDataLanguageUnify']), wait=25)
        adb('shell', 'input', 'keyevent', 'BACK')
        time.sleep(1)
        catalog = adb('shell', 'run-as', PKG, 'cat', f'files/item_image_cache/lang_catalog/{self.data_code}.json')
        self.character = json.loads(catalog)['items'][CHARACTER_ID]['name']
        print(' ', self.character)

    def pick_outfit_art(self, wait):
        """詳情視窗選第二套服裝的第二個圖片分頁（魔法一夜的服裝彩繪）：接近方形，矮手機上也夠大。

        兩排按鈕的文字來自遊戲資料、各語言不同，所以照位置點：只算同一排左右箭頭之間的按鈕
        （寬版面左欄的標籤和這兩排同高，不能只看高度）。
        """
        arrows = (self.s['galleryPrevTab'], self.s['galleryNextTab'])
        for row in (0, 1):
            ns = nodes()
            prev, nxt = (sorted((b for l, b in ns if l == a), key=lambda b: b[1])[row] for a in arrows)
            chips = sorted((b for l, b in ns if l not in arrows and b[1] >= prev[1] - 5 and b[3] <= prev[3] + 5
                            and b[0] >= prev[2] - 5 and b[2] <= nxt[0] + 5 and b[2] - b[0] > 60),
                           key=lambda b: b[0])
            x1, y1, x2, y2 = chips[1]
            press((x1 + x2) // 2, (y1 + y2) // 2, wait if row else 2)

    def capture(self, device):
        """拍一組 8 張並存成 24 位元 PNG。"""
        wh, dpi = DEVICES[device]
        adb('shell', 'wm', 'size', wh)
        adb('shell', 'wm', 'density', str(dpi))
        network('enable')
        adb('shell', 'settings', 'put', 'global', 'heads_up_notifications_enabled', '0')
        time.sleep(4)
        restart_app()
        dismiss_validator()
        frac = 0.37 if device == 'phone' else 0.2
        shots = {}

        def snap(k):
            """關掉驗證器提示、藏起通知後截圖。"""
            dismiss_validator()
            hide_notifications()
            time.sleep(1)
            shots[k] = screencap()

        # 等待畫面要連網才擷取得起來，但連網時廣告會載入，經擷取代理時驗證器還會變成「網頁無法使用」頁；
        # 先斷網進頁面讓廣告載入失敗收起（同一頁內不重試），再連網按更新。寬畫面沿用 WuWa 以設定頁當背景
        network('disable')
        time.sleep(2)
        restart_app()
        self.nav('navSettings' if device in ('tablet-10', 'chromebook') else 'gachaTypeLimitedRepertoireShort')
        network('enable')
        time.sleep(6)
        tap(exact(self.s['actionUpdate']), wait=8)
        snap('W')
        # 等待畫面的進度條一直在動，uiautomator 讀不到「取消」；改成強制重開收尾。
        # root 讀取會留下代理、跳出殘留還原對話框；無線偵錯讀取時 App 重開就自己還原了
        restart_app()
        if any(re.search(exact(self.s['proxyResidueRestore']), l) for l, _ in nodes()):
            tap(exact(self.s['proxyResidueRestore']), wait=5)
        # 還原後 http_proxy 會留下 `:0`；實際生效的是 global_http_proxy_host，要一起確認已清空
        if (adb('shell', 'settings', 'get', 'global', 'http_proxy').strip() not in ('null', '', ':0')
                or adb('shell', 'settings', 'get', 'global', 'global_http_proxy_host').strip() not in ('null', '')):
            raise SystemExit('system proxy was not restored after the waiting screen')
        # 先連網打開一次詳情，讓立繪與說明下載進快取
        self.nav('gachaTypeLimitedRepertoireShort')
        scroll_to(NOW, frac)
        dismiss_validator()
        tap_avatar(self.character, 12)
        self.pick_outfit_art(8)
        adb('shell', 'input', 'keyevent', 'BACK')
        time.sleep(1.5)
        # 斷網重開：原生廣告載入失敗會收起不佔位
        network('disable')
        time.sleep(2)
        restart_app()
        self.nav('navOverview')
        snap('O')
        self.nav('gachaTypeLimitedMonologueShort')
        snap('M')
        self.nav('gachaTypeLimitedRepertoireShort')
        snap('R')
        tap(exact(self.s['shareImageButton']), wait=2)
        wait_gone(exact(self.s['shareImagePreviewGenerating']), 20)
        snap('Sh')
        adb('shell', 'input', 'keyevent', 'BACK')
        time.sleep(1.5)
        scroll_to(NOW, frac)
        snap('T')
        tap_avatar(self.character, 4)
        self.pick_outfit_art(4)
        snap('D')
        adb('shell', 'input', 'keyevent', 'BACK')
        time.sleep(1.5)
        self.nav('navSettings')
        snap('St')
        network('enable')
        out = OUT / self.lang / device
        out.mkdir(parents=True, exist_ok=True)
        expect = tuple(map(int, wh.split('x')))
        for i, k in enumerate(ORDER, 1):
            assert shots[k].size == expect, (device, k, shots[k].size)
            shots[k].save(out / f'{i}.png', optimize=True)
        print(f'  wrote {out.relative_to(REPO).as_posix()}/1-8.png')


def restore():
    """還原模擬器的顯示、網路、通知與 App 語言。"""
    network('enable')
    for cmd in (['wm', 'size', 'reset'], ['wm', 'density', 'reset'],
                ['am', 'broadcast', '-a', 'com.android.systemui.demo', '-e', 'command', 'exit'],
                ['settings', 'put', 'global', 'sysui_demo_allowed', '0'],
                ['settings', 'put', 'global', 'heads_up_notifications_enabled', '1'],
                # 等待畫面是擷取中強制重開收尾的，App 來不及關回無線偵錯
                ['settings', 'put', 'global', 'adb_wifi_enabled', '0'],
                ['cmd', 'locale', 'set-app-locales', PKG, '--locales', 'zh-TW']):
        adb('shell', *cmd)


def main():
    """依參數拍指定的語言與裝置。"""
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--langs', nargs='+', choices=LANGS, default=list(LANGS))
    p.add_argument('--devices', nargs='+', choices=DEVICES, default=list(DEVICES))
    args = p.parse_args()
    if GAME_PKG not in adb('shell', 'pm', 'list', 'packages', GAME_PKG):
        raise SystemExit(f'{GAME_PKG} is not installed on the emulator; see the setup notes at the top of this file')
    try:
        for lang in args.langs:
            print(lang)
            shooter = Shooter(lang)
            adb('shell', 'wm', 'size', DEVICES['phone'][0])
            adb('shell', 'wm', 'density', str(DEVICES['phone'][1]))
            network('enable')
            adb('shell', 'cmd', 'locale', 'set-app-locales', PKG, '--locales', shooter.app_locale)
            time.sleep(4)
            restart_app()
            shooter.convert_data_language()
            for device in args.devices:
                shooter.capture(device)
    finally:
        restore()


if __name__ == '__main__':
    main()
