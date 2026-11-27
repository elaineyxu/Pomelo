# F4 Destination Integrations — 产品设计

> 文档类型：产品设计<br>
> 文档状态：已实现（待验收）<br>
> 设计日期：2026-11-26<br>
> 对应文档：[开发设计](development-design.md)

## 核心体验

用户在后台设置中选好常用目的地后，在捕捉框里写想法或待办，按 Return 即发送到该默认目标，无需每次选择。Apple Notes 得到一则可阅读的笔记；Todoist 得到一项任务，日期、项目和标签优先由 Todoist 自己解释。只有目标应用确认创建后才提示成功、清除草稿并收起。F4 只负责路由和忠实交付，不改写用户措辞；进一步 Polish 和按目标改写归 F6。

## 默认目的地与发送

- 后台设置提供默认目的地选择：Obsidian、Apple Notes 或 Todoist。选择会保存，后续捕捉直接使用；已有用户及首次使用均以 Obsidian 为初始值。bubble 不提供目标选择菜单，Return／发送按钮直接提交到默认目的地。
- 在正文中输入独立的 `@` 时，光标旁出现轻量目标建议，列出 Obsidian、Apple Notes、Todoist。用户可继续输入目标名筛选，用方向键移动、Return／点击确认，确认后插入完整的 `@destination` 指令；Escape 关闭建议，原文字保留。建议打开时 Return 只确认选项，不发送草稿；确认后再按 Return 才发送。若输入的是 Todoist 的普通 `@标签`，可继续输入而不选择建议，不改变默认目标。
- 正文任意位置可写独立的 `@obsidian`、`@notes` 或 `@todoist` 指定本次目标；前后以空白分隔，不能嵌在其他文字中。发送时才从交付副本中移除，失败或取消时原草稿原样保留。普通 `@标签` 不触发路由；若需要把 `@todoist` 等保留为字面内容，可写 `\@todoist`。多次写同一目标视为一次，写了不同目标则提示冲突并保持草稿，不猜测用户意图。显式指令仅覆盖本次发送，不修改后台默认值。
- Return／发送按钮沿用现有提交行为。发送中阻止重复提交；目标未配置、权限被拒、网络失败或结果不明时，不提示成功，保留可编辑草稿并给出针对该目标的处理入口。明确成功后沿用 F2 的短暂反馈与收起行为。

