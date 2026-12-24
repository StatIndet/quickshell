# 运行时边界

Shell 的原生 module 与 QML 源码由同一次 CMake 构建产生，所有自制 QML import 使用
无版本 URI。产品版本和 JSON `schemaVersion` 独立于 QML import 版本。

录屏、录音和剪贴板协议由 `key-cli` 提供，Shell 只消费参数数组和机器 JSON。

天气、Cava、歌词和 Hyprland 状态在 Shell 进程内提供响应式模型，避免高频数据经过 CLI
或 Python 中转。
