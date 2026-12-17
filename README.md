<img src="assets/AppIcon.svg" alt="Easy Tracker" width="96" height="96">

# Easy Tracker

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

四指轻点会在当前应用按下回车，可能直接发送消息或确认对话框。可在总览中取消该绑定。全选、复制、粘贴会短暂显示快捷键提示，可在菜单栏关闭。

## 从源码运行

需要 Apple 芯片、macOS 15 或更高版本以及 Xcode 命令行工具。已在 macOS 26 上使用 macOS 26 SDK 验证构建。首次安装命令行工具可运行 `xcode-select --install`。

```bash
git clone https://github.com/vkuajing/EasyTracker.git
cd EasyTracker
bash verify.sh
bash build.sh
```

1. 将 `build/Easy Tracker.app` 拖到「应用程序」后打开。请先退出其他使用相同手势的工具。
2. 在「系统设置 → 隐私与安全性 → 辅助功能」允许 Easy Tracker 发送快捷键。构建使用本机临时签名，重新编译后可能需要重新授权。
3. 查看总览中的系统锁定项。如果三指上滑已经用于调度中心，可在「系统设置 → 触控板 → 更多手势」将调度中心改为四指。桌面切换也建议使用四指。
4. 首次启动会尝试注册登录启动项，可在菜单栏关闭。退出应用会停止手势服务。

## 使用边界

- 支持自定义三至五指轻点、长按和方向滑动。系统手势根据本机偏好推断，手动锁定仅在应用内有效。双指和双击格子仅供查看或标注。
- 触点在本机处理，应用不读取剪贴板内容，不保存截图。滚动过滤用于减少三指横滑和系统翻页冲突，部分应用仍可能有不同表现。
- 使用 macOS 非公开的 MultitouchSupport 框架。系统升级后，手势识别和系统设置检测可能发生变化。
- 当前发布源码。测试使用独立偏好设置和模拟按键，不发送真实快捷键。

## 致谢与许可

手势识别、数据模型与触控板读取代码改编自 Rami Alhamad 的 [Tapestry v0.3.0](https://github.com/HMDRAMS-DEV/tapestry/tree/v0.3.0)。保留上游版权声明，按 [MIT 许可证](LICENSE) 分发。
