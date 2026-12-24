# 项目职责审计

## Clavis Shell

窗口、工作区、输出及窗口图标由 `Services/HyprlandService.qml` 通过 `Quickshell.Hyprland` 提供。

`core/src/` 和 `core/plugin/` 提供：

- `Clavis.Weather` / `Clavis.WeatherMap`：Open-Meteo、地图凭据和 RainViewer metadata；地图渲染与网络瓦片缓存由 MapLibre Native Qt 负责；
- `Clavis.Cava`：PipeWire 实时采集、RMS/Peak、频谱和 libcava；
- `Clavis.Lyrics`：异步 Local/LRCLIB/NetEase provider、缓存、LRC 和 seek 映射；
- `Clavis.Media`、`Clavis.Keyboard`、`Clavis.I18n`、`Clavis.Runtime`。

`M3Shapes` 由系统包提供（Arch：`qt6-m3shapes-git`），是外部 QML 运行时依赖。

## key-cli

key-cli 负责 Shell 生命周期、IPC、录屏、录音、剪贴板、键盘状态、诊断与其他桌面命令。
Clavis 直接读取用户名和主机名。电池状态继续使用 `Quickshell.Services.UPower`。

`keytop` 已停止维护，其 TUI 不再是产品入口。

## 明确删除

Clavis 不再包含旧 C++ CLI、系统监测 plugin、录屏/录音 backend、天气 CLI bridge、
投屏 cast、应用内版本/安装/回滚管理，也不创建额外的源码运行模式编排脚本。
