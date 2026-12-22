![破幕卡池分析 for 白银之城](docs/images/play-store/feature-graphic-zh-CN.png)

# 白银之城破幕卡池分析 Silver Palace Revelation Gacha Analyzer

[English](README.md) | [繁體中文](README_ZH-HANT.md) | 简体中文 | [日本語](README_JA-JP.md)

[![Crowdin](https://badges.crowdin.net/silver-palace-revelation-gacha-analyzer/localized.svg)](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)

一套用来分析《白银之城》破幕历史记录的软件，支持 Windows 与 Android，一打开各种数据清清楚楚，不用再手动计算啦！

Windows 版的原理是：按下「更新数据」后，会在本机启动一个只跑在您电脑上的捕获程序，并暂时把 Windows 的系统代理指向它。第一次使用时会生成一张只存在您电脑上的根证书，安装到当前用户的证书存储（Windows 会弹出确认窗口，请按「是」），不需要管理员权限。捕获程序只解密白银之城抽卡域名（`*-gacha.silverpalacegame.com`）的连接，从游戏打开破幕记录时发出的请求中取出查询破幕记录所需的参数，这些参数会用于官方破幕记录的 API；其他连接原样转发、不解密。所以要在按下更新后再到游戏内打开破幕记录才能捕获到。全部卡池都捕获到、按下「完成，开始抓取」或取消后，会立即停止捕获并还原系统代理。

Android 版的原理是：按下「更新数据」后，App 会在手机上启动一个本机转发代理，并通过 root 或系统内置的「无线调试」暂时把手机的系统代理指向它。这个代理只拦下白银之城抽卡域名（`*-gacha.silverpalacegame.com`）的连接，其他连接原样转发、不解密。连接被拦下后，游戏会显示「网页无法打开」的错误页，上面带着查询破幕记录用的网址；App 只读取游戏画面上的这个网址，不改动它，直接用来获取查询参数。捕获结束后会立即还原系统代理并断开连接，如果无线调试是本 App 打开的，也会一并关闭。

第一次按下「更新数据」会加载您完整的破幕记录，这可能需要一些时间，完成后会将数据保存在您的设备上，这样下次打开软件就不用再花时间等待数据加载。之后想获取新数据按一下「更新数据」即可，软件会记住先前获取的查询参数，能用就直接用、不用每次重新获取；如果查询参数过期，软件会请您再到游戏打开一次破幕记录以重新获取。

请放心：本软件不会篡改任何游戏文件，也不会读取或篡改游戏内存，不影响游戏本身的运行。Windows 版只会在捕获期间解密白银之城抽卡域名的连接以获取查询参数（其余所有流量原样转发、不解密）；Android 版只会拦下白银之城抽卡域名的连接、读取游戏错误页上的网址，不解密任何连接。所以不会有账号被封禁的风险。如果您被封号，请思考是否因为其他原因被封禁，不要怪我们。

## 多国语言

请帮我们将软件翻译成各国语言！

<https://crowdin.com/project/silver-palace-revelation-gacha-analyzer>

## 下载软件

<a href="https://play.google.com/store/apps/details?id=tw.reh.silverpalace.gacha"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/zh-cn_badge_web_generic.png" alt="去 Google Play 下载" height="80"></a> <a href="https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/releases/latest"><img src="docs/images/zh-Hans/download-windows.svg" alt="立即下载 Windows 版" height="80"></a>

Windows 版在安装或运行时有可能会被杀毒软件拦截。原因是本软件会自行生成并安装一张本机根证书，并在按下更新时暂时更改系统代理、解密白银之城抽卡域名的 HTTPS 连接——这类行为（安装根证书、更改系统代理、解密 HTTPS 连接）与恶意程序相似，特别容易被杀毒误判。但本软件只解密白银之城抽卡域名、捕获结束就还原代理、证书只留在您的电脑上，且为开源可自行查看源代码。如果无法正常运行，请尝试关闭杀毒软件后再运行试试，本软件保证无毒。

<sub>Google Play 和 Google Play 徽标是 Google LLC 的商标。</sub>

### 也有支持其他游戏的版本

- 鸣潮：<https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer>
- 原神：<https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer>
- 未来可能新增支持更多游戏...

## 使用方法

### Windows

1. 启动白银之城，先别打开破幕记录。
2. 打开本软件并按下「更新数据」，软件会启动本机捕获程序并暂时更改系统代理（第一次使用时 Windows 会弹出安装根证书的确认窗口，请按「是」）。
3. 切回游戏打开破幕记录，把「破幕类型」下拉菜单的每个选项都切换一次；软件界面会勾选已捕获到的卡池。
4. 全部卡池都勾选后，软件会自动停止捕获、还原系统代理并开始抓取数据；有卡池在游戏里看不到时（例如首演剧目抽满 50 抽后游戏就不再显示），按下「完成，开始抓取」。之后想再更新只要重复步骤 2，先前获取且仍有效的查询参数会直接沿用。

### Android

1. 第一次按下「更新数据」时，有 root 的设备会直接使用 root；其他设备 App 会引导您设置系统内置的「无线调试」，按画面提示配对一次（需要 Android 11 及以上、连上 Wi‑Fi、允许通知），之后 App 会自己开关无线调试（少数设备不允许 App 获取这项权限，会请您自己开关）。需要 Android 8 及以上；Android 10 及以下的设备必须有 root。第一次使用时 App 也会请您开启「游戏内提示」，捕获时会在游戏画面上显示「已获取」等提示；跳过的话就以手机震动判断。
2. 按下「更新数据」后切到游戏打开破幕记录，依次切换「破幕类型」下拉菜单的每个卡池。游戏里会显示「网页无法打开」，这是正常的。切到每个卡池后，看到「已获取」的提示或手机震动一下，再切下一个。
3. 全部卡池都获取后，回到 App 就会自动开始抓取数据。有卡池在游戏里看不到时（例如首演剧目抽满 50 抽后游戏就不再显示），回到 App 按「完成，开始抓取」。

## 功能与特色

- 支持 Windows 与 Android
- 自动获取查询参数，无需手动粘贴网址：Windows 版通过系统代理与本机根证书，只解密白银之城抽卡域名的连接；Android 版通过 root 或无线调试暂时设置系统代理，只拦下白银之城抽卡域名的连接、读取游戏错误页上的网址
- 支持国际服（暂不支持国服）
- 涵盖所有卡池：限时剧目、限时独白、固定剧目、固定独白、首演剧目
- 多账号（UID）管理：自定义别名、拖动排序、一键切换
- 自动合并新旧数据，不覆盖过往记录，不会因为官方历史记录过期而丢失
- 总抽数及 5★ / 4★ / 3★ 数量与占比统计
- 5★ 与 4★ 双保底进度条，并显示距离保底的剩余抽数
- 5★ / 4★ 平均出货抽数统计（各卡池与整体）
- 各卡池 5★ 时间轴
- 限时卡池的 UP 统计：保底进度从上一个 UP 起算，另外显示距上一个 5★（含歪）的抽数与 UP 平均出货抽数；稀有度分布另列 UP 与非 UP 的数量及占比（只计限时卡池），各卡池页、综合数据页与分享图都会显示
- 5★ 一览：横向陈列抽到过的所有不重复 5★，每个附累计次数徽章、可点开详情；各卡池页、综合数据页与分享图都会显示
- 各卡池最高稀有度数量对比柱状图
- 稀有度分布饼图
- 类型分布饼图
- 历史记录表格：多列排序、关键字搜索（按名称）、稀有度与物品类型筛选、分页
- 自动补上物品图标（来源：[sp.csxylic.com](https://sp.csxylic.com/)，非官方粉丝站）：角色与动机均有图标，表格、时间轴与 5★ 一览都会显示对应图标
- 点击物品打开详情：角色显示称号、属性、身份、定位、介绍与各套时装的立绘；动机显示适用身份、主属性、故事，以及初始与心谜揭示的图；图片可复制或另存（Android 版也能直接分享），并可一键前往白银之城 Wiki 查看
- 一键生成分享图（可选深色 / 浅色主题、UID 全显或只留前三码遮罩），可复制到剪贴板或另存为 PNG 文件，Android 版也能直接通过系统分享
- 账号数据导出 / 导入 JSON
- 云端同步：关联您自己的 Google 账号后，破幕记录自动备份到您的 Google 云端硬盘，并在多台设备间双向同步；删除账号时可勾选一并从云端移除
- 深色 / 浅色主题切换
- 多国语言（[协助翻译](https://crowdin.com/project/silver-palace-revelation-gacha-analyzer)）
- 可在设置开启界面 UID 遮罩（只显示前三码），保护隐私
- 启动时自动检查新版本，也可在设置页手动触发（Android 版通过 Google Play 更新）
- 所有数据默认留在本机、不上传；云端同步为可选功能，启用后也只会备份到您自己的 Google 云端硬盘
- Android 版会显示 AdMob 原生广告（需要同意的地区会先征求同意）；Windows 版没有广告

## 截图

### Windows

![综合数据页](docs/images/zh-Hans/windows/1.png)
![限时剧目页](docs/images/zh-Hans/windows/2.png)
![限时独白页](docs/images/zh-Hans/windows/3.png)
![物品详情显示](docs/images/zh-Hans/windows/4.png)
![分享图生成设置](docs/images/zh-Hans/windows/5.png)
![分享图](docs/images/zh-Hans/windows/6.png)
![等待在游戏中打开破幕记录](docs/images/zh-Hans/windows/7.png)
![设置页](docs/images/zh-Hans/windows/8.png)

### Android 手机

<p>
<img src="docs/images/play-store/screenshots/zh-CN/phone/1.png" alt="综合数据页" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/2.png" alt="限时剧目页" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/3.png" alt="5★ 时间轴与 5★ 一览" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/4.png" alt="限时独白页" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/5.png" alt="物品详情显示" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/6.png" alt="分享图生成设置" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/7.png" alt="等待在游戏中打开破幕记录" width="24%">
<img src="docs/images/play-store/screenshots/zh-CN/phone/8.png" alt="设置页" width="24%">
</p>

### Android 平板

<p>
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/1.png" alt="综合数据页" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/2.png" alt="限时剧目页" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/3.png" alt="5★ 时间轴与 5★ 一览" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/4.png" alt="限时独白页" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/5.png" alt="物品详情显示" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/6.png" alt="分享图生成设置" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/7.png" alt="等待在游戏中打开破幕记录" width="49%">
<img src="docs/images/play-store/screenshots/zh-CN/tablet-10/8.png" alt="设置页" width="49%">
</p>

## 开发

### 前置需求

- Windows 版要在 Windows 上构建；Android 版另需 [Android Studio](https://developer.android.com/studio)（Android SDK）
- [Flutter SDK](https://docs.flutter.dev/install)（版本见 `.fvmrc`，建议用 [FVM](https://fvm.app/) 安装）
- [Rust toolchain](https://rustup.rs/)（stable）
- 运行 `flutter doctor`，根据提示补齐缺少的工具

### 获取源代码并安装依赖

```bash
git clone https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer.git
cd silver-palace-revelation-gacha-analyzer
flutter pub get
```

Rust 会在 `flutter run` / `flutter build` 时由 `rust_builder/` 的 cargokit 自动编译，无需手动 `cargo build`（但需先安装 Rust toolchain）。

### 开发模式运行

```bash
flutter run -d windows        # Windows
flutter run -d <device id>    # Android 真机或模拟器（ID 用 flutter devices 查）
```

### 云端同步凭据（可选）

云端同步（Google 云端硬盘备份）需要 Google OAuth 凭据。未设置时其他功能完全不受影响，仅设置页的云端同步区块显示未设置提示。

要在自己的构建中启用：

1. 到 [Google Cloud Console](https://console.cloud.google.com/) 创建项目，启用 **Google Drive API**，配置 OAuth 同意屏幕（scopes：`.../auth/drive.appdata` 与 `email`），创建「**桌面应用**」类型的 OAuth 客户端。
2. 在项目根目录创建 `secrets/cloud_sync_defines.json`（已被 git 忽略）：

   ```json
   {
     "CLOUD_SYNC_CLIENT_ID": "您的 client id",
     "CLOUD_SYNC_CLIENT_SECRET": "您的 client secret"
   }
   ```

3. 运行时带入该文件（JetBrains IDE 可直接选内置的「main.dart (cloud sync + ads)」运行配置（会一并带入下方的 `secrets/ads_defines.json`，两个文件都要存在）；`build_release.ps1` 打包时会自动检测）：

   ```bash
   flutter run -d windows --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

4. Android 沿用同一个 `secrets/cloud_sync_defines.json`，但要在**同一个** Google Cloud 项目再创建一个「**Android**」类型的 OAuth 客户端：软件包名称填 `tw.reh.silverpalace.gacha`，SHA-1 填签署 APK 那把密钥的指纹（开发用 debug 密钥可用 `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android` 查询）。这个客户端的 ID 不需要放进配置文件，Google 会用软件包名称和签名比对。必须和桌面版客户端在同一个项目，两边才会读写同一份同步文件。

   ```bash
   flutter run -d <设备 ID> --dart-define-from-file=secrets/cloud_sync_defines.json
   ```

### 广告 ID（选用，Android）

Android 原生广告的 AdMob ID 同样在构建时注入，不写进源代码。要在自己的构建投放正式广告，在项目根目录创建 `secrets/ads_defines.json`（已被 git 忽略），并和云端同步配置文件一起带入：

```json
{
  "ADMOB_APP_ID": "ca-app-pub-xxxxxxxxxxxxxxxx~yyyyyyyyyy",
  "ADMOB_NATIVE_UNIT_ID": "ca-app-pub-xxxxxxxxxxxxxxxx/wwwwwwwwww"
}
```

```bash
flutter run -d <device id> --dart-define-from-file=secrets/cloud_sync_defines.json --dart-define-from-file=secrets/ads_defines.json
```

没有这个文件、或非 release 构建时，一律使用 Google 官方测试广告 ID，只会显示测试广告。

### Rust ↔ Dart 桥接代码生成

修改 `rust/src/api/` 内的 Rust 函数后，重新生成桥接代码。第一次使用前先安装 codegen 工具：

```bash
cargo install flutter_rust_bridge_codegen --version 2.12.0
```

之后每次修改 API 都运行：

```bash
flutter_rust_bridge_codegen generate
```

生成的文件位于 `lib/src/rust/`。

### 编译生产版

Windows：

```bash
flutter build windows --release
```

输出：`build\windows\x64\runner\Release\`

Android：

```bash
flutter build apk --release        # 直接安装用的 APK
flutter build appbundle --release  # 上传 Google Play 用的 AAB
```

输出：`build/app/outputs/flutter-apk/app-release.apk`、`build/app/outputs/bundle/release/app-release.aab`

要用自己的密钥签名，在 `android/key.properties`（已被 git 忽略）填入 `storeFile`、`storePassword`、`keyAlias`、`keyPassword`；没有这个文件时会用 debug 密钥签名。

### 运行测试

```bash
flutter test
cargo test --manifest-path rust/Cargo.toml
```
