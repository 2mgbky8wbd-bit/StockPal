#!/bin/bash
# ldid 假签名（写入 entitlements），打包成巨魔可装的 .ipa/.tipa
set -euo pipefail

APP=$(find build/Build/Products -maxdepth 2 -name "ShiftReminder.app" -type d | head -1)
if [ -z "$APP" ]; then
  echo "找不到 ShiftReminder.app"
  find build -maxdepth 4 | head -50
  exit 1
fi
echo "App: $APP"

APPEX="$APP/PlugIns/ShiftWidget.appex"
if [ ! -d "$APPEX" ]; then
  echo "找不到 ShiftWidget.appex"
  find "$APP" -maxdepth 3
  exit 1
fi

ldid -SShiftWidget/ShiftWidget.entitlements "$APPEX/ShiftWidget"
ldid -SShiftReminder/ShiftReminder.entitlements "$APP/ShiftReminder"
chmod +x "$APP/ShiftReminder" "$APPEX/ShiftWidget"

echo "=== 宿主 entitlements ==="
ldid -e "$APP/ShiftReminder" || true
echo "=== 小组件 entitlements ==="
ldid -e "$APPEX/ShiftWidget" || true
echo "=== 宿主 Info.plist ==="
plutil -p "$APP/Info.plist"

rm -rf Payload ShiftReminder.ipa ShiftReminder.tipa
mkdir Payload
cp -R "$APP" Payload/
zip -qry ShiftReminder.ipa Payload
cp ShiftReminder.ipa ShiftReminder.tipa
rm -rf Payload

echo "=== IPA 内容 ==="
unzip -l ShiftReminder.ipa
ls -lh ShiftReminder.ipa ShiftReminder.tipa
