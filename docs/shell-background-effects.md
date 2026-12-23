# Shell 背景透明与模糊

控制中心的“通用 → 透明与模糊”调整 Clavis 表面背景。文字和图标保持原有透明度。

首次点击“设置”会接入 [Clavis 托管配置](architecture/config-isolation.md)。
`clavis/effects.lua` 为 `clavis-shell-` 命名空间生成模糊和 X-Ray 规则，
并设置控制中心及文件选择窗口的模糊限制。全局模糊仍由用户的 Hyprland 配置管理。
若全局禁用模糊，单独允许某个表面模糊不会强制开启全局效果。

可以通过 `hyprctl layers` 核对命名空间，通过 `hyprctl configerrors` 查询加载错误。
