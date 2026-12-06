# Defilade 繁體中文（台灣）本地化模組 / Traditional Chinese (Taiwan) Localization

專為 **Defilade（含 Demo）** 打造的繁體中文（台灣用語）執行期介面漢化模組，需搭配 **[DefiladeSE](https://www.nexusmods.com/defilade/mods/3)** 載入，無須修改遊戲主程式（`Defilade.exe`）或拆包 `Defilade.pck`。

> 本發布版為**純漢化版**，僅執行字型掛載與介面翻譯，不包含任何文本掃描或 UI 匯出寫檔功能。

---

## 前置需求（Requirements）

- **[DefiladeSE — Defilade Script Extender & Mod Menu](https://www.nexusmods.com/defilade/mods/3)**（必須先安裝，支援 Vortex 或手動安裝）

---

## 主要特色

- **道地台灣用語**：主選單、設定選項、地圖、陣營、教學模式（含教官即時字幕與步驟卡）、生產側欄與全部單位／建築懸浮說明、操作說明表、高階指揮狀態提示、無線電通訊、小隊戰術列、小隊操作面板與單兵／載具資訊卡。
- **保留軍武縮寫與人名**：`DMR`、`AR`、`LMG`、`SUP`、`RPG` 等武器職稱與士兵姓名保留原文，閱讀直覺不混亂。
- **開箱即用繁中字型**：自動掛載 Windows 微軟正黑體（支援 `F9` 選單切換字型、字重與加粗），亦可自行放入 `.ttf`/`.otf` 字型至 `fonts/` 資料夾。
- **零閃爍與原生半透明 UI**：不修改遊戲原檔，停用或卸載時自動還原英文原文。
- **即時熱重載**：遊戲內隨時按 `F7` 熱重載，或按 `F9` 開啟 Mod Menu 即時開關。

---

## 安裝方式（Installation）

1. 先安裝前置模組 **[DefiladeSE](https://www.nexusmods.com/defilade/mods/3)**（可透過 Vortex 或手動解壓至遊戲根目錄）。
2. 前往 [Releases](https://github.com/wunyee/defilade-zh-tw/releases/latest) 下載最新的 `defilade-zh-tw-localization-v1.0.0.zip`。
3. 將壓縮檔直接解壓縮至 **Defilade 遊戲根目錄**（例如 `C:\Program Files (x86)\Steam\steamapps\common\Defilade Demo\`），確認路徑結構如下：
   ```text
   Defilade Demo/
   └── mods/
       └── zh_tw_localization/
           ├── mod.json
           ├── main.gd
           ├── translations_zh_tw.json
           ├── patterns_zh_tw.json
           └── fonts/
   ```
4. 透過 Steam 啟動遊戲即可自動套用繁體中文。

---

## 遊戲內操作與設定

- **`F9`**：開啟 DefiladeSE Mod Menu → `繁體中文（台灣）本地化`，可調整：
  - 啟用／停用繁體中文翻譯（即時還原原文）
  - 繁體中文字型選擇（微軟正黑體 UI、思源黑體、台北黑體、自訂 `fonts/` 等）
  - 字型粗細與加粗強度
  - 隱藏主選單 Bug 回報教學視窗（預設關閉）
- **`F7`**：即時熱重載翻譯與字型設定。

---

## 移除方式（Uninstallation）

直接刪除 `mods/zh_tw_localization/` 資料夾即可，不會對遊戲本體或存檔造成任何影響。

---

## English Summary

A runtime **Traditional Chinese (Taiwan)** localization mod for **Defilade**, requiring **[DefiladeSE](https://www.nexusmods.com/defilade/mods/3)**.
- Pure localization only (zero disk writes, no text scanning or UI dumping).
- Install **[DefiladeSE](https://www.nexusmods.com/defilade/mods/3)** first, then extract `mods/zh_tw_localization/` into your Defilade installation folder and launch via Steam.
- Press `F9` for Mod Menu settings (enable/disable, font & weight options) or `F7` to hot-reload.

---

## 授權條款（License）

本模組採 [MIT License](LICENSE) 釋出。