后台连接方式：Apple Notes 使用本机应用，首次发送或读取账户／文件夹时由 macOS 请求允许 Pomelo 控制 Notes；拒绝时显示授权说明并保留草稿。Todoist 在后台点“连接 Todoist”，打开官方授权页登录并授权，完成后回到 Pomelo，显示已连接账户与断开入口；用户无需复制 API token。未连接、授权失效或只获只读权限时不能发送，草稿保持原样。[Todoist 官方接入说明](https://developer.todoist.com/)、[Apple 自动化权限说明](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription)。

## 交付内容

**Apple Notes。** 后台可选择目标账户及其文件夹；不选择时使用 Notes 默认账户的默认文件夹。每次发送创建一则独立笔记，保留正文顺序、段落、换行和当前编辑器支持的标题、强调、列表及 Checklist；macOS 26 及以上使用 Notes 的 Markdown 导入，保留原生可点击的勾选项和已勾选状态。macOS 15 通过 HTML 写入，用 ☑／☐ 保留状态及顺序。首行自然成为 Notes 标题，不额外插入标题、时间或标签。目标账户／文件夹失效时保留草稿并要求重新选择，不擅自写入其他位置。不同账户对格式的支持可能不同，F4 的实机验收以 iCloud 或“在我的 Mac 上”账户为准。[Apple 说明首行标题及账户差异](https://support.apple.com/en-by/guide/notes/not9474646a9/mac)、[Notes 格式能力](https://support.apple.com/en-mide/guide/notes/apd1955d3b21/mac)。

**Todoist。** 每次发送创建一项任务；未设置默认项目且正文没有指定项目时，落入 Inbox。单行文本原样交给 Todoist Quick Add，让其解析日期、项目、标签和优先级；Pomelo 不预先推断这些字段。多行时首行作为 Quick Add 任务文本，其余内容作为任务描述，保持段落与原有 Markdown。若 Todoist 未能理解某段日期或指令，任务仍可能创建且未解析文本会留在任务名中；只在 API 确认创建后提示成功，不声称所有字段已正确解析。[Todoist Quick Add API](https://developer.todoist.com/api/v1/#tag/Quick-Add)、[Todoist 日期识别](https://www.todoist.com/help/todoist/features/turn-smart-date-recognition-on-or-off-63WfIr)。

后台 Todoist 设置提供可选的**默认项目**（不选则进入 Inbox）和**默认优先级**（不选则沿用 Todoist 的自然优先级）。设置一次后，普通捕捉直接沿用；正文中明确写出的 `#项目` 或 `p1`～`p4` 优先于相应默认值，且只影响本次任务。已保存的项目若被删除或失去访问权限，发送前提示重新选择，不悄悄改投 Inbox。这里借鉴 [Capture 的 Todoist 后台优先级设置](https://sir.studio/capture/integrations/todoist)；Capture 官方说明没有项目或标签配置，Pomelo 的默认项目是额外设计。[Capture 的 Apple Notes 集成](https://sir.studio/capture/integrations/apple-notes)也没有文件夹或格式选项；Pomelo 的 Notes 目标文件夹也是额外设计。

[Todoist 用量限制](https://www.todoist.com/help/account-and-billing/plans/usage-limits-in-todoist-e5rcSY)列出任务名最多 500 字符、描述最多 16,383 字符。F4 按这一较保守的描述上限校验交付内容。语音或文字使首行超过任务名上限时，将完整前缀作为任务名、超出的后缀按原顺序移入描述，不静默截断；若描述随之超过上限，则停止发送并显示原因，原草稿仍可编辑、复制或改送其他目的地。仅有路由指令、没有实际任务文本时也不创建任务。标题分割不得拆开组合字符；日期、项目等语法被分割后可能无法解析，需在测试中核对。

例如输入：

```text
明天买牛奶
记得买低脂的
顺便看保质期
```

发送后只创建一项任务：首行是任务文本，后两行在 Description 中保留换行。Return 仍直接发送，Shift-Return 用于输入换行。

Todoist 的[新版 Quick Add 帮助](https://www.todoist.com/help/todoist/features/use-task-quick-add-in-todoist-va4Lhpzz)推荐 `%label`；`@label` 目前仍可用，但官方计划停用。只有独立的 `@todoist` 等目标指令会由 Pomelo 消费；例如 `明天买牛奶 @todoist %采购` 会向 Todoist 发送 `明天买牛奶 %采购`。Todoist 的语法与账户语言决定解析结果，不在 F4 自动纠错。

## 验收场景

1. 在后台设置中选择并保存默认目标，关闭设置、重启应用后按 Return，内容仍发送到所选目标；bubble 中无需选择目标。`@notes` 等独立指令放在开头、中间或末尾均只覆盖本次发送；普通 `@标签` 和转义后的字面内容保留，默认值不变。不同目标指令并存时不发送。
2. 向 Apple Notes 发送中英混合、多段、标题、强调、列表和 Checklist，得到一则笔记；检查标题与可见正文，没有多余的路由指令或自动元数据。在 macOS 26 上分别检查已勾选和未勾选项可点击，并处于原本段落位置。
3. 向 Todoist 发送单行 `明天买牛奶 #Shopping @采购`，确认只创建一项任务，并核对实际任务名与被 Todoist 识别的字段；多行文本的后续段落出现在描述中。
4. 拒绝 Notes 自动化授权、缺少 Todoist 凭据、断网或 API 拒绝时，无成功提示，草稿可编辑且重启后可恢复；修复条件后可重试。发送中连按 Return 不产生重复任务／笔记。
5. 用键盘、中文输入法候选及 VoiceOver 检查后台默认目标设置、发送反馈和错误处理；确认输入法候选不发送。
6. 向 Todoist 发送接近 500 字符的首行、超长首行及接近／超过 16,383 字符的描述，检查分割后顺序、无截断、超限时不创建任务和草稿恢复；再用超长语音转录样本验证同一规则。
7. 在正文开头、中间及末尾输入 `@`，检查目标建议、键盘／鼠标选择、Escape、普通 Todoist 标签及中文输入法候选；建议打开时首次 Return 不发送，选定后再次 Return 才发送到显式目标。
8. 后台设置 Todoist 默认项目和优先级，检查普通任务沿用默认值；显式 `#项目`、`p1`～`p4` 分别覆盖对应默认值，另一项设置保持不变。删除默认项目或撤销访问后不误投 Inbox，草稿仍在。
9. 后台选择 Notes 账户／文件夹后发送，笔记落入选定文件夹；取消选择则使用 Notes 默认位置。文件夹失效或账户不可用时不改投其他位置，草稿仍在。
10. 首次连接 Todoist 时完成官方授权，回到 Pomelo 后可读取项目并发送；取消授权、撤销权限或断开连接后不能发送，原草稿保留。首次拒绝 Notes 自动化权限时同样不写入笔记。

## 待实测确认

- Notes 的 Markdown 清单已在 macOS 26.6.2 的 iCloud 默认文件夹及指定文件夹通过。其他 macOS 版本、不同账户间的笔记移动及发布签名组合仍需按发布范围复验。
- Todoist Quick Add 已实测将后续行写入任务描述。测试账号未识别中文「明天」，原词保留在任务标题。Markdown 混排与接近描述上限的真实写入仍需补测。
- Todoist 官方授权已在本机探针验证授权码交换、项目读取和令牌刷新。待发布环境配置完成后，从 Pomelo 设置走完整连接与发送流程。
