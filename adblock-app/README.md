# 去广告（AdBlockTroll）

一个极简的 iOS 本地 DNS 去广告 App，巨魔 TrollStore 安装。开启后在手机本地起一条只处理 DNS 的隧道：命中广告联盟名单的域名解析直接回 `0.0.0.0` / `::`，开屏广告素材拉不下来就会被跳过；其他流量不经过任何服务器，正常上网不受影响。

内置名单覆盖：Sigmob（`sigmob.cn`）、腾讯优量汇（`gdt.qq.com`、`ugdtimg.com`）、穿山甲（`pangolin-sdk-toutiao*.com`、`pglstatp-toutiao.com`）、百度联盟（`mobads.baidu.com`）、AnyThink（`anythinktech.com`）、快手联盟（`open.e.kuaishou.com`、`adukwai.com`）。不整域拦 `qq.com` 这类混合域名，避免误伤正常功能。

## 安装（巨魔）

1. 在本仓库 Releases 里下载 `AdBlockTroll.tipa`（或 `.ipa`，两个文件内容一样）。
2. 用巨魔 TrollStore 打开安装（文件 App 里长按 → 分享 → 巨魔，或在巨魔里点 + 导入）。
3. 打开「去广告」，拨动开关，系统弹「添加 VPN 配置」时点**允许**，按提示输锁屏密码。
4. 状态栏出现 VPN 图标就是开好了。

## 使用

- **测开屏广告**：先清掉目标 App 的缓存（App 内清缓存，没有就卸载重装，注意变身类 App 的状态会重置），杀掉 App 后在去广告开启状态下重新打开。广告素材如果已经缓存在本地，拦域名也挡不住旧素材。
- **看效果**：App 首页有今日/累计拦截数和最近拦截日志，打开带广告的 App 后数字涨了就是在干活。
- **加名单**：在「自定义拦截域名」里填域名（比如 `ads.example.com`），按后缀匹配，子域名一并拦。开着隧道时添加会实时生效，不用重启。
- **上游 DNS**：没被拦的域名用它解析，国内默认阿里 `223.5.5.5`，也可换腾讯 `119.29.29.29` 或 Google `8.8.8.8`。

## 注意

- **和机场代理不能同时开**：iOS 同一时间只能开一个 VPN。开去广告时机场会断开，开机场时去广告会失效，哪个需要开哪个。
- 这是 DNS 层拦截，有几种情况拦不住：广告走 HTTPDNS（绕过系统 DNS）、素材已缓存、广告从 App 自己服务器同域下发。遇到这种只能靠代理规则或清缓存。
- 拦截名单更新方法：在 App 里加自定义域名即可；要改内置名单就改 `Shared/Blocklist.swift` 重新打包。

## 自己打包

源码是原创的 SwiftUI + PacketTunnel 工程，用 XcodeGen 生成：

```bash
brew install xcodegen ldid
python3 scripts/make_icon.py
xcodegen generate
xcodebuild -project AdBlockTroll.xcodeproj -target AdBlockTroll \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
bash scripts/package.sh   # ldid 假签名 + 打包 .ipa/.tipa
```

也可以直接推到 GitHub，Actions 的 macOS 机器会自动构建并发布 Release。普通免费 Apple ID 签名会丢掉 Network Extension 权限装了也开不了，必须巨魔安装（或付费开发者账号签名）。

<!-- build retry 2026-12-27 -->
