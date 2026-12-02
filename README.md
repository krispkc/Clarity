<p align="center">
  <img src="docs/images/hero.png" alt="Clarity" width="900">
</p>

<p align="center">
  <a href="../../releases/latest"><b>下載 Clarity</b></a>
</p>

Clarity 是一個 Windows 清理工具。能清的都清乾淨，但不亂刪；刪錯了也能放回。

## 功能

<img src="docs/images/junk.png" alt="垃圾清理" width="900">

**垃圾清理**：清掉暫存檔、各種快取和更新殘檔，清完直接看到多出多少空間。正在使用中的檔案會自動跳過。

<img src="docs/images/remove.png" alt="徹底移除" width="900">

**徹底移除**：先跑程式自己的解除安裝，再找出它留下的檔案、登錄檔、服務、排程和捷徑。程式已經刪掉了也能用名稱找殘留，或直接掃整台電腦。

<img src="docs/images/restore.png" alt="復原紀錄" width="900">

**復原紀錄**：每次移除前都會先備份，30 天內可以放回去。

其他功能：

- **電腦健檢**：處理器、記憶體、硬碟、防毒、當機紀錄，一頁看完。
- **安裝追蹤**：記下新程式裝了什麼，之後移除時照紀錄清乾淨。
- **開機啟動**：關掉不需要開機就跑的程式。
- **空間分析**：找出是哪個資料夾佔空間。

## 安裝

1. 到 [Releases](../../releases/latest) 下載 `Clarity-Setup.exe`。
2. 雙擊執行。

不需要系統管理員權限就能安裝。之後有新版，Clarity 會在左下角提醒你。

> 安裝檔沒有數位簽章，第一次執行時 Windows 可能會跳出藍色警告。按「其他資訊」→「仍要執行」就可以。

不想執行 exe 的話，也可以下載 `Clarity.zip`，解壓縮後雙擊 `setup.cmd`。

## 系統需求

- Windows 11（Windows 10 應該也能用，但還沒測過）
- 不用另外裝任何東西

## 解除安裝

到「設定 → 應用程式」找到 Clarity，按解除安裝。

備份和追蹤紀錄預設會留著，解除安裝時會問你要不要一起刪。

## 安全

- 系統檔案和使用中的檔案不會動。
- 不確定的項目預設不勾選。
- 登錄檔一律先備份；檔案預設放進資源回收筒。
- 動到登錄檔或服務前，會先建立系統還原點。
- 永久刪除前會再確認一次。

## 資料放在哪

| 內容 | 位置 |
| --- | --- |
| 程式 | `%LOCALAPPDATA%\Programs\Clarity` |
| 設定、追蹤紀錄 | `%LOCALAPPDATA%\Clarity` |
| 備份 | `文件\Clarity\備份` |

## 授權

[MIT](LICENSE)
