# 持仓参谋 (StockPal)

自用 A 股持仓诊断 App：添加持仓 → 自动拉行情和日K → 算均线/量能/位置 → 生成操作建议 + 交易日推送提醒。

## 功能

- **添加持仓**：输入6位代码自动识别市场（沪6、深0/3、北交所4/8/9开头），数量/成本选填（算浮动盈亏）
- **一键刷新**（或下拉刷新）：
  - 每只票：现价、涨跌、今开/昨收/高低、换手、成交额
  - 自动计算 MA5/10/20/60、量比（今日量/20日均量）、20日涨幅、60日区间位置
  - 生成诊断：一句话定性（主升浪/多头排列/高位震荡/超跌反弹/箱体整理/下降趋势）+ 支撑压力位 + 具体操作建议 + 形态分（0-100）
- **持仓体检卡**：形态最好/最弱、各状态计数、仓位结构建议
- **隔夜美股**：纳指/标普/道指/半导体ETF 涨跌
- **推送提醒**：交易日 9:20「开盘作战计划」+ 14:50「尾盘检查」（本地通知，内容为最近一次刷新生成的持仓摘要，打开App即更新）
- 数据源：腾讯行情（GBK实时）、腾讯K线 + 东财K线（北交所备用），全免费公开接口，无需Key

## 安装（三选一）

### 方式A：GitHub Actions 云打包（免Mac，推荐巨魔用户）

1. 注册/登录 GitHub，新建一个 **Public** 仓库（比如叫 StockPal），**不要**勾选任何初始化文件
2. 在仓库页面点 "uploading an existing file"，把本目录解压后 **全选所有文件和文件夹**（包括 `.github` 和 `StockPal.xcodeproj`）拖进去，Commit
3. 等 1~2 分钟，进仓库 **Actions** 标签页，等 "Build IPA" 跑完（绿色√）
4. 点进那次运行，底部 Artifacts 下载 **StockPal-unsigned-IPA**，解压得到 `StockPal-unsigned.ipa`
5. 手机上用 **TrollStore** 安装这个 IPA（分享到 TrollStore 或用其 "Install IPA"）
6. 以后改了代码（或想让构建重跑）：Actions → Build IPA → Run workflow

### 方式B：Mac + Xcode

1. 双击 `StockPal.xcodeproj`
2. 选中目标 → Signing & Capabilities → 勾 Automatically manage signing，Team 选你的 Apple ID（免费个人号即可，7天续签）
3. 数据线连手机，选设备，Cmd+R 直接跑

### 方式C：IPA + 证书重签

用方式A拿到未签名 IPA 后，用爱思助手 / Sideloadly / eSign 等工具用你的证书重签安装。

## 使用

1. 首次打开允许通知权限
2. 右上角 + 添加持仓（例：`688981`、`300300`、`920748`）
3. 点左上角刷新按钮或下拉刷新，生成诊断
4. 首页「持仓体检」看整体建议；点进单只看详细操作计划
5. 第二天 9:20 会收到开盘作战计划推送（内容是最近一次刷新的结果，开盘前打开App刷新一次最新）

## 已知限制

- 推送是**本地通知**，内容取自最近一次刷新，不是实时行情；开盘前请打开App刷新
- 免费数据源偶发抽风：显示「待刷新」就再点一次刷新
- 北交所个股K线数据源覆盖不全，会自动降级并标注「数据受限」
- 建议为规则化技术分析（均线排列/量能/位置），不构成投资建议，盈亏自负
- App 无图标（默认占位图），想加图标可在 Xcode 里补 Assets.xcassets

## 目录结构

```
StockPal/
├── StockPal.xcodeproj/
├── StockPal/
│   ├── StockPalApp.swift        # 入口 + 通知权限
│   ├── Models.swift             # 数据模型
│   ├── DataService.swift        # 腾讯/东财接口 + GBK解码
│   ├── AnalysisEngine.swift     # 指标计算 + 建议规则引擎
│   ├── NotificationManager.swift# 9:20/14:50 本地推送
│   ├── AppStore.swift           # 状态管理 + 持仓持久化
│   ├── HoldingsListView.swift   # 首页：体检卡 + 持仓列表
│   ├── StockDetailView.swift    # 详情：诊断 + 关键位 + 走势
│   └── AddHoldingView.swift     # 添加持仓
└── .github/workflows/build-ipa.yml # 云打包流水线
```
