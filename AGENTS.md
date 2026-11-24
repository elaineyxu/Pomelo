# Agent guidance

## Documentation

- `PRODUCT.md`: Project-level product requirements.
- `docs/ROADMAP.md`: Feature roadmap, status, and links to design documents.
- `docs/features/<feature>/product-design.md`: Product requirements, user flows, and acceptance criteria.
- `docs/features/<feature>/development-design.md`: Technical design, implementation details, and testing strategy.
- 编写 Feature Design Docs 时遵循 `docs/DESIGN_GUIDELINES.md`。
- Keep feature-specific design documents in their corresponding feature directory.
- Do not create additional planning documents unless explicitly requested.

## QA

- Use `scripts/qa` for all feature development and follow the change-scope rules in [README.md](README.md#qa). Apply all matching rules and run the narrow checks first.
- Add targeted regression tests when fixing a bug or introducing a behavioral requirement. Expand QA infrastructure only when development reveals a concrete bottleneck.
- Reproduce a reported regression with a meaningful assertion when feasible. Keep the first failure evidence, fix the cause, and rerun the failing scenario and adjacent checks. Preserve existing tests and assertions. Update an approved visual reference only for an approved design change.
- Report the commands that ran, the artifact path for failures, and any required native or manual checks that remain unverified. An unavailable runner or a skipped check is not a pass.

## Git Branches

- Branch 命名格式：`<type>/<short-description>`，使用小写 kebab-case。
- 允许的 type：`feat`、`fix`、`docs`、`refactor`、`test`、`chore`。
- 每个 Branch 对应一个独立、可审查的变更。
- 同一 Feature 的产品设计、开发设计与实现沿用一个 `feat/<short-description>` Branch，不因先写文档另建 `docs/` Branch。
- 未经明确授权，不创建或切换 Branch，不执行 Commit、Push、Merge、Rebase 或其他可能改变 Git 历史的操作。
- 未经明确授权，不直接修改或推送到 `main`。
