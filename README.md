# Pomelo

Pomelo 是一款 macOS 原生的快速捕捉工具。用全局快捷键打开悬浮输入框，记录想法和待办，并将内容发送到 Obsidian。最低支持 macOS 15，Release 支持 Apple Silicon 和 Intel。

- [产品方向与路线图](docs/ROADMAP.md)
- [QA 架构与验证指南](docs/QA_ARCHITECTURE.md)

## 产品架构

<table>
  <thead>
    <tr><th colspan="2" align="center">Pomelo<br><sub>From thoughts to actions</sub></th></tr>
  </thead>
  <tbody>
    <tr>
      <td colspan="2"><strong>01 · Capture</strong><br>随时记录想法<br><sub>全局快捷键 · 悬浮输入框 · 流式 ASR · 上下文捕捉</sub></td>
    </tr>
    <tr>
      <td colspan="2"><strong>02 · Enhance</strong><br>将原始表达整理成可用的信息<br><sub>AI Polish · 上下文处理 · 输出偏好 · 结构化信息</sub></td>
    </tr>
    <tr>
      <td width="50%" valign="top"><strong>↗ Direct Output</strong><br>直接进入已有工作流<br><sub>文本插入 · Obsidian · Apple Notes · Todoist</sub></td>
      <td width="50%" valign="top"><strong>03 · Act</strong><br>从积累的想法推进下一步行动<br><sub>Home 提示 · Captures 检索 · 工具调用 · 任务委派</sub></td>
    </tr>
    <tr>
      <td colspan="2" align="center"><strong>Integration Layer</strong><br><sub>应用连接器 · 输出适配器 · CLI · MCP（后续）</sub></td>
    </tr>
  </tbody>
</table>

首发通过 CLI 连接外部 Agent，MCP 留作后续探索。各项能力的发布范围见[产品定义](PRODUCT.md)。

## 从 CLI 读取存档

打开 Pomelo 的 Archive 设置，启用本机 CLI 访问，点击「复制 CLI 帮助命令」。命令中的可执行文件路径可以直接交给能够执行本机命令的 Agent。Pomelo 需要保持运行，可以关闭窗口。

以安装在 `/Applications` 为例：

```sh
/Applications/Pomelo.app/Contents/Helpers/pomelo list --limit 10
/Applications/Pomelo.app/Contents/Helpers/pomelo search --query '访谈' --destination notes
/Applications/Pomelo.app/Contents/Helpers/pomelo get "$RECORD_ID"
```

将 `RECORD_ID` 设为列表或搜索返回的记录 ID。列表与搜索输出 JSON，并可将返回的 `nextCursor` 传给同一命令的 `--cursor` 获取下一页。在 Archive 设置关闭访问，可停止后续读取。

## 本地运行

用 Xcode 27.2（27B52）打开 `Pomelo.xcodeproj`，选择 `Pomelo` scheme 并运行。Debug 使用本地 ad hoc 签名，无需 Apple Developer Team。

语音识别默认使用千问 Qwen3 ASR Flash Realtime 北京区。在「设置 → 语音识别」填入对应地区的 API Key 并测试连接。也可以选择千问新加坡（国际）、ElevenLabs Scribe v3 Live 或 Soniox v6。详见 [ASR 选型与评测](eval/asr/eval-dashboard.md)。
