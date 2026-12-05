# 首页截图

README 首页用的界面截图，深浅色各一张，README 里用 `<picture>` 跟着 GitHub 的深浅色切换。

Mac 截图都是 App 的 `--render-live` 在屏幕外的真窗口里截的（不抢前台）。设置 `VOXPALM_CONFIG` 指向独立测试配置以启用演示内容；预览只在内存里改状态，不保存配置、不启用控制设备或预热麦克风：

```bash
VOXPALM_CONFIG=/tmp/voxpalm-shots/config.json build/VoxPalm.app/Contents/MacOS/VoxPalm --render-live /tmp/voxpalm-shots
```

| 文件 | 取自 | 处理 |
|---|---|---|
| `settings-keys-*.png` | `live-settings-keys-*.png` | 缩到 1440 像素宽 |
| `settings-voice-*.png` | `live-settings-voice-*.png` | 缩到 1440 像素宽 |
| `panel-*.png` | `live-panel-*.png` | 原样 |

`mobile-remote-offline.png` 和 `mobile-remote.png` 是 iPhone 17e 模拟器的未连接和已连接首页。用临时配对和测试接收端在两种状态下竖屏截图，保持语音空闲。已连接截图使用通用设备名 Mac 1，并开启测试手机的触控板与麦克风权限。点左上角铅笔按钮再截取 `mobile-remote-edit.png`。点顶部的设备胶囊截取原地展开的一行设备列表 `mobile-remote-devices.png`。四图均缩至 640 像素宽。

`mobile-settings.png` 和 `mobile-settings-device.png` 为手机设置页和当前设备的详情页，以模拟器的临时配对回环截取，在详情页点「测试连接」后截取收到回执的状态。`mobile-trackpad-settings.png` 为同一模拟器的「设置 → 触控板」，三张图均缩至 640 像素宽。

缩图可以用 `sips --resampleWidth 1440 <原图> --out <新图>`。界面大改后重新截一遍，文件名不变，几种语言的 README 都不用改。截图只用不带厂商品牌的设备（比如系统媒体键），免得让人误以为某款设备已经支持。
