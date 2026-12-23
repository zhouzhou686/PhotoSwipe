# 相册整理 (PhotoSwipe) — 极简 iPhone 滑动整理相册 App

打开即展示你 iPhone 相册里的照片，**按时间倒序（从最新拍的照片开始）** 逐张推送：

- **上滑**：立即触发 iOS 系统删除确认框，确认后移入系统「最近删除（回收站）」，自动推送下一张；取消则平滑弹回。
- **左滑**：暂不处理，直接跳过并推送下一张。
- **右滑**：查看上一张照片（若已经是最新一张，会轻提示并平滑弹回）。
- **下滑**：弹出底部相簿选择器，支持归入 iPhone **已有相簿**，也支持直接**新建相簿**并立刻归入，完成后自动推送下一张。
- **断点续刷**：自动记住每个筛选视图上次整理到的照片（含拍摄时间兜底，即使外部删掉该照片也能准确接续），并支持一键「回到最新」。
- **顶部快捷筛选**：支持在 **全部 / 仅截屏 / 有备注 / 搜备注 / 按月份跳转**（带年份分组与月份封面缩略图）之间秒切。
- **零照片占用的纯文本备注与关键词搜索**：仅存储 `照片 ID → 纯文本` 索引，不复制原图、不触发 iCloud 原图下载、不影响「优化 iPhone 储存空间」；支持卡片右下角一键写备注、2 行半透明预览、多关键词搜索备注，以及导出/导入 `.json` 备份到 iPhone「文件 / iCloud 云盘」。

---

## 目录结构

```text
PhotoSwipe/
├── project.yml                           # XcodeGen 工程描述（iOS 16.0+）
├── .github/workflows/build-ipa.yml       # GitHub Actions 云端打包 IPA 工作流
├── Resources/
│   ├── Info.plist                        # 相册读写权限声明与基础配置
│   └── Assets.xcassets/                  # 应用图标与主题色
└── Sources/
    ├── PhotoSwipeApp.swift               # App 入口
    ├── Models/
    │   ├── PhotoAlbumItem.swift          # 系统相簿模型
    │   ├── PhotoFilterModels.swift       # 筛选模式、月份分组与断点续刷存储（UserDefaults）
    │   └── PhotoNoteModels.swift         # 纯文本备注索引存储与 JSON 文件备份模型
    ├── Services/
    │   └── PhotoLibraryService.swift     # PhotoKit 读写、倒序加载、筛选索引、断点续刷、备注检索与相簿管理
    └── Views/
        ├── ContentView.swift             # 主滑动卡片界面、顶部快捷筛选栏与手势/触感反馈
        ├── PhotoCardView.swift           # 单张照片展示、拍摄时间/实况/截屏角标、备注预览与四向遮罩
        ├── AlbumPickerSheet.swift        # 底部相簿选择器（搜索已有相簿 + 新建相簿）
        ├── MonthPickerSheet.swift        # 按年份分组的月份快速跳转选择器
        ├── NoteEditorSheet.swift         # 照片纯文本备注/批注编辑弹窗
        └── NoteSearchSheet.swift         # 按关键词搜备注（含导出/导入 JSON 备份）
```

---

## 无 Mac 安装到 iPhone 完整步骤（GitHub Actions 云端打包）

### 第一步：上传代码到 GitHub 并云端生成 `.ipa`

1. 在 GitHub 上新建一个仓库（公开或私有均可）。
2. 将整个 `PhotoSwipe/` 目录内的所有文件（注意包含隐藏目录 `.github/workflows/build-ipa.yml`）上传或 `git push` 到仓库的 `main` 分支。
3. 打开仓库页面的 **Actions** 标签页，等待 `Build iOS IPA (Unsigned)` 工作流自动运行完成（约 2–3 分钟，也可以手动点击 **Run workflow**）。
4. 点进运行成功的记录，在页面底部 **Artifacts** 区域下载 `PhotoSwipe-unsigned-ipa`，解压得到 `PhotoSwipe-unsigned.ipa`。

### 第二步：在 Windows 电脑或 iPhone 上自签名安装

下面任选一种免费方案（使用你自己的普通 Apple ID 即可，无需 \$99 开发者账号）：

#### 方案 A：Sideloadly（Windows 最省心）
1. 在 Windows 电脑下载安装 [Sideloadly](https://sideloadly.io/) 和苹果官方版 iTunes / iCloud（非微软商店版）。
2. 用数据线连接 iPhone 到电脑，点击信任此电脑。
3. 把 `PhotoSwipe-unsigned.ipa` 拖进 Sideloadly，填入 Apple ID 后点击 **Start** 即可自动签名并安装到 iPhone。
4. 首次打开前，在 iPhone 上依次打开：**设置 → 通用 → VPN与设备管理 → 信任你的 Apple ID 开发者证书**，以及 **设置 → 隐私与安全性 → 开发者模式**（iOS 16+ 需要开启一次）。

#### 方案 B：SideStore / AltStore（支持每 7 天自动续签）
1. 普通免费 Apple ID 自签名的 App 有效期为 7 天；如果不想每周连电脑，可使用 [SideStore](https://sidestore.io/)（首次用电脑配对后，以后直接在 iPhone 连 Wi-Fi 即可一键续签）或 [AltStore](https://altstore.io/)。
2. 在 SideStore / AltStore 中点击左上角 `+` 导入 `PhotoSwipe-unsigned.ipa` 安装即可。

---

## 如果以后有 Mac + Xcode

在 `PhotoSwipe/` 目录下执行：

```bash
brew install xcodegen
xcodegen generate
open PhotoSwipe.xcodeproj
```

在 Xcode 中选择自己的 Apple ID Team，连接 iPhone 直接按 `Cmd + R` 运行。
