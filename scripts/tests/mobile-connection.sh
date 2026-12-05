#!/bin/bash
# 在仅配对了一台支持回执的测试 Mac 的 iPhone 模拟器上验收。旧版点「连接」会误删本地配对。
set -euo pipefail
id="${1:?需要已启动的测试模拟器 UDID}"
app=com.sorasukiawa.VoxPalm.Mobile
data="$(xcrun simctl get_app_container "$id" "$app" data)"
records="$data/Library/Application Support/phone-devices.json"
peer="$(jq -er 'select(.devices | length == 1) | .devices[0] | select(.state == "paired") | .id' "$records")"

tap() {
  axe tap --udid "$id" --label "$1" --wait-timeout 8
}

wait_label() {
  local label="$1" screen
  for attempt in {1..30}; do
    screen="$(axe describe-ui --udid "$id" --minimal-keys)"
    if jq -e --arg label "$label" 'any(.. | objects; .AXLabel == $label and .enabled != false)' <<< "$screen" >/dev/null; then return 0; fi
    sleep 0.25
  done
  return 1
}

xcrun simctl terminate "$id" "$app"
xcrun simctl launch "$id" "$app"
tap '连接 Mac'
tap '扫码配对新 Mac'
tap '取消'
wait_label 'Mac 1，连接'
tap 'Mac 1，连接'
wait_label 'Mac 1'
tap '设置'
tap '扫码配对新 Mac'
tap '取消'
wait_label 'Mac 1，已连接'
tap 'Mac 1，已连接'
tap '测试连接'
wait_label 'Mac 已确认收到测试。'
tap '断开连接'
tap '完成'
wait_label '重新连接'
tap '重新连接'
wait_label 'Mac 1'
tap '设置'
tap 'Mac 1，已连接'
tap '断开连接'
tap '完成'
wait_label '重新连接'
xcrun simctl terminate "$id" "$app"
xcrun simctl launch "$id" "$app"
wait_label '连接 Mac'
jq -e --arg peer "$peer" '.devices | length == 1 and .[0].id == $peer and .[0].state == "paired"' "$records" >/dev/null
echo '首页连接、发送测试、断开重连和重开后，原配对保留。请在测试 Mac 核对计数增加一次。'
