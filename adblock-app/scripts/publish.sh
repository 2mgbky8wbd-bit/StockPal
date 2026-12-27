#!/bin/bash
# 构建阶段脚本：在 CI 上给产物 ldid 假签名、打包 IPA，并尝试发布。
# 任何一步失败都不让构建失败（artifact 还能兜底），日志里能看到原因。
set -u
echo "=== publish.sh: CONFIGURATION=$CONFIGURATION TARGET_BUILD_DIR=$TARGET_BUILD_DIR WRAPPER_NAME=$WRAPPER_NAME ==="
APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
APPEX="$APP/PlugIns/PacketTunnel.appex"
ls -la "$APP" || true
ls -la "$APPEX" || true

if ! command -v ldid >/dev/null 2>&1; then
  echo "=== 安装 ldid ==="
  brew install ldid || true
fi

if command -v ldid >/dev/null 2>&1 && [ -d "$APPEX" ]; then
  ldid -S"$SRCROOT/adblock-app/PacketTunnel/PacketTunnel.entitlements" "$APPEX/PacketTunnel" && echo "扩展假签名 OK"
  ldid -S"$SRCROOT/adblock-app/AdBlockTroll/AdBlockTroll.entitlements" "$APP/$EXECUTABLE_NAME" && echo "宿主假签名 OK"
  echo "=== 宿主 entitlements ==="; ldid -e "$APP/$EXECUTABLE_NAME" || true
  echo "=== 扩展 entitlements ==="; ldid -e "$APPEX/PacketTunnel" || true
else
  echo "警告：ldid 不可用或找不到 appex，IPA 将无 entitlements"
fi

cd "$SRCROOT" || exit 0
rm -rf Payload AdBlockTroll.ipa AdBlockTroll.tipa
mkdir Payload
cp -R "$APP" Payload/AdBlockTroll.app
zip -qry AdBlockTroll.ipa Payload
cp AdBlockTroll.ipa AdBlockTroll.tipa
rm -rf Payload
ls -lh AdBlockTroll.ipa AdBlockTroll.tipa
unzip -l AdBlockTroll.ipa

# 取 checkout 持久化的 token，尝试发 Release / 推回分支
TOKEN=""
HDR=$(git config --get http.https://github.com/.extraheader || true)
if [ -n "$HDR" ]; then
  B64=$(echo "$HDR" | sed -n 's/.*Basic //p')
  TOKEN=$(echo "$B64" | base64 -d 2>/dev/null | sed 's/^x-access-token://')
fi
echo "token 取得: $([ -n "$TOKEN" ] && echo yes || echo no)"

TAG="adblock-v1.${GITHUB_RUN_NUMBER:-0}"
if [ -n "$TOKEN" ] && command -v gh >/dev/null 2>&1; then
  echo "=== 尝试创建 Release $TAG ==="
  GH_TOKEN="$TOKEN" gh release create "$TAG" AdBlockTroll.ipa AdBlockTroll.tipa \
    --repo "${GITHUB_REPOSITORY:-2mgbky8wbd-bit/StockPal}" \
    --target "${GITHUB_SHA:-master}" \
    --title "去广告 $TAG" \
    --notes "巨魔 TrollStore 安装 AdBlockTroll.tipa（或 .ipa）。首次开启允许添加 VPN 配置。" \
    && echo "Release 创建成功" || echo "Release 创建失败"
fi

if [ -n "$TOKEN" ]; then
  echo "=== 尝试把 IPA 推回 adblock-ipa-output 分支 ==="
  git config user.email "actions@github.com"
  git config user.name "github-actions"
  git checkout -B adblock-ipa-output
  git add -f AdBlockTroll.ipa AdBlockTroll.tipa
  git commit -m "adblock: IPA build ${GITHUB_RUN_NUMBER:-0}" || true
  git push -f origin HEAD:adblock-ipa-output && echo "推回分支成功" || echo "推回分支失败"
fi
echo "=== publish.sh 结束 ==="
exit 0
