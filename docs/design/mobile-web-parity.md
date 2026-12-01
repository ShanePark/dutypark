# Mobile web parity with iOS

The iOS app is the reference. The iOS decisions live in `ios-modal-polish.md`; this document records how they port to the web and adds the web-only items (W1–W7).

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
- Do not move them to Settings, and do not remove them from the markup, because `introPresentation.test.ts` asserts them.

### Toasts
Web success and error toasts stay as they are.

### Today card
The today card is 1.03× on phones. This is already done in `components/common/CalendarGrid.vue`; do not touch that file or `calendarGridSpanStyle.test.ts`.

### Shared web/iOS message catalog
Under review. Out of scope for this pass. Edit `ko.ts` and `en.ts` as usual.

## Breakpoint and CSS rules
- Phone means `@media (max-width: 639px)`, which is Tailwind `max-sm:`. Desktop means `min-width: 640px` (`sm:`).
- Component classes in `style.css` such as `.modal-actions`, `.btn-*` and `.modal-header` live in `@layer components`. A utility on the same element overrides them, so `max-sm:`, `sm:` and plain utilities work without `!` (see `css-layering.md`).
  - Only the vendor overrides and the phone block are unlayered. They sit at the end of `style.css`, in that order, each after a marker comment.
  - Put a phone-only tweak on a single element in `max-sm:` utilities. Use the phone block only to change a component class or many sites at once; it still beats utilities on the same element.
  - Do not name a custom class like a Tailwind utility, and do not add classes that nothing uses.
  - Scoped `<style>` blocks stay unlayered and still beat utilities. Do not put a utility on an element for a property its scoped class already sets.
- Keep desktop markup. Wrap phone-only replacements in `.m-only`, and wrap desktop-only originals in `.m-hidden`; do not delete them.
- The test environment has no DOM. Guard every access to `window`, `matchMedia` and `ResizeObserver`.

## Streams and ownership
Paths are relative to `frontend/src`. Concurrent streams must never edit each other's files. Each stream edits its own i18n namespaces in both `ko.ts` and `en.ts`, adding keys only inside its own blocks.

### Stream F: foundations (lands first)

**Owns:**
- `style.css`, `style.test.ts`
- `composables/useSwal.ts` and its test
- `components/common/BaseModal.vue`
- `components/common/YearMonthPicker.vue`
- `components/common/datePickerGrid.ts`, `DatePickerField.vue` and their tests
- `components/common/FriendTagSelector.vue` and its test
- `utils/date.ts` and its tests

**Creates:**
- `components/common/LoadingState.vue`, `ErrorState.vue`, `EmptyState.vue`, `InlineErrorMessage.vue`, `MiddleEllipsis.vue`, `ToggleSwitch.vue`, with tests
- `composables/useIsPhone.ts`, `composables/useTouchedFields.ts`, with tests

**i18n:** the `common` and `errors` namespaces.

**Contracts:**
- **Phone CSS block** at the end of `style.css`:
  - W2: `.modal-container` gets radius 1rem and a border.
  - A1: `.modal-header` has a minimum height of 56px. `.hover-close-btn` and the new `.modal-back-btn` are 44×44 with 20px icons and 0.5 opacity when disabled.
  - A4 footers: `.modal-actions` and `.modal-actions-compact` use the modal background and a top divider, and their buttons are at least 44px tall and nowrap. `.modal-inline-error + .modal-actions` drops the divider.
  - Button helpers, added next to existing classes and with no effect on desktop:
    - `.m-btn`: min-height 44px, nowrap, ellipsis
    - `.m-btn-primary`: accent
    - `.m-btn-outline`: card background with a border
    - `.m-btn-danger`
    - `.m-btn-danger-text`
    - `.m-btn:disabled`: opacity 0.5
  - Utilities: `.m-hidden` and `.m-one-line`. `.m-only` is hidden at 640px and above.
  - W1/A3, SweetAlert confirms only, never `.swal2-toast`:
    - popup width `min(340px, 100vw - 2rem)`;
    - the actions row is full width and does not wrap;
    - buttons are flex 1 with a min-height of 44px;
    - `.swal2-cancel` gets order -1 and the outline style.
- **`useSwal.confirmAction`:**
  - Signature: `confirmAction({ title, message?, params?, confirmLabel, cancelLabel = 'common.actions.cancel', destructive?, animation? }): Promise<boolean>`.
  - The title is a question naming the target, and `confirmLabel` is a short verb.
  - Keep `confirm`, `confirmDelete` and `choose` backward-compatible.
- **Components:**

  | Component | Props | Emits |
  |---|---|---|
  | `LoadingState` | `label?`, `size?: 'page' \| 'section'`. Pixel-identical to the existing `py-20` Loader2 block, with `role="status"`. | – |
  | `ErrorState` | `message`, `title?`, `retryLabel?`, `retrying?`, `size?`. `role="alert"`. | `retry` |
  | `EmptyState` | `icon?`, `title`, `description?`, `actionLabel?` | `action` |
  | `InlineErrorMessage` | `message: string \| null`. Renders `.modal-inline-error` with `role="alert"` and an AlertCircle; placed right before `.modal-actions`. | – |
  | `MiddleEllipsis` | `text`, `tailLength?`. Only truncates when the text actually overflows; a short email must show in full. | – |
  | `ToggleSwitch` | `modelValue`, `disabled?`, `loading?`, `label?`. `role="switch"`. The style moves here from `SettingsView`'s `.push-switch`. | `update:modelValue` |

