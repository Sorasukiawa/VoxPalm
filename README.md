<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/wordmark/VoxPalm-lockup-dark.png">
  <img src="brand/wordmark/VoxPalm-lockup-light.png" alt="掌声 VoxPalm" width="400">
</picture>

### 按住说话，松手出字

把遥控器和无线麦，变成 Mac 的语音按钮

[![许可 GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-D85A30)](LICENSE)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-2B2840?logo=apple&logoColor=white)](#从源码编译)
[![Swift 6](https://img.shields.io/badge/Swift-6-FF7A4D?logo=swift&logoColor=white)](Packages/VoxPalmCore)
![状态：开发中](https://img.shields.io/badge/%E7%8A%B6%E6%80%81-%E5%BC%80%E5%8F%91%E4%B8%AD-5E5A6E)

**简体中文** · [繁體中文](README.zh-TW.md) · [English](README.en.md) · [日本語](README.ja.md)

</div>

> [!NOTE]
> 开发中。可以下载[公开测试版](https://github.com/Sorasukiawa/VoxPalm/releases)先试用：还没有经过苹果公证，第一次打开要在「系统设置 › 隐私与安全性」里点「仍要打开」，步骤见发布说明。也可以[从源码编译](#从源码编译)。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-keys-dark.png">
    <img src="docs/screenshots/settings-keys-light.png" alt="设置 › 按键：点设备示意图上的键，设它的单击、双击、长按" width="760">
  </picture>
</p>

## 它做什么

手里拿着遥控器，或者衣服上别着无线麦，按住键说话，松手文字就出现在光标所在的地方。每个键还能设单击、双击、长按，用来切对话、按快捷键、控制录音和剪辑软件。

- **语音编程**：靠在椅子上按住说话，给 Claude Code、Codex 这类 AI 编程工具下指令；遥控器上下键切对话，确认键长按说话、单击发送。
- **办公输入**：接豆包、微信、Typeless、Handy 等输入工具，也可以用内置的本地转写。
- **录音剪辑**：在录音和剪辑软件里开始、停止录音，播放，打标记。

## 特点

- **控制和收音分开选**：比如用遥控器操作，用专业麦克风收音。
- **两种出字方式**：内置转写在这台 Mac 上把话转成字，声音不上传（macOS 26 以上用系统转写，更老的系统用 whisper.cpp）；也可以交给你常用的输入法，掌声替你按住它的语音键。
- **不吞第一个字**：按下键的那一刻就开始录，长按成立才算数，短按自动丢掉。
- **只贴进对的地方**：只贴进按键时光标所在的那个输入框，密码框不贴；复制成功时浮窗提示按 ⌘V。如果剪贴板写入失败或在贴字前被其他程序改动，可从 Mac 面板的「最近出字」拷贝。面板只保留本次运行的最近三条。
- **一个键多种用法**：每个键的单击、双击、长按，可以设成按住说话、快捷键、一段文字、媒体键、打开 App。
- **照着示意图设键**：设置里画着设备的示意图，按一下实物上的键，图上对应的键会亮。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/panel-dark.png">
    <img src="docs/screenshots/panel-light.png" alt="菜单栏面板：说话键、控制和收音设备、最近出字" width="293">
  </picture>
  &nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/settings-voice-dark.png">
    <img src="docs/screenshots/settings-voice-light.png" alt="设置 › 语音：内置转写或外部输入法，防吞字" width="467">
  </picture>
</p>
<p align="center"><sub>左：点菜单栏图标弹出的面板　　右：设置 › 语音</sub></p>

## 设备

每款设备的按键能不能被 Mac 读到，都要逐台实测，不默认所有按键都能用。

| 设备 | 状态 | 代码 |
|---|---|---|
| DJI Mic 2 | 已实测（发射器蓝牙直连 Mac，固件 04.02.01.13）：录制键、连接键、电源键单击，按键和收音可以同时用；做不了双击，它的麦没声音时录音自动改用 Mac 麦克风 | 闭源模块，免费版可用 |
| DJI Mic Mini | 待实测 | 闭源模块，免费版可用 |
| 小米蓝牙遥控器 2 / 2 Pro | 计划中 | 开源 |
| Apple Siri Remote | 已加入型号识别、对应外形和按键学习，真机待验证；滑动触摸、内置麦克风未接入 | 开源 |
| DualSense（DS5） | 已加入 USB/蓝牙按键适配；真机待验证 | 开源 |
| DualSense Edge（DSE） | USB/蓝牙 23 键、八方向及回中已实测，默认档背键可独立读取；USB 内置麦克风配合 R1，中文转写、聊天框贴字、说话中拔线取消及同接口重连恢复已实测；蓝牙可配合 Mac 麦克风，手柄蓝牙收音仍在实验；蓝牙断线取消及长时稳定性待验收 | 开源 |
| 翻页笔、脚踏板等通用按键设备 | 计划中 | 开源 |
| iPhone / iPad | 源码支持扫码或长码配对。iPhone 15 Pro Max 已实测扫码重连、按住说话后在 Mac 的 TextEdit 出字、录音中锁屏取消。打开 App 即进入[遥控器首页](docs/手机配对界面.md#遥控器首页)，顶部可展开设备列表，触控板保留淡点阵，手指落下时局部微亮，左上角可打开撤销、复制和粘贴。设置里可以分别调整指针和滚动速度、反转滚动方向。在设备详情点「测试连接」，新版 Mac 收到后会在手机上确认。新布局、手势与编辑键待真机验证，iPad 待实测。手机版尚未发布，Apple Watch 仍在规划中 | 开源 |

公开测试版 4（`v0.1.0-beta.4`）包含上述按键适配和手柄 USB 收音入口；USB 手柄麦在「收音设备」中单独选择，断开后不会自动改用 Mac 麦。手柄自身蓝牙收音不包含在下载包中；DS5 和 Siri Remote 仍待真机验证。范围、使用方法和验收清单见[遥控器与手柄](docs/设备兼容/遥控器与手柄.md)。

当前源码新增「设备状态」：显示实际电量、充电状态、蓝牙信号和固件信息，缺失字段明确标记。USB DS5／DSE 状态和 DSE 蓝牙电量已实测；本机没有取得可信的蓝牙信号值，显示「未提供」。其他设备仍待验证。官方构建可在 App 内检查 USB 手柄的官方版本并下载校验已核对的固件包；直接写入仅在受限的本机实验构建中开放，已完成一只 USB DS5 的升级与重新连接后的版本核对，其他硬件组合仍待验证。此功能不在上面的 beta.4 下载包中。

手上的设备不在表里？可以用[设备探针](tools/probe/README.md)测一下它的按键和收音，把报告发到 issue，见[参与贡献](#参与贡献)。

## 从源码编译

需要 macOS 14 以上和完整的 Xcode（目前用 Xcode 27 验证过）。在仓库根目录运行：

```bash
git clone https://github.com/Sorasukiawa/VoxPalm.git
cd VoxPalm
env -u VOXPALM_PRIVATE_DIR bash scripts/build-app.sh
open build/VoxPalm.app
```

第一次打开会有引导：打开「输入监控」「辅助功能」「麦克风」三个权限 → 选控制设备和收音设备 → 按一下设备上的键设成说话键，当场试一句。

在仓库根目录运行完整检查，覆盖通信、核心库、探针、Mac App 测试和 iOS 模拟器编译：

```bash
bash scripts/check.sh
```

测试通过只覆盖代码里的用例；设备兼容性以上面表里逐台实测的记录为准。更多说明和代码结构见 [App/README.md](App/README.md)。

## 路线图

| 版本 | 内容 |
|---|---|
| 0.1 内测 | Mac 端核心：按键 → 动作、按住说话、切麦和预录、外部输入法桥接、内置转写；DJI Mic 2 / Mini、通用按键设备；提前加入 Siri Remote 按键和 DualSense / Edge 适配 |
| 0.2 内测 | 手机版：iPhone / iPad 触控板 + 按住说话，Apple Watch 说话键 |
| 0.3 内测 | 小米蓝牙遥控器 2、Siri Remote 触摸面；Pro 功能：多套键位、按 App 切换、录音剪辑动作包、转写增强 |
| 1.0 正式版 | iOS 上架、Pro 开卖、官网 |

## 免费版和 Pro

免费版不限时间、不限次数，一套设备就能完整用上「按键 → 说话 → 出字」，支持的设备也不分版本。Pro 是一次买断，主要给多设备、多场景和录音剪辑工作流。详见 [docs/免费版与Pro.md](docs/免费版与Pro.md)。

## 参与贡献

现在最需要的是设备实测：用[设备探针](tools/probe/README.md)跑一遍 `voxpalm-probe wizard`，把生成的报告附在 issue 里。被采纳的实测报告会送 Pro 授权。

提交代码前需要签贡献者授权协议（CLA），流程就位前暂不合并外部代码。详见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 开源与许可

- 本仓库提供 macOS 主程序、按键与语音引擎、设备适配框架和设备探针的源码，按 [GPL-3.0-only](LICENSE) 开源，不带私有模块也能构建。
- DJI 等新设备的适配模块、Pro 功能单独维护，是闭源的，不在本仓库。
- 名字、Logo、图标和宣传素材是专有品牌素材，见 [BRAND-LICENSE.md](BRAND-LICENSE.md)。

完整的划分见 [docs/开源范围与许可.md](docs/开源范围与许可.md)。
