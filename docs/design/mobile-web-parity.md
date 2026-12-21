# Mobile web parity with iOS

The iOS app is the reference. The iOS decisions live in `ios-modal-polish.md`; this document records how they port to the web and adds the web-only items (W*).

The work landed on 2026-11-29 (`045be15b`, `371a1df3`, `5503aaad`, `7d966c95`). Known gaps are listed under [Gaps](#gaps-checked-2026-12-22).

## Decisions (2026-11-29)

### D1. Scope
Text, formats and behaviour apply on **all web widths**, phone and desktop. This covers:
- confirmation copy (A3);
- [취소][primary] footers in place of the footer "닫기" on forms (A1);
- date and time formats (A7);
- the "할 일 / 진행 중 / 완료" wording (A7);
- validation shown only after a field is touched, and inline save errors (A5);
- discard confirmation and blocked dismissal while saving (B3);
- bug fixes.

Visual layout and style changes apply on **phones only** (`max-width: 639px`). These include:
- sizes and button colours;
- modal radius;
- headers;
- confirmation button order and size.

Desktop must stay pixel-identical.

### D2. Global header
- On phones the header becomes a single row.
- The locale and theme switchers stay in the web header. They are compact, and this is a web-only difference we accept.
- Do not move them to Settings, and do not remove them from the markup, because `introPresentation.test.ts` asserts them. Settings also has a language section since `ee2f7478`; it uses the same locale store, so both stay in sync.

### Toasts
Web success and error toasts stay as they are.

### Today card
The today card is 1.03× on phones, in `components/common/CalendarGrid.vue`. `calendarGridSpanStyle.test.ts` guards it.

### Shared web/iOS message catalog
Decided separately in `shared-i18n.md`: every string is edited in `shared/i18n/messages/*.json`, and `ko.ts` and `en.ts` are generated.

## Breakpoint and CSS rules
- Phone means `@media (max-width: 639px)`, which is Tailwind `max-sm:`. Desktop means `min-width: 640px` (`sm:`).
- Component classes in `style.css` such as `.modal-actions`, `.btn-*` and `.modal-header` live in `@layer components`. A utility on the same element overrides them, so `max-sm:`, `sm:` and plain utilities work without `!` (see `css-layering.md`).
  - Only the vendor overrides and the phone block are unlayered. They sit at the end of `style.css`, in that order, each after a marker comment.
  - Put a phone-only tweak on a single element in `max-sm:` utilities. Use the phone block only to change a component class or many sites at once; it still beats utilities on the same element.
  - Do not name a custom class like a Tailwind utility, and do not add classes that nothing uses.
  - Scoped `<style>` blocks stay unlayered and still beat utilities. Do not put a utility on an element for a property its scoped class already sets.
- Script code asks `useIsPhone()`, which uses the same query.
- Keep desktop markup. Wrap phone-only replacements in `.m-only`, and wrap desktop-only originals in `.m-hidden`; do not delete them.
- The test environment has no DOM. Guard every access to `window`, `matchMedia` and `ResizeObserver`.

## What was built
Paths are relative to `frontend/src`. The work was split into streams F, A, B and C; some test names and comments still use the letters, such as `streamCConfirmations.test.ts`.

### Foundations (stream F)

- **Phone CSS block** at the end of `style.css`:
  - W2: `.modal-container` gets radius 1rem and a border.
  - A1: `.modal-header` has a minimum height of 56px. `.hover-close-btn` and `.modal-back-btn` are 44×44 with 20px icons and 0.5 opacity when disabled.
  - A4 footers: `.modal-actions` and `.modal-actions-compact` use the modal background and a top divider, and their buttons are at least 44px tall and nowrap. A `.modal-inline-error` right above them carries the divider instead.
  - Button helpers, added next to existing classes and with no effect on desktop:
    - `.m-btn`: min-height 44px, nowrap, ellipsis
    - `.m-btn-primary`: accent
    - `.m-btn-outline`: card background with a border
    - `.m-btn-danger`
    - `.m-btn-danger-text`
    - `.m-btn:disabled`: opacity 0.5
    - `.m-btn-wrap` inside `.modal-actions`: a long label wraps between words instead of clipping
  - Utilities: `.m-hidden` and `.m-one-line`. `.m-only` is hidden at 640px and above.
  - W1/A3, SweetAlert confirms only, never `.swal2-toast`:
    - popup width `min(340px, 100vw - 2rem)`;
    - the actions row is full width and does not wrap;
    - buttons are flex 1 with a min-height of 44px, and long labels wrap between words;
    - `.swal2-cancel` gets order -1 and the outline style;
    - a three-way `choose` (`.dp-swal-choice`) stacks its buttons, cancel last.
- **`useSwal.confirmAction`:**
  - Signature: `confirmAction({ title, message?, params?, confirmLabel, cancelLabel = 'common.actions.cancel', destructive?, animation? }): Promise<boolean>`.
  - The title is a question naming the target, and `confirmLabel` is a short verb.
  - `confirm`, `confirmDelete` and `choose` still exist beside it. New confirmations use `confirmAction`; `choose` is for three-way choices.
- **Components:**

  | Component | Props | Emits |
  |---|---|---|
  | `LoadingState` | `label?`, `size?: 'page' \| 'section'`. Pixel-identical to the existing `py-20` Loader2 block, with `role="status"`. | – |
  | `ErrorState` | `message`, `title?`, `retryLabel?`, `retrying?`, `size?`. `role="alert"`. | `retry` |
  | `EmptyState` | `icon?`, `title`, `description?`, `actionLabel?` | `action` |
  | `InlineErrorMessage` | `message: string \| null`. Renders `.modal-inline-error` with `role="alert"` and an AlertCircle; placed right before `.modal-actions`. | – |
  | `MiddleEllipsis` | `text`, `tailLength?`. Only truncates when the text actually overflows; a short email must show in full. | – |
  | `ToggleSwitch` | `modelValue`, `disabled?`, `loading?`, `label?`. `role="switch"`. It holds the style that was `SettingsView`'s `.push-switch`. | `update:modelValue` |

- **Composables:**
  - `useIsPhone(): Readonly<Ref<boolean>>` returns false when there is no window.
  - `useTouchedFields<K>()` returns `{ isTouched, touch, touchAll, showInvalid(k, invalid), reset }`.
- **`utils/date.ts`:**
  - `formatDisplayDate` → `2026.04.08 (수)` / `(Wed)`
  - `formatDisplayTime` → `09:00`
  - `formatDisplayDateTime`
  - `formatDisplayDateRange(start, end?, { allDay?, locale? })`
  - Date-only strings go through `parseDateOnly`. The date functions take an optional locale and default to the app's.
- **B5 `YearMonthPicker`** on phones (desktop keeps the year stepper as its header):
  - Header: the `연월 선택` title and an X.
  - Year navigation sits at the top of the body; the 4×3 grid stays.
  - Footer: `[취소 outline][이번 달 primary]`.
- **A7 `DatePickerField` display:** uses `formatDisplayDate` on all widths.

### Calendar, duty, D-Day, search, report (stream A)
- A1: on phones, `DayDetailModal` has a back control in create and edit modes, and read-only views have no footer close.
- A3: confirmations use `confirmAction`; it replaced `UntagConfirmModal`.
- A4: primary buttons are accent on phones, never green.
- A5: `DDayModal` and `ScheduleForm`.
- A7: every displayed date.
- B1: D-Day badge colours follow the list on phones, there is no delete in the editor, an empty list shows an add action on phones, and switches are `ToggleSwitch`.
- B4: the search hint appears once.
- W3: `DutyView` uses `LoadingState` and `ErrorState`.
- `report.versionLabel` is defined, so the report sheet no longer shows the raw key.

### Team and to-do (stream B)
- W3: a failed team load shows `ErrorState` with retry, never the "팀 없음" (no team) screen.
- B2: team manage page on phones: the `PageHeader` title bar, standard section titles, a "매니저" badge and a light member-removal action.
- B3: team schedule editor: separate add and edit titles, dismissal blocked while saving, discard confirmation and inline errors.
- B7: plain team name on phones. Attachment thumbnails are not clipped; the current to-do detail layout is in `todo-detail-redesign.md`.
- A3, A4, A5 (except for the gaps below) and A7, including "할 일" and "진행 중" with standard spacing.

### Settings, my info, more, notifications, friends, support, dashboard, global header (stream C)
- W4: sub-page title bar, phone only and signed in only. Centered title, a 44×44 `<` button, fixed at the top (below the acting-as banner when it shows).
  - `PageHeader` has `phoneOnly`, for pages whose desktop header is their own (team manage).
  - Routes opt in with `meta.phoneSubPage`: my info, settings, friends, team manage, notifications and support.
- W5: single-row phone header, keeping the locale and theme switchers (D2). On phone sub-pages the app header is hidden in CSS and the page bar takes its place.
- W7:
  - The more page rows.
  - Notification bulk actions, disabled when there is nothing to act on.
  - The unified unread dot.
  - Settings and my info card radius.
- B6: my info.
  - Sessions show the current device plus the 5 most recent, then "모두 보기 (N)".
  - `formatSessionIp`: compressed IPv6, loopback shown as "로컬".
  - The photo "default image" confirmation is destructive.
- B7: `ToggleSwitch`.
- A3, A4, A5, A7, A8 (`MiddleEllipsis` for emails) and W3, except for the gaps below.

### Admin views
They were outside the parity work and were rebuilt later on the same foundations (`confirmAction`, `LoadingState`, `ErrorState`); see `admin-moderation.md`.

## Gaps (checked 2026-12-22)
- A1: `DutyPatternCard` and `ImageCropModal` still label the footer cancel "닫기". `FriendSearchModal`, `PolicyModal`, the read mode of `AiSchedulePolicyModal` and the visibility picker in `CalendarVisibilityCard` still have a footer close button on phones.
- A3: connecting and disconnecting a social account in `MemberView` still use `confirm` and `confirmDelete`, and the connect title is a label, not a question.
- A4: the request button in `FriendSearchModal` and the accept button in `FriendRequestList` are green on phones too.
- A5: a failed save in the to-do modals, team creation, the duty pattern modal and the visibility picker opens an error alert instead of an inline message. The team creation form also marks the empty name as invalid as soon as it opens.
- B6: the "default image" button itself is neutral grey; only its confirmation is destructive.
- W3: `DashboardView` shows load errors as plain text without a retry. `MemberView` only opens an error alert when the account fails to load.

## Verification
- **Checks:** the affected tests with `npx vitest run <paths>`, then `npm run type-check`, `npm run build` and `npm test`.
- **Browser:** headless Playwright at 375×812 and at desktop 1280, in light and dark.
