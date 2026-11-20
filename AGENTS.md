# Agent guidance

## Documentation

- `PRODUCT.md`: Project-level product requirements.
- `docs/ROADMAP.md`: Feature roadmap, status, and links to design documents.
- `docs/features/<feature>/product-design.md`: Product requirements, user flows, and acceptance criteria.
- `docs/features/<feature>/development-design.md`: Technical design, implementation details, and testing strategy.
- 编写 Feature Design Docs 时遵循 `docs/DESIGN_GUIDELINES.md`。
- Keep feature-specific design documents in their corresponding feature directory.
- Do not create additional planning documents unless explicitly requested.

## Git Branches

- Branch 命名格式：`<type>/<short-description>`，使用小写 kebab-case。
- 允许的 type：`feat`、`fix`、`docs`、`refactor`、`test`、`chore`。
- 每个 Branch 对应一个独立、可审查的变更。
- Feature Branch 可以包含该 Feature 的 Product Design、Technical Design、Implementation 和 Tests，无需为每类工作单独创建 Branch。
- 未经明确授权，不创建或切换 Branch，不执行 Commit、Push、Merge、Rebase 或其他可能改变 Git 历史的操作。
- 未经明确授权，不直接修改或推送到 `main`。