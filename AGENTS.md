# Agent guidance

## Project context

Read [README.md](README.md) and the relevant documents under `docs/` before making project changes.

## Documentation

Keep high-level product context and requirements in `docs/PRODUCT.md`, and project-wide development guidance in this file. For each feature, use `docs/features/<feature>/product-design.md` for its user needs, behavior, requirements, and acceptance criteria, and `docs/features/<feature>/development-design.md` for its architecture, implementation approach, interfaces, data handling, and verification. Record feature decisions in the relevant design document.

## Project-wide technical context

TODO: Document shared system boundaries, technical constraints, and cross-feature conventions as they are established.

## Open items

TODO: Add project-specific conventions and verification steps when agreed.

## Coordination

Track milestones and issues in Linear. Do not create a separate roadmap file.

## Git Workflow

- `main` is the primary integration branch.
- Use short-lived task branches for substantive feature development, bug fixes, and refactoring.
- Use descriptive branch names such as `feat/voice-capture`, `fix/audio-permissions`, and `refactor/transcription-pipeline`.
- Review changes and run relevant verification before merging into `main`.
- Prefer small, independently reviewable pull requests.
- Direct commits to `main` are acceptable for initial repository setup and minor documentation or maintenance changes.
- Do not push, merge, force-push, or delete remote branches without explicit user authorization.
- Preserve unrelated uncommitted changes.
