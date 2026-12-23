# 配置与启动所有权

Clavis 的设置保存在 `$XDG_CONFIG_HOME/clavis/config.json`。这个分支面向普通 Hyprland Lua 会话。
旧 Niri 用户配置保留在原处，用户自己的快捷键与规则由用户迁移。

## 控制中心

启动、安装和读取状态都不会创建配置。首次在对应页面点击“设置”时，Clavis 创建缺失的片段，
备份主配置，并在其末尾添加显式的 `dofile`。默认主配置为 `~/.config/hypr/hyprland.lua`。
运行中的实例使用绝对 `--config` 路径时优先采用该路径。相对路径、符号链接、特殊文件、
硬链接和未识别的片段拒绝写入。自定义加载逻辑需要用户自行核对加载顺序。

| 文件 | 管理范围 |
| --- | --- |
| `clavis/effects.lua` | Clavis 图层与设置窗口的模糊规则和 X-Ray |
| `clavis/cursor.lua` | 光标主题、尺寸、打字隐藏与空闲超时 |
| `clavis/binds.lua` | [默认快捷键](../ipc.md)、用户添加的动作与覆盖项 |
| `clavis/outputs.lua` | 确认过的显示器配置 |

`scripts/system/hypr_config.py` 只读取托管数据，校验数据与生成的 Lua 一致。
读取状态时不会执行用户 Lua。共享锁、版本检查和同目录原子替换用于避免覆盖并发编辑。
多文件写入存在短暂窗口，外部编辑器无需遵守锁。生成内容由 Hyprland 自身校验，
发布后通过当前实例重载并检查配置错误。若加载失败，只撤回仍与本次写入相同的内容。
用户自己的 Lua 可能有任意副作用，重载也会重新执行这些代码。

快捷键页通过运行时绑定检测冲突。用户配置中的 Lua 回调可能只暴露内部编号，
无法还原命令时需要显式填写替代动作。支持的外部按键可在托管片段内同键覆盖。
删除覆盖后重新加载原绑定。已有片段不会自动补回已删除的默认键。
按键录制仅在获准 ShortcutInhibitor 后生效。

## 显示器

独立的预览进程先核对连接身份、模式、逻辑坐标和可用输出。先启用替代屏幕，
核实成功再关闭旧屏。实际布局生效后开始 10 秒确认，确认前不改磁盘布局。
确认后重载并回读实际状态。取消、超时、Shell 退出或拔屏会触发恢复。
预览期间外部配置改变时重新加载现有配置，避免旧快照覆盖新选择。
相同身份的屏幕按接口区分。保留断开屏幕的已保存设置，允许显式删除。

## 会话

[登录钩子](../installation.md) 负责同步实例环境并启停 `clavis-hyprland.target`。
剪贴板采集、录屏、录音和系统指标仍由 key-cli 负责。Shell 不修改外部服务的 unit。

## Matugen 模板注册与启用状态

`<shell root>/matugen/config.toml` 和 `templates/` 是只读的内置资源，由包管理器
安装；`$CLAVIS_CONFIG_HOME/matugen/config.toml`（默认
`$XDG_CONFIG_HOME/clavis/matugen/config.toml`）只注册用户模板。不会在首次启动时复制
内置资源，用户目录可以不存在。模板目录里的孤立文件不构成注册。

`scripts/lib/matugen-registry.sh` 与 `scripts/theme/matugen_registry.jq` 共同读取两层
registry，解析结果供 `manage_matugen_templates.sh list` 和生成脚本共享。
`MatugenTemplateService` 提供动态模型、来源、解析后的绝对输入/输出路径、hook 和错误。
用户 ID 不得覆盖内置 ID，同层重复 ID 无效；`quickshell` 为隐藏、必需的内部模板。

支持明确的 canonical TOML 子集：

```toml
[templates.ghostty]
input_path = "templates/ghostty.conf"
output_path = "~/.config/ghostty/themes/Matugen"
post_hook = "optional command"
```

字段使用单行双引号字符串，支持 `\"`、`\\`、`\b`、`\f`、`\n`、`\r`、`\t` 和
`\uXXXX` 转义，以及空行和 `#` 注释。`post_hook` 可省略。不支持 inline table、
多行/单引号字符串、其他字段或完整 TOML 等价写法；不支持的内容会报告错误。
ID 区分大小写，由字母、数字、下划线、连字符组成，可用单个点连接这些片段。
含点 ID 必须写为 `[templates."editor.custom"]`，避免被 TOML 当作嵌套 table；管理器
统一输出带引号的 ID，不擅自改名。

输入相对路径以所属 registry 目录为基准；输出必须是绝对文件路径、`~/...` 或
`$HOME/...`。路径不执行变量/命令替换，不使用 `eval`，剩余 `$`、反引号和控制字符
会被拒绝。内置输出支持 `@CLAVIS_GENERATED_HOME@` 占位符。

