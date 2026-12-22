# Translating

English | [繁體中文](#翻譯說明)

You can fix a translation or add a new language by opening a pull request on GitHub. You do not need to install anything; the GitHub website is enough.

Only found a typo, or not used to pull requests? [Open an issue](https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/issues/new) and tell us the language, the current text and your suggestion.

## What to translate from

Use **Traditional Chinese first and English second**: Traditional Chinese is the original text, and English is the reference if you do not read Chinese. If the two differ, follow the Traditional Chinese.

| Content | Traditional Chinese (original) | English | Other languages |
|---|---|---|---|
| Text in the app | [`lib/l10n/app_zh.arb`](../lib/l10n/app_zh.arb) | [`lib/l10n/app_en.arb`](../lib/l10n/app_en.arb) | `lib/l10n/app_<language>.arb` |
| Android app name and pairing notifications | [`values-zh-rTW/strings.xml`](../android/app/src/main/res/values-zh-rTW/strings.xml) | [`values/strings.xml`](../android/app/src/main/res/values/strings.xml) | `values-<Android code>/strings.xml` in [`android/app/src/main/res`](../android/app/src/main/res) |

Notes on where a text is used are the `description` entries in `app_zh.arb` and `app_en.arb`. The other files contain only translations.

For in-game terms, use the official wording listed in the [glossary](術語表.md) (written in Chinese, with a table for each term).

## Fix an existing translation

1. Open the file of your language in [`lib/l10n`](../lib/l10n) and press the pencil icon (**Edit this file**). GitHub creates your own copy (fork) if you need one.
2. Change the text on the right side of the colon.
3. Press **Commit changes...**, then **Propose changes**, then **Create pull request**.

## What must stay the same

- The key on the left side of the colon, for example `"contributorsTitle"`.
- Placeholders in braces, for example `{count}` or `{star}`. You can move them within the sentence.
- In plurals such as `{count, plural, =1{1 minute ago} other{{count} minutes ago}}`, only translate the text inside the inner braces. You can use the plural forms your language needs (`one`, `few`, `many`...), but always keep `other`.
- Symbols such as `\n` (line break) and `\"` (quotation mark), and the comma at the end of each line. In `strings.xml`, write `\'` and `\"` for quotation marks.

## Add a new language

1. Copy all of `app_en.arb` into a new file, `lib/l10n/app_<language>.arb`, for example `app_ja.arb` for Japanese.
2. Set `@@locale` to the same code as the file name, and `localeNativeName` to the name of the language in that language.
3. Delete the entries whose key starts with a single `@`. Keep `@@locale`.
4. Translate the texts. Every key must be there, so leave the English text for anything you have not translated yet.
5. Open a pull request. We can add the Android files and settings for you; the automatic checks stay red until that is done, which is fine.

If you want to do the Android part as well: add `values-<Android code>/strings.xml`, add the language to [`locales_config.xml`](../android/app/src/main/res/xml/locales_config.xml), and update the number of languages in [`arb_terms_test.dart`](../test/l10n/arb_terms_test.dart).

Android folder codes are not always the same as the ARB file codes. Most languages use the same code, but regions are written with `-r`, and a few languages use a different code:

| Language | `lib/l10n` | `res` | `locales_config.xml` |
|---|---|---|---|
| Japanese (same code) | `app_ja.arb` | `values-ja` | `ja` |
| Portuguese (Brazil) | `app_pt_BR.arb` | `values-pt-rBR` | `pt-BR` |
| Simplified Chinese | `app_zh_Hans.arb` | `values-zh-rCN` | `zh-Hans` |
| Hebrew | `app_he.arb` | `values-iw` | `he` |
| Norwegian | `app_no.arb` | `values-nb` | `nb` |

## Your name in the app

The Contributors page shows the translators of each language. To be listed, add your name to `localeTranslator` in your language's file. A link is optional:

```json
"localeTranslator": "<a href=\"https://github.com/your-name\">Your name</a>",
```

After you open the pull request, automatic checks look for missing texts and placeholders, and we review it before merging. Thank you for your help!

---

# 翻譯說明

[English](#translating) | 繁體中文

您可以在 GitHub 開 PR (Pull Request) 修正翻譯或新增語言。不需要安裝任何東西，用 GitHub 網頁就能完成。

只是發現錯字，或不熟悉 PR？歡迎[開 issue](https://github.com/GoneTone/silver-palace-revelation-gacha-analyzer/issues/new) 告訴我們語言、目前的文字和您建議的寫法。

## 翻譯時參考哪個語言

**優先參考繁體中文，其次為英文**：繁體中文是原文，看不懂中文時再參考英文。兩者意思不同時，以繁體中文為準。

| 內容 | 繁體中文（原文） | 英文 | 其他語言 |
|---|---|---|---|
| App 內的文字 | [`lib/l10n/app_zh.arb`](../lib/l10n/app_zh.arb) | [`lib/l10n/app_en.arb`](../lib/l10n/app_en.arb) | `lib/l10n/app_<語言>.arb` |
| Android 的 App 名稱與配對通知 | [`values-zh-rTW/strings.xml`](../android/app/src/main/res/values-zh-rTW/strings.xml) | [`values/strings.xml`](../android/app/src/main/res/values/strings.xml) | [`android/app/src/main/res`](../android/app/src/main/res) 裡的 `values-<Android 代碼>/strings.xml` |

文字用在哪裡的說明，寫在 `app_zh.arb` 和 `app_en.arb` 的 `description`；其他語言的檔案只有翻譯。

遊戲用語請用[術語表](術語表.md)裡的官方譯名。

## 修正現有翻譯

1. 在 [`lib/l10n`](../lib/l10n) 開啟您的語言的檔案，按鉛筆圖示（**Edit this file**）。需要時 GitHub 會自動幫您建立一份自己的副本（fork）。
2. 修改冒號右邊的文字。
3. 依序按 **Commit changes...**、**Propose changes**、**Create pull request**。

## 不能更動的部分

- 冒號左邊的名稱，例如 `"contributorsTitle"`。
- 大括號裡的代號，例如 `{count}`、`{star}`。可以在句子裡調整位置。
- 單複數寫法，例如 `{count, plural, =1{1 minute ago} other{{count} minutes ago}}`，只翻譯內層大括號裡的文字。可以依您的語言增減單複數類別（`one`、`few`、`many` 等），但一定要保留 `other`。
- `\n`（換行）、`\"`（引號）等符號，以及每行結尾的逗號。`strings.xml` 裡的引號要寫成 `\'` 和 `\"`。

## 新增語言

1. 把 `app_en.arb` 的全部內容複製到新檔案 `lib/l10n/app_<語言>.arb`，例如日文是 `app_ja.arb`。
2. 把 `@@locale` 改成和檔名相同的代碼，`localeNativeName` 改成該語言自己的名稱。
3. 刪除名稱以單一個 `@` 開頭的項目，保留 `@@locale`。
4. 翻譯文字。每個項目都要在，還沒翻譯的先保留英文。
5. 開 PR。Android 的檔案和設定可以由我們補上；補上之前自動檢查會顯示失敗，不用在意。

想一併處理 Android 的話：新增 `values-<Android 代碼>/strings.xml`、把語言加進 [`locales_config.xml`](../android/app/src/main/res/xml/locales_config.xml)，並更新 [`arb_terms_test.dart`](../test/l10n/arb_terms_test.dart) 裡的語言數量。

Android 資料夾的語言代碼不一定和 ARB 檔名相同。多數語言一樣，但地區要用 `-r` 表示，少數語言的代碼也不同：

| 語言 | `lib/l10n` | `res` | `locales_config.xml` |
|---|---|---|---|
| 日文（代碼相同） | `app_ja.arb` | `values-ja` | `ja` |
| 葡萄牙文（巴西） | `app_pt_BR.arb` | `values-pt-rBR` | `pt-BR` |
| 簡體中文 | `app_zh_Hans.arb` | `values-zh-rCN` | `zh-Hans` |
| 希伯來文 | `app_he.arb` | `values-iw` | `he` |
| 挪威文 | `app_no.arb` | `values-nb` | `nb` |

## 在 App 內列出您的名字

「貢獻名單」頁會列出各語言的翻譯者。想列名的話，請把名字加到您的語言檔案的 `localeTranslator`，連結可加可不加：

```json
"localeTranslator": "<a href=\"https://github.com/your-name\">您的名字</a>",
```

開 PR 後會自動檢查有沒有漏掉的文字和代號，我們看過後就會合併。謝謝您的協助！
