# Agent guidance

## Documentation

- `PRODUCT.md`: Project-level product requirements.
- `docs/ROADMAP.md`: Feature roadmap, status, and links to design documents.
- `docs/features/<feature>/product-design.md`: Product requirements, user flows, and acceptance criteria.
- `docs/features/<feature>/development-design.md`: Technical design, implementation details, and testing strategy.
- 编写 Feature Design Docs 时遵循 `docs/DESIGN_GUIDELINES.md`。
- Keep feature-specific design documents in their corresponding feature directory.
- Do not create additional planning documents unless explicitly requested.
- Feature Design 页首只使用 `docs/DESIGN_GUIDELINES.md` 规定的元信息字段；`对应文档` 仅在同一 Feature 的 `product-design.md` 与 `development-design.md` 之间互链，不加入全局规范、其他 Feature 或 commit 基线。
- Product Design 只写本 Feature 必需的用户行为和验收；不要重复 Roadmap、另设冗长的范围／非目标章节，或未经确认替用户定下文件名、数据管理等产品规则。Development Design 以已确认的 Product Design 和真实代码为依据，不扩大本 Feature 范围。

## Git Branches

- Branch 命名格式：`<type>/<short-description>`，使用小写 kebab-case。
- 允许的 type：`feat`、`fix`、`docs`、`refactor`、`test`、`chore`。
- 每个 Branch 对应一个独立、可审查的变更。
- 同一 Feature 的产品设计、开发设计与实现沿用一个 `feat/<short-description>` Branch，不因先写文档另建 `docs/` Branch。
- 未经明确授权，不直接修改或推送到 `main`。
