#!/bin/bash
# 在仅配对了一台测试 Mac 的 iPhone 模拟器上验收。旧版点「连接」会误删本地配对。
set -euo pipefail
id="${1:?需要已启动的测试模拟器 UDID}"
app=com.sorasukiawa.VoxPalm.Mobile
data="$(xcrun simctl get_app_container "$id" "$app" data)"
records="$data/Library/Application Support/phone-devices.json"
peer="$(jq -er 'select(.devices | length == 1) | .devices[0] | select(.state == "paired") | .id' "$records")"

tap() {
  axe tap --udid "$id" --label "$1" --wait-timeout 8
}

tap '连接'
tap '连接管理，Mac 1'
tap '发送连接测试'
tap '断开连接'
for attempt in {1..20}; do
  screen="$(axe describe-ui --udid "$id" --minimal-keys)"
  if jq -e 'any(.. | objects; .AXLabel == "连接" and .enabled == true)' <<< "$screen" >/dev/null; then break; fi
  sleep 0.25
done
jq -e 'any(.. | objects; .AXLabel == "连接" and .enabled == true)' <<< "$screen" >/dev/null
xcrun simctl terminate "$id" "$app"
xcrun simctl launch "$id" "$app"
jq -e --arg peer "$peer" '.devices | length == 1 and .[0].id == $peer and .[0].state == "paired"' "$records" >/dev/null
echo '连接、发送测试、断开和重开后，原配对保留。请在测试 Mac 核对计数增加一次。'
