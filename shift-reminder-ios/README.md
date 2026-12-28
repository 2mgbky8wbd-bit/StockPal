# 倒班提醒 iOS

参考开源项目 9600bits/shift-reminder-android（MIT）的功能逻辑从零实现的 iOS 版，未复制其代码，未使用小米 MiSans 字体。

功能：排班模板与自定义循环、参考日期校准、首页今明班次与倒计时、月历查看与单日改班、上班本地提醒、月统计、自定义颜色桌面小组件（主题色/背景色预设 + 自定义取色）。数据只存本机（App Group UserDefaults），无账号、无联网、无遥测、无广告。

构建：XcodeGen 生成工程，GitHub Actions macos-14 未签名构建 + ldid 假签名打包 .tipa，巨魔 TrollStore 安装。iOS 15+。

构建重试标记 1。

构建重试标记 2。
