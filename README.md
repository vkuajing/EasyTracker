> **已归档（只读）**：Easy Tracker 已并入统一外设管理客户端 **KeyDeck**（作为独立无头 Magic Trackpad 模块继续维护）。本仓库已归档为只读，以保留 MIT 历史记录。
>
> **Archived (read-only)**: Easy Tracker has been merged into **KeyDeck** (maintained as a standalone headless Magic Trackpad module). This repository is archived read-only to preserve its MIT history.

<img src="assets/AppIcon.svg" alt="Easy Tracker" width="96" height="96">

# Easy Tracker 2.1.0 (7)

**Mac 触控板手势管理工具 · A trackpad gesture manager for macOS**

用三指轻点框选截图，选好区域后直接粘贴。Easy Tracker 在一个中文窗口里展示系统手势和自定义快捷键。点格子就能更改动作，关闭窗口后仍可从菜单栏暂停或恢复。

Easy Tracker maps trackpad gestures to keyboard shortcuts on Apple silicon Macs. It runs locally, with a Chinese interface. No separate gesture utility is required.

## 默认手势

| 手势 | 动作 | 快捷键 |
| --- | --- | --- |
| 三指轻点 | 框选截图并复制到剪贴板 | ⌃⇧⌘4 |
| 三指上滑 | 全选 | ⌘A |
| 三指左滑 | 复制 | ⌘C |
| 三指右滑 | 粘贴 | ⌘V |
| 四指轻点 | 回车 | Return |
| 五指轻点 | 剪切 | ⌘X |

五指轻点可能剪切选中内容。四指轻点会在当前应用按下回车，可能直接发送消息或确认对话框。可在总览中取消该绑定。全选、复制、粘贴会短暂显示快捷键提示，可在菜单栏关闭。

## 辅助功能授权

在总览或菜单栏点「允许辅助功能」，系统设置和引导浮窗会一起打开。打开 Easy Tracker 的开关。如果列表中没有它，可把浮窗中的应用图标拖到列表，或点「在访达中显示」找到文件。也可以点「+」，按 ⇧⌘G，输入 `~/Applications/Easy Tracker.app`。若安装在别处，请使用浮窗显示的实际路径。

授权后浮窗会显示完成状态。聚焦浮窗时按 Esc，或点浮窗空白处即可关闭。等待授权、暂停和设备服务故障会分别提示。

## 隔离构建

使用 Apple 芯片、macOS 15 及以上及命令行工具。运行 bash verify.sh 做无界面模拟测试，bash build.sh 输出到独立 build/isolated.* 目录并严格验签。SIGN_IDENTITY 可指定已有签名身份，缺省临时签名。构建不会安装应用。不要与在用版本同时启动。默认隔离包使用 local.lester.EasyTracker.isolated，不注册登录项，不自动发起授权提示。

本机正式候选包需使用 build.sh 指定的固定签名身份，设置 SIGN_IDENTITY 后运行 `bash build.sh release-candidate`。生成的包使用 local.lester.EasyTracker，位于 `build/release-candidate/`。脚本不会覆盖已有候选目录或安装应用。

## 使用边界

- 支持自定义三至五指轻点、长按和方向滑动。系统手势根据本机偏好推断，手动锁定仅在应用内有效。双指和双击格子仅供查看或标注。
- 触点在本机处理，应用不读取剪贴板内容，不保存截图。滚动过滤用于减少三指横滑和系统翻页冲突，部分应用仍可能有不同表现。
- 使用 macOS 非公开的 MultitouchSupport 框架。系统升级后，手势识别和系统设置检测可能发生变化。
- 当前发布源码。测试使用内存中的测试配置和模拟按键，不发送真实快捷键。

## 致谢与许可

手势识别、数据模型与触控板读取代码改编自 Rami Alhamad 的 [Tapestry v0.3.0](https://github.com/HMDRAMS-DEV/tapestry/tree/v0.3.0)。保留上游版权声明，按 [MIT 许可证](LICENSE) 分发。
