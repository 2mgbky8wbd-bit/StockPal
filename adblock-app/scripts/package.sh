#!/bin/bash
# 给未签名构建产物用 ldid 假签名（写入 entitlements），打包成巨魔可装的 .ipa/.tipa
set -euo pipefail

APP=$(find build/Build/Products -maxdepth 2 -name "AdBlockTroll.app" -type d | head -1)
if [ -z "$APP" ]; then
  echo "找不到 AdBlockTroll.app，构建产物如下："
  find build -maxdepth 4 | head -50
  exit 1
fi
echo "App: $APP"

APPEX="$APP/PlugIns/PacketTunnel.appex"
if [ ! -d "$APPEX" ]; then
  echo "找不到 PacketTunnel.appex"
  find "$APP" -maxdepth 3
  exit 1
fi

# 先签扩展，再签宿主
ldid -SPacketTunnel/PacketTunnel.entitlements "$APPEX/PacketTunnel"
ldid -SAdBlockTroll/AdBlockTroll.entitlements "$APP/AdBlockTroll"
chmod +x "$APP/AdBlockTroll" "$APPEX/PacketTunnel"

echo "=== 宿主 entitlements ==="
ldid -e "$APP/AdBlockTroll" || true
echo "=== 扩展 entitlements ==="
ldid -e "$APPEX/PacketTunnel" || true
echo "=== 宿主 Info.plist ==="
plutil -p "$APP/Info.plist"
echo "=== 扩展 Info.plist ==="
plutil -p "$APPEX/Info.plist"

rm -rf Payload AdBlockTroll.ipa AdBlockTroll.tipa
mkdir Payload
cp -R "$APP" Payload/
zip -qry AdBlockTroll.ipa Payload
cp AdBlockTroll.ipa AdBlockTroll.tipa
rm -rf Payload

echo "=== IPA 内容 ==="
unzip -l AdBlockTroll.ipa
ls -lh AdBlockTroll.ipa AdBlockTroll.tipa
