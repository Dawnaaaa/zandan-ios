# 攒单助手 · 原生 iOS 版

用 SwiftUI 写的 iOS 客户端：**数据全部存在本机**，提醒走 `UNUserNotificationCenter` 本地通知，不依赖服务器，也不需要 Bark。

这个目录本身就是 git 仓库根（只包含 iOS 部分，网页版不在本仓库内）。Xcode 工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 的 `project.yml` 生成（手写 pbxproj 在 Windows 上不好维护），GitHub Actions 负责编译未签名 `.ipa`。

## 功能

- **攒单任务**：多阶段（每阶段：名称 / 第几天标记 / 起止时间）；当前阶段打卡后推进下一阶段，最后阶段打卡后完成一轮并重置；卡片显示轮次与 `x / y` 进度；任务和阶段都能增删改。
- **普通提醒**：按「时间 + 每天 / 每周某天 / 每月某日」重复的本地通知。
- **淘宝链接**：新建/编辑时粘贴分享文本（短链、口令、完整链接混排）会自动提取链接，短链会跟随重定向解析到真实商品页；详情和卡片都能一键打开淘宝（`taobao://`，打不开时回落 https），也可以复制链接。纯淘口令（￥…￥）无法解析，会明确提示先在淘宝里「分享 → 复制链接」。
- **提醒节奏可调**：阶段时间窗内按常规间隔重复提醒（默认 60 分钟），窗口结束前最后一段「临界时间」改用更密的间隔（默认最后 60 分钟每 15 分钟一次）；打卡即停，窗口结束后当天不再提醒，进入下一阶段按新阶段重新排。设置页可改这四项并显示「已排条数 / 额度」（系统上限 64，App 保守按 60，超量时优先保留最近的提醒）。
- **本地通知**：攒单任务在当前阶段的时间窗开始时提醒；点击通知直接进入对应任务，通知上还带「一键打卡」按钮；每次数据变更或回到前台都会**按需重建**排程，并控制在系统待发通知上限（60 条）以内。
- **本地存储**：任务写在沙盒 `Application Support/Zandan/tasks.json`，原子写入，重启不丢。
- **设置页**：只保留通知开关、系统权限状态、重新排程、任务数量、版本。

## 目录

```
.                          # 本目录 = 仓库根
├─ project.yml             # XcodeGen 工程定义
├─ Zandan/
│  ├─ Info.plist
│  ├─ ZandanApp.swift      # App 入口 + 通知点击跳转
│  ├─ Models.swift         # 任务/阶段模型 + 时间工具
│  ├─ TaskStore.swift      # JSON 本地存储 + 打卡推进
│  ├─ NotificationScheduler.swift  # 本地通知排程
│  ├─ Views/               # 列表 / 详情 / 编辑 / 设置
│  └─ Assets.xcassets/
├─ .github/workflows/ios-ipa.yml   # 编译 + 打包未签名 IPA
└─ .gitignore
```

## 一、把仓库推到 GitHub

本目录已经 `git init`（分支 `main`），但**没有 remote**，需要你提供 GitHub 仓库地址。

1. 在 GitHub 新建一个**空仓库**（不要勾选自动生成 README），建议设为 **Public**：公共仓库 Actions 完全免费；私有仓库会消耗每月免费额度（macOS runner 约 2000 分钟/月，本项目一次构建约 2～4 分钟）。
2. 推送（仓库根就是这个目录）：

```bash
cd d:\01-Dawn\0-Project\zandan-app\ios
git add -A
git commit -m "feat: SwiftUI zandan app with local notifications + unsigned IPA workflow"
git remote add origin https://github.com/<你的用户名>/<仓库名>.git
git push -u origin main
```

私有仓库推送需要凭据（Personal Access Token 或 GitHub CLI `gh auth login`），这一步我无法代做。

`.gitignore` 已排除生成的 `*.xcodeproj`、`build/`、`Payload/`、`*.ipa` 等构建产物。

## 二、下载编译好的 IPA

推送后 Actions 会自动跑 `Build unsigned IPA`（也可手动：仓库 **Actions → Build unsigned IPA → Run workflow**）。

1. 进入该次运行，等 `build` 任务变绿。
2. 页面底部 **Artifacts** 下载 `Zandan-unsigned-ipa`（zip）。
3. 解压得到 `Zandan.ipa`。

构建只做三步：`xcodegen generate` 生成工程 → `xcodebuild -sdk iphoneos CODE_SIGNING_ALLOWED=NO` 编译 → 把 `.app` 放进 `Payload/` 压缩成 `.ipa`。**不需要证书，也不需要任何 secret**。

## 三、用 TrollStore（巨魔）安装

1. 把 `Zandan.ipa` 传到 iPhone（AirDrop / 微信文件传输 / iCloud 云盘 / 数据线皆可）。
2. **方式 A**：在「文件」App 里长按 IPA → 分享 → 用 **TrollStore** 打开 → Install。
   **方式 B**：打开 TrollStore → `Apps` 标签 → 右上角 `+` → 选择 `Zandan.ipa` → Install。
3. 回到桌面即可看到「攒单助手」。TrollStore 会在安装时自动为未签名 App 做 ad-hoc 签名，所以不需要开发者证书。

首次打开请允许通知权限；如果误点了拒绝，到「设置 → 通知 → 攒单助手」重新打开，App 内设置页也提供了跳转按钮。

## 四、验证状态（重要）

本地是 Windows，**无法编译 iOS**，这份代码尚未经过一次真实构建验证。请推送后确认 Actions 结果：

- 绿色 ✅：直接下载 artifact 安装。
- 红色 ❌：把 `Build app (unsigned)` 步骤的报错发我，我按日志修。

已知需要真实构建确认的点：iOS 15.0 部署目标 + XcodeGen 生成的工程结构、AppIcon（单尺寸 1024 图）能否被 `actool` 正常处理。

## 与网页版的差异

- 去掉了 Bark、公网打卡链接、HMAC 签名、`publicBaseUrl` 等服务端概念；打卡变成 App 内/通知内的一键操作。
- 淘宝链接：网页版 `server.js` 只把 `https://` 换成 `taobao://`（不解析短链）；iOS 版新增了粘贴识别 + 短链重定向解析 + 复制链接，淘口令无法自动解析时会明确报错。
- 「第几天标记」（`offsetDay`）仅用于展示，与网页版一致，不参与通知时间计算。
