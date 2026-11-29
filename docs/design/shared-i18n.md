# Shared web/iOS message catalog

The full review is in the session scratchpad at `shared-i18n-review.md`. This document records the decisions.

## Decisions (2026-11-29, revised the same day)

The first decision was a partial shared source of 300–450 keys. The user replaced it with a single source for every string, so that copy is edited in one place.

### Direction
Use a **single source for all UI strings**.
- `shared/i18n/*.json` holds every web and iOS UI string, with ko and en.
  - Each entry says which platform consumes it: the web message path(s), the iOS table and key(s), or both.
  - A string that means the same thing on both platforms is one entry with both targets.
- A dependency-free Node generator writes the consumers' files:
  - web `frontend/src/i18n/messages/ko.ts` and `en.ts`, as complete generated files;
  - every iOS `.xcstrings` table, as complete generated files with the existing tables and keys, so Swift call sites do not change.
- Placeholders use the web form `{name}` in the source. The generator emits `%@`, `%lld` and so on for iOS, and positional `%1$@` when a string has two or more arguments.
- The generated files are committed.
  - The web regenerates automatically before `npm run dev`, `build`, `type-check` and `test`.
  - Xcode builds the committed catalogs and needs no build script or Node.
  - CI runs the generator with `--check` and fails when a generated file differs from the source.
- Generated files are never edited by hand. `AGENTS.md` and the READMEs say to edit `shared/i18n` and regenerate.

### Copy differences between web and iOS
- Where the same meaning has different copy, I pick one, then report it. iOS copy is the default, because iOS was the reference for the mobile-web parity work. The web copy wins when it is clearly more specific or accurate.
- Every choice is listed in the table below, so the user can override any of them.

### English wording
- **To-do:** use `To-do` everywhere, not `Todo` or `To do`.
- **Errors:** use `Couldn't …`, not `Failed to …`, `Unable to …` or `Could not …`. Use a straight apostrophe.

### Rollout
1. Generator, source format and a mechanical import of the current web and iOS strings. The generated files must have exactly the same values as today; no copy changes in this step.
2. Copy unification: merge the differing pairs and apply the English wording rules, in the source only.

### Copy style (both platforms)
- Confirmation questions use `~할까요?`, not `~하시겠습니까?`.
- Use `해 주세요`, not `해주세요`.
- Follow the standard spacing: `할 일`, `진행 중`, `이번 달`, `전체 공개`.
- Ellipsis is the single character `…`, not `...`.
- Quote names in confirmations with straight double quotes: `"%@" 근무 유형을 숨길까요?` on iOS and `"{name}"` on the web. Do not use brackets or curly quotes. This follows the existing Calendar copy.

## Open points
- **Apple sign-in button:** `Continue with Apple` vs `Sign in with Apple`.
- **Name honorific spacing:** `{name}님`.
- **Backend coverage:** whether a missing error-code check is a warning or a failure.

## Copy choices
Filled in during step 2.
