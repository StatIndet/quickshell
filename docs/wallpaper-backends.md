# Hyprland 壁纸后端

桌面壁纸可使用 Quickshell 或 awww。工作区视差跟随当前屏幕的普通工作区，
特殊工作区单独处理。此分支停用 Overview 背景和浮窗位移，保留历史设置数据。
多屏壁纸使用 `monitorWallpapers` 和 `monitorWallpaperFillModes`。

`clavis-wallpaper` 的 PanelWindow 不随桌面后端销毁。切到 awww 时，Clavis
先等待所有输出的 `awww img` 成功，再隐藏 Quickshell 桌面内容；切回时先
恢复已加载的 Quickshell 静态壁纸，再停止 `clavis-desktop`。隐藏期间不会
运行 DMS shader 转场。

## awww namespace

Clavis 只拥有 `clavis-desktop`：

```text
awww-daemon --layer background --namespace clavis-desktop --no-cache
awww query -n clavis-desktop
awww img -n clavis-desktop -o <output> ...
awww clear -n clavis-desktop -o <output> ...
awww kill -n clavis-desktop
```

所有命令都以参数数组执行。Clavis 不使用默认 namespace，不调用
`killall`，也不会停止其他 awww 实例。

awww 的 FPS 和过渡步长保存于 `wallpaper.awww`。持续时间、缓动模式和
贝塞尔曲线读取 `wallpaper.transition`。
