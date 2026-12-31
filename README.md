# 抢票助手

火车/机票查询、预设抢票任务、开售倒计时强提醒、余票监控。提交订单在 12306 官方页完成，不绕过验证码、不做自动下单机器人。

## PWA 版（iPhone 直接用）
`index.html` + `manifest.json` + `sw.js` + 图标。Safari 打开后「分享 → 添加到主屏幕」全屏使用。
火车余票走 12306 官方接口；网页跨域受限时显示明确标注的演示数据，可在「我的」填自有代理地址查真实余票，或一键去官方页。

## 原生版（SwiftUI，真实余票直连）
源码在 `swiftui/TicketAssistant/`，xtool/XcodeGen 工程在 `xtool-project/`。
原生 App 无跨域限制，余票接口直连已在服务端验证可返回真实数据。

### 为什么这里没有现成 IPA
Linux 环境已装 xtool 1.27 并验证可用，但编译 iOS App 必须用 Apple 官方 iOS SDK，
该 SDK 只能用自己的 Apple ID 从 developer.apple.com 下载 Xcode.xip（约 2GB），
Apple 不允许第三方分发，本机也没有 Swift 工具链。因此无法在此直接产出可签名的 arm64 二进制；
硬造一个空壳 IPA 签了也打不开，故不交付假包。

### 两条真实出 IPA 的路
1. GitHub 云端编译（推荐，不用 Mac）：把本目录推到你的 GitHub 仓库，
   Actions 里手动运行 `Build unsigned IPA`，下载产物 `TicketAssistant-unsigned.ipa`，
   用你的签名软件签名安装。
2. 本机 xtool：装 Swift 工具链后，用自己的 Apple ID 下载 Xcode.xip，
   `xtool sdk install Xcode.xip`，在 `xtool-project/` 执行 `xtool dev build --ipa`。

未签名 IPA 结构：`Payload/TicketAssistant.app/`（Mach-O arm64 可执行文件 + Info.plist + 资源），
zip 后改后缀 .ipa。Info.plist 已备好并校验。

<!-- build trigger 2026-12-31 -->