`config.json` 的 `theme.matugenTemplates` 是 ID → bool map，保留未知但合法 ID 的
已有状态。首次发现内置模板记录 `true`，用户模板记录 `false`；显式状态始终优先。
无效模板不能启用，也不会被设置中心送入生成。配置文件监听加 5 秒轮询刷新负责发现
首次创建的 registry、手工编辑以及输入文件的删除/恢复。

添加窗口复用 FilePicker，接收任意普通 UTF-8 模板文件。点击添加后由管理器静态校验并调用 Matugen
`--dry-run`（使用固定验证色，移除 hook），成功才写入注册。独立 `validate` CLI 保留，
UI 不要求用户先点击验证。添加期间使用固定占位的 BrailleSpinner，失败保持窗口并显示错误。Matugen 的
`--dry-run` 不渲染模板表达式，因此语法/渲染问题仍可能在实际生成时报告。
管理器复制源文件至用户 `templates/<ID>.<原扩展名>`，临时写入同目录 config 后
rename 替换；Clavis 写入者通过 flock 串行化，提交前检查配置是否被外部编辑。
失败不会发布半套 registry；不支持的配置语法需要用户先修复，symlink config 请手工管理。
外部编辑器仍应使用原子写入；提交前比较不能消除不遵守锁的编辑器的全部竞争窗口。

删除操作只移除用户 section，随后清理 `config.json` 状态；仅清理没有被其他注册
引用、且位于托管目录直属位置的普通源文件。手工注册的外部源文件、symlink 源和共享
源保留。**任何 output_path 都不会因关闭开关或删除注册而被删除。**

“打开模板位置”通过 argv 调用 `xdg-open` 打开源文件父目录，不打开生成目标。
默认目录处理器声明 `Terminal=true` 时，使用 `xdg-terminal-exec` 提供终端，避免
`xdg-open` 通用后端直接启动终端文件管理器却没有 TTY。不修改 MIME 默认配置。

模板中的 `post_hook` 是以用户权限执行的任意命令，不是沙箱。新发现用户模板默认
关闭；设置中心显示无点击/键盘动作的 terminal 信息标记，通过 tooltip 展示命令。
开关直接控制整个模板，不存在独立 hook 权限或启用确认。
验证和添加不执行 hook。用户启用模板即信任其内容，之后应谨慎修改模板和 hook。

每次生成在 `$CLAVIS_RUNTIME_HOME/temporary/matugen.XXXXXX/config.toml` 中写入 runtime
配置，不改两层 registry。先单独生成内部配色，输出 JSONL `core-ready` 后立即通知
`Appearance.reloadColors()`；再逐个生成有效且启用的外部模板，按 output_path 创建父目录。
新增模板无需修改 service、UI 或生成脚本中的应用列表。无 `--templates` 参数的脚本
调用只默认启用内置模板；`--templates ''` 仅生成内部配色。

生成脚本 stdout 是 schemaVersion 1 的状态 JSONL（`core-ready`、`core-error`、
`external-error`、`finished`）；Matugen 诊断通过 stderr/error 字段报告。退出 0 表示
成功，3 表示核心成功但外部失败，其他非零表示核心或调用失败。外部失败仍继续后续
模板，设置中心显示错误并通过 tooltip 提供详细信息。挂起的 hook 会延迟后续外部
模板，但不会延迟已经完成的核心配色重载；这里不提供命令沙箱或 hook 超时策略。

## Spotlight 应用排序与使用记录

设置中心 Spotlight → Applications → Application order 提供 Smart、Most used、
Recently used、Name；`ui-preferences.json` 的 `spotlightAppOrder` 分别保存
`smart`、`most-used`、`recently-used`、`name`，缺失或非法值默认 Name。
列表和网格共用排序；搜索时关键词相关度始终优先，使用排序只比较相同相关度，
最后按名称、desktop ID 确定稳定顺序。

使用记录单独保存在 `Paths.stateHome/spotlight-app-usage.json`（默认
`$XDG_STATE_HOME/clavis`，未设置时为 `~/.local/state/clavis`），按 desktop ID
记录 `launchCount` 和 Unix 毫秒 `lastLaunchedAt`。只记录 Spotlight 经现有启动
链路发出的有效请求，不统计终端或其他入口，也不声称确认应用窗口已成功出现。
历史文件缺失时从空记录开始，首次启动应用后原子保存；读取期间的启动先累积再
合并。无法读取、格式损坏或未知 schema 的文件保留原样，本次会话继续内存计数。

Most used 比较累计次数；Recently used 比较最后启动时间；Smart 使用
`log2(launchCount + 1)` 加最近使用分数：距上次启动不足 1 小时、1 天、7 天、
30 天分别加 8、6、4、2 分，更早或未知时间不加分。每次打开 Apps 或重新搜索时
按当前时间计算，不增加定时轮询；启动后不重排正在关闭的网格。
