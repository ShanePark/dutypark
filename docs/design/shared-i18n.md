# Shared copy style

Copy rules for every web and iOS string. The strings live in `shared/i18n/messages/*.json`; the file
format and commands are in `shared/i18n/README.md`.

## Copy style (both platforms)

### Korean
- Confirmation questions use `~할까요?`, not `~하시겠습니까?`.
- Use `해 주세요`, not `해주세요`.
- Follow the standard spacing: `할 일`, `진행 중`, `이번 달`, `전체 공개`.
- Say `할 일`, not `TODO`, notifications included.
- Attach the honorific to the name with no space: `{name}님`.

### English
- **To-do:** use `To-do` everywhere, not `Todo` or `To do`.
- **Errors:** use `Couldn't …`, not `Failed to …`, `Unable to …` or `Could not …`. Use a straight apostrophe.
- **Sign in:** use `sign in`, not `log in`.

### Both
- Ellipsis is the single character `…`, not `...`.
- Quote names in confirmations with straight double quotes: `"{name}" 근무 유형을 숨길까요?`. Do not use brackets or curly quotes.

The `*CopyStyle.test.ts` files in `frontend/src` and `SharedCopyStyleTests` on iOS guard these rules.
