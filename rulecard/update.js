// 策略哨兵 RuleCard · 在线热更新文件
// App 启动 3s 后 / 每 30 分钟 / 点「检查更新」时加载本文件并执行。
// 写新指令：直接写 JS（全局可访问 watch、saveWatch、render、judge、showToast 等）；并更新 version。
window.RC_UPDATE = {
  version: '2026-12-17.1',
  note: '热更新通道已启用'
};
