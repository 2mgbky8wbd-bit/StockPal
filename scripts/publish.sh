#!/bin/bash
# 构建阶段脚本：ldid 假签名、打包 IPA、发布 Release 并推回输出分支。失败不让构建失败。
set -u
echo "=== publish.sh: CONFIGURATION=$CONFIGURATION TARGET_BUILD_DIR=$TARGET_BUILD_DIR WRAPPER_NAME=$WRAPPER_NAME ==="
APP="$TARGET_BUILD_DIR/$WRAPPER_NAME"
APPEX="$APP/PlugIns/ShiftWidget.appex"
ls -la "$APP" || true
ls -la "$APPEX" || true

if ! command -v ldid >/dev/null 2>&1; then
  brew install ldid || true
fi

if command -v ldid >/dev/null 2>&1 && [ -d "$APPEX" ]; then
  ldid -S"$SRCROOT/shift-reminder-ios/ShiftWidget/ShiftWidget.entitlements" "$APPEX/ShiftWidget" && echo "小组件假签名 OK"
  ldid -S"$SRCROOT/shift-reminder-ios/ShiftReminder/ShiftReminder.entitlements" "$APP/$EXECUTABLE_NAME" && echo "宿主假签名 OK"
  echo "=== 宿主 entitlements ==="; ldid -e "$APP/$EXECUTABLE_NAME" || true
  echo "=== 小组件 entitlements ==="; ldid -e "$APPEX/ShiftWidget" || true
else
  echo "警告：ldid 不可用或找不到 appex"
fi

cd "$SRCROOT" || exit 0
rm -rf Payload ShiftReminder.ipa ShiftReminder.tipa
mkdir Payload
cp -R "$APP" Payload/ShiftReminder.app
zip -qry ShiftReminder.ipa Payload
cp ShiftReminder.ipa ShiftReminder.tipa
rm -rf Payload
ls -lh ShiftReminder.ipa ShiftReminder.tipa
unzip -l ShiftReminder.ipa

TOKEN=""
HDR=$(git config --get http.https://github.com/.extraheader || true)
if [ -n "$HDR" ]; then
  B64=$(echo "$HDR" | sed -n 's/.*Basic //p')
  if [ -n "$B64" ]; then
    TOKEN=$(echo "$B64" | base64 -d 2>/dev/null | cut -d: -f2-)
  fi
fi
echo "token 取得: $([ -n "$TOKEN" ] && echo yes || echo no)"

TAG="shift-v1.${GITHUB_RUN_NUMBER:-0}"
if [ -n "$TOKEN" ] && command -v gh >/dev/null 2>&1; then
  GH_TOKEN="$TOKEN" gh release create "$TAG" ShiftReminder.ipa ShiftReminder.tipa \
    --repo "${GITHUB_REPOSITORY:-2mgbky8wbd-bit/StockPal}" \
    --target "${GITHUB_SHA:-master}" \
    --title "倒班提醒 $TAG" \
    --notes "巨魔 TrollStore 安装 ShiftReminder.tipa。排班模板、月历改班、上班提醒、月统计、自定义颜色小组件（设置里选主题色/背景色）。数据只存本机。" \
    && echo "Release 创建成功" || echo "Release 创建失败"
fi

if [ -n "$TOKEN" ]; then
  git config user.email "actions@github.com"
  git config user.name "github-actions"
  git checkout -B shift-ipa-output
  git add -f ShiftReminder.ipa ShiftReminder.tipa
  git commit -m "shift: IPA build ${GITHUB_RUN_NUMBER:-0}" || true
  git push -f origin HEAD:shift-ipa-output && echo "推回分支成功" || echo "推回分支失败"
fi
echo "=== publish.sh 结束 ==="
exit 0