- **Composables:**
  - `useIsPhone(): Readonly<Ref<boolean>>` returns false when there is no window.
  - `useTouchedFields<K>()` returns `{ isTouched, touch, touchAll, showInvalid(k, invalid), reset }`.
- **`utils/date.ts`:**
  - `formatDisplayDate` → `2026.04.08 (수)` / `(Wed)`
  - `formatDisplayTime` → `09:00`
  - `formatDisplayDateTime`
  - `formatDisplayDateRange(start, end?, { allDay? })`
  - Date-only strings go through `parseDateOnly`. Existing functions are unchanged.
- **B5 `YearMonthPicker`:**
  - Header: the `연월 선택` title and an X.
  - Year navigation sits at the top of the body; the 4×3 grid stays.
  - Footer: `[취소 outline][이번 달 primary]`.
- **A7 `DatePickerField` display:** uses `formatDisplayDate` on all widths.

### Stream A: calendar, duty, D-Day, search, report

**Owns:**
- `views/duty/*`
- `components/duty/*` except `TodoDetailModal.vue` and `TodoAddModal.vue`
- `components/common/ReportModal.vue`

**i18n:** `duty`, `report`, `visibility`, `dutyAbbreviation`.

**Items:**
- A1: `DayDetailModal` gets a back control in create and edit modes and loses the footer close on read-only views.
- A3: confirmations move to `confirmAction`; `UntagConfirmModal` is replaced.
- A4: primary buttons, never green.
- A5: `DDayModal` and `ScheduleForm`.
- A7: every displayed date.
- B1: D-Day badge colours, no delete in the editor, empty state, `ToggleSwitch`.
- B4: the search hint appears once.
- W3: `DutyView` uses `LoadingState` and `ErrorState`.
- Bug: `report.versionLabel` is shown raw in the report sheet. The key only exists under `apiErrors.report`.

### Stream B: team and todo

**Owns:**
- `views/team/*`, `components/team/*`
- `views/todo/*`, `components/todo/*`
- `components/duty/TodoDetailModal.vue`, `TodoAddModal.vue`

**i18n:** `team`, `todoBoard`, `apiErrors.dutyBatch`.

**Items:**
- W3 bug: a failed team load must show `ErrorState` with retry, never the "팀 없음" (no team) screen. Write the test RED first.
- B2: team manage page.
  - Phone `PageHeader`; this depends on stream C's PageHeader prop, so do it last.
  - Standard section titles.
  - A "매니저" badge.
  - A light member-removal action.
- B3: team schedule editor.
  - Separate add and edit titles.
  - Dismissal blocked while saving.
  - Discard confirmation.
  - Inline errors.
- B7: plain team name, attachment thumbnails not clipped (fix in the wrapper only).
- A3, A4, A5, A7 in owned files, including "할일" → "할 일" and "진행중" → "진행 중".

### Stream C: settings, my info, more, notifications, friends, support, dashboard, global header

**Owns:**
- `views/settings/*`, `views/member/*`, `views/more/*`, `views/notification/*`, `views/support/*`, `views/dashboard/*`
- `components/member/*` and the friend components
- In `components/common/`: `SessionTokenList`, `sessionClient.ts`, `ProfilePhotoUploader`, `ImageCropModal`, `NotificationBell`, `NotificationDropdown`, `FriendSearchModal`, the Help components, `ImpersonationBanner`, the PWA and push guides, and `PageHeader.vue`
- `components/layout/*`
- `composables/useLogout.ts`, `useNavigateBack.ts`
- `router/routes.ts`

**i18n:** the remaining namespaces.

**Items:**
- W4: sub-page title bar, phone only. Centered title, a 44×44 `<` button, fixed under the app top offset.
  - Add `PageHeader` `phoneOnly`.
  - Add `meta.phoneSubPage` routes, including team manage.
- W5: single-row phone header, keeping the locale and theme switchers (D2). On phone sub-pages the app header is hidden in CSS and the page bar takes its place.
- W7:
  - The more page rows.
  - Notification bulk actions, disabled when there is nothing to act on.
  - The unified unread dot.
  - Settings and my info card radius.
- B6: my info.
  - Sessions show the current device plus the 5 most recent, then "모두 보기 (N)".
  - `formatSessionIp`: compressed IPv6, loopback shown as "로컬".
  - The photo "default image" action is destructive.
- B7: `ToggleSwitch`.
- A3, A4, A5, A7, A8 (`MiddleEllipsis` for emails) and W3 in owned files.

### Not owned by anyone in this pass
Admin views keep the old `useSwal` APIs. The phone SweetAlert CSS still applies to them.

## Verification
- **Per stream:** `npx vitest run <paths>`.
- **Integration:** `npm run type-check`, `npm run build`, `npm test`.
- **Browser:** headless Playwright at 375×812 and at desktop 1280, in light and dark.
  - Before shots: `scratchpad/webpolish/before`.
  - Capture script: `scratchpad/webpolish/scripts/capture.js`.
