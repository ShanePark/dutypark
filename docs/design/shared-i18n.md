# Shared web/iOS message catalog

The full review is in the session scratchpad at `shared-i18n-review.md`. This document records the decisions.

## Decisions (2026-11-29)

### Direction
Use a **partial shared source**.
- `shared/i18n/*.json` holds only the strings that mean the same thing on both platforms. The review estimates 300–450 keys.
- A dependency-free Node generator writes:
  - a TS module per namespace, which `ko.ts` and `en.ts` spread in, the same way `apiErrors` is today;
  - entries in the existing iOS `.xcstrings` tables, marked `extractionState: "manual"` with a "generated" comment.
- CI runs the generator with `--check` and fails on drift.
- Platform-only strings stay where they are. Examples are web `admin` and the iOS account deletion and OAuth flows.

### Rollout order
1. Widen `LocalizationCatalogTests` to the Feature catalogs, and confirm Xcode catalog editor behaviour with generated entries.
2. Add the generator skeleton and placeholder normalisation. Use web `{name}` in the source; the generator emits `%@` or positional `%1$@` on iOS. Put format-only changes in their own commit.
3. Pilot with the API error codes. iOS `Errors.xcstrings` becomes fully generated. Decide the 11 codes whose copy differs while doing this.
4. Move notification templates. Write the same value to both `Localizable` (for APNs `loc-key`) and `Notifications`.
5. Move common buttons and statuses, then sentences.

This starts after the current polish streams land, so it does not collide with their `ko.ts`, `en.ts` and `.xcstrings` edits.

### Copy style (both platforms, applies now)
- Confirmation questions use `~할까요?`, not `~하시겠습니까?`.
- Use `해 주세요`, not `해주세요`.
- Follow the standard spacing: `할 일`, `진행 중`, `이번 달`, `전체 공개`.
- Ellipsis is the single character `…`, not `...`.
- Quote names in confirmations with straight double quotes: `"%@" 근무 유형을 숨길까요?` on iOS and `"{name}"` on the web. Do not use brackets or curly quotes. This follows the existing Calendar copy.

## Open points, decided during the pilot unless raised earlier
- **en wording:** `To-do` vs `Todo`, `Failed to` vs `Couldn't`, `Continue with Apple` vs `Sign in with Apple`.
- **Name honorific spacing:** `{name}님`.
- **Backend coverage:** whether a missing error-code check is a warning or a failure.
- **AGENTS.md:** add a rule to edit shared strings in `shared/i18n` and regenerate.
