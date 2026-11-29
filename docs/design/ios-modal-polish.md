# iOS modal polish

This file records the design decisions agreed with the owner, one item at a time. Each decision is final once it is listed here. Work packages implement only the decisions listed.

## A1. Modal header and dismiss controls (decided 2026-11-29)

### Rules

1. **One shared header.** Every custom modal (`DPModalOverlay` + `DPModalPanel`) uses `DPModalHeader`. Its style matches today's Day detail header:
   - `DPColor.backgroundTertiary` band;
   - bold heading-size title in `textPrimary`;
   - a plain `xmark` (17pt semibold, `textPrimary`) in a 44×44 hit area, labelled "닫기"/"Close";
   - when disabled, `DPChrome.disabledOpacity`;
   - while `isWorking`, a `ProgressView` replaces the X.

   Native `.sheet` / `.alert` / `.confirmationDialog` presentations are out of scope for A1.

2. **Read-only and info modals** have no footer "닫기"; the header X is the only dismiss control. Examples: D-Day detail, read-only Day detail, member search, visibility settings, help.
   - The footer keeps only real actions, such as D-Day detail [수정][삭제] when `canManage`.
   - With no actions, there is no footer at all.

3. **Form, edit and picker modals** keep a footer [취소][primary action]. Examples: D-Day add/edit, schedule editor, duty type editor, team schedule, team creation, batch upload, month picker, duty comparison.
   - The cancel button is labelled **취소 / Cancel**, never 닫기 / Close.
   - It behaves exactly like the header X, including the existing discard-changes confirmation when dirty.
   - Button colours and styles are not changed in A1; that is item A4.

4. **Nested editor inside the Day detail modal** (schedule add/edit):
   - The header shows a leading `<` back button (`chevron.left`, 44×44, labelled "뒤로"/"Back"). It returns to the schedule list, with the discard check when dirty.
   - The header X closes the whole modal, also with the discard check when dirty.
   - The footer is [취소][저장]. 취소 returns to the schedule list, the same as `<`.

5. **Haptics:** keep the current semantic mapping from AGENTS.md. An explicit dismissal is a routine impact; a cancelled operation emits no outcome feedback. Emit one event per transition.

### `DPModalHeader` contract

The Components work package owns this contract; other packages call it, never fork it. It lives in `ios/Dutypark/Components/DPModalHeader.swift`.

```swift
struct DPModalHeader<Title: View, Accessory: View>: View {
    init(
        onBack: (() -> Void)? = nil,   // non-nil shows the leading back chevron
        isBackDisabled: Bool = false,
        isCloseDisabled: Bool = false,
        isWorking: Bool = false,       // ProgressView in place of the X
        onClose: @escaping () -> Void,
        @ViewBuilder title: () -> Title,
        @ViewBuilder accessory: () -> Accessory  // optional rows under the title row, e.g. the duty chips
    )
}
// Convenience overloads:
//   - Accessory == EmptyView (no accessory);
//   - a plain `Text` title.
```

Layout:
- Horizontal padding `DPSpacing.medium`, trailing reduced so the X's 44pt hit area aligns optically with the edge.
- Vertical padding `DPSpacing.small`.
- The title takes up to 2 lines, leading-aligned.

## A3. Confirmation dialogs (decided 2026-11-29)

1. **One confirmation surface.** Every two-choice confirmation (cancel + confirm) uses the shared `DPConfirmationPanel` through the existing `DPConfirmationPresentation` helpers. Its maximum width is 340.
   - Hand-rolled panels are replaced: `CalendarDestructiveConfirmationModal`, `DDayDeleteConfirmationModal`, and `TeamAsyncConfirmationPanel` unless it already wraps `DPConfirmationPanel`.
2. **Native confirmation alerts become the shared panel too.** This covers native `.alert` / `.confirmationDialog` that ask the user to choose between cancelling and proceeding, such as discard changes, sending a friend request, and other destructive or committing confirmations.
   - Native alerts with a single OK button (errors, notices, unsupported links) stay as they are; that is item A5.
   - Existing behaviour is preserved: which action runs, dismissal guards, the discard flow returning to the right exit, and haptics as in AGENTS.md (`.warning` before destructive intent, outcome feedback only after completion).
3. **Copy and layout:**
   - The title names the target, for example "친구를 삭제할까요?".
   - The confirm button is a short verb, for example 삭제 / Remove, 버리기 / Discard, 보내기 / Send.
   - The cancel button is 취소 / Cancel.
   - Button labels stay on one line (`lineLimit(1)`) and shrink slightly when they overflow. The buttons stack vertically only at accessibility Dynamic Type sizes.

## A4. Button roles and styles (decided 2026-11-29)

1. **Primary actions use the app accent (blue).** This covers save, add, create, confirm and similar actions, via `DPPrimaryButtonStyle`.
   - `DPSuccessButtonStyle` (green) is no longer used for primary form actions.
   - System `.borderedProminent` / `.bordered` buttons become the matching DP styles.
   - Destructive actions keep `DPDestructiveButtonStyle`.
2. **Modal footers** are the panel background with the standard thin divider above them, as in the Calendar schedule editor.
   - No dark or coloured footer bands, such as the ones in the Team manage modals.
3. **Cancel or secondary buttons in modal footers and confirmations** use `DPOutlineButtonStyle`: panel background and a border.
   - Filled grey `DPSecondaryButtonStyle` is not used for footer cancel buttons. It stays valid elsewhere, for example for in-content secondary actions.
4. **Disabled buttons:** the whole button keeps its colour at `DPChrome.disabledOpacity`.
   - This covers primary, destructive and outline buttons.
   - No disabled state may look enabled, for example full-strength green with dimmed text.

## A5. Validation and error states (decided 2026-11-29)

1. **Validation appears only after interaction.**
   - A freshly opened form shows no invalid borders or error text. The primary button stays disabled while the form is invalid.
   - A field shows its invalid border and message once the user has touched it, meaning it was edited and then lost focus, or it was cleared.
   - Cross-field messages such as "passwords don't match" follow the same rule: they appear once the fields involved have been touched.
   - Feature code tracks touched fields and passes `isInvalid: touched && invalid` to the existing input chrome. No speculative form framework.
2. **Errors are shown according to context:**
   - **A save or submit failure inside a modal** is shown inline with `DPInlineErrorMessage`, at the top of the modal footer above the buttons. The user's input stays. The message clears on the next attempt or edit.
   - **A screen or section that fails to load** shows `DPErrorState` with a retry action in place of the content, wherever a retry makes sense.
   - **Other one-off action failures** (outside a modal, with no content to replace) keep the native single-OK alert.
   - Haptics follow AGENTS.md: `.error` for an actionable failure, once per failure.

### `DPInlineErrorMessage` contract

The Components work package owns this contract. It lives in `ios/Dutypark/Components/DPInlineErrorMessage.swift`.

```swift
struct DPInlineErrorMessage: View {
    init(_ message: String)
}
```

- It shows an `exclamationmark.circle.fill` icon plus the text, in `DPColor.danger` with `DPTypography.supporting`.
- It is leading-aligned and wraps to multiple lines.
- It is announced to VoiceOver when it appears.

## A6. Font fallback (decided 2026-11-29)

Every user-facing text uses the app typography (`DPTypography.*`). Replace any system-font text you find in owned files, such as the account deletion screens, `.font(.system(...))` on text, or bare `.headline`/`.body`. SF Symbols sizing via `.font(.system(size:))` on `Image` is fine.

## A7. Display formats and naming (decided 2026-11-29)

1. **Display dates:**
   - Date only: `2026.04.08 (수)`; in English `2026.04.08 (Wed)`. The weekday follows the app language.
   - Time: `09:00`, minutes only, never seconds.
   - Date and time: `2026.04.08 (수) 09:00`.
   - This applies to read-only displays and to the value shown inside date input fields (`DPDateField`).
   - API/ISO strings are never shown raw.
   - Relative or compact formats that are deliberate stay as they are, for example the calendar's month header, D-Day counters, and "n minutes ago" style.
2. **Shared formatter:** use the shared formatter instead of ad-hoc `DateFormatter`s for display. It lives in `ios/Dutypark/Core/Localization/DPDisplayDateFormat.swift` and is owned by the Components work package:
   ```swift
   enum DPDisplayDateFormat {
       static func date(_ date: Date) -> String        // 2026.04.08 (수)
       static func time(_ date: Date) -> String        // 09:00
       static func dateTime(_ date: Date) -> String    // 2026.04.08 (수) 09:00
   }
   ```
   It uses the app's current language (follow the existing localization helpers) and the Gregorian calendar.
3. **Todo status names** are one set everywhere (menus, columns, chips, filters):
   - Korean: 할 일 / 진행 중 / 완료.
   - English: To do / In progress / Done.
   - "할일" is spelled "할 일" everywhere.

## A8. Label wrapping and truncation (decided 2026-11-29)

1. **Button and pill labels** stay on one line, with `lineLimit(1)` and a modest `minimumScaleFactor` (about 0.8). This is the same rule as A3. Fix the reported cases: 삭제, 친구 삭제, 계정 전환, 비밀번호 변경, 계정 삭제, "Off on holidays", "Created: …".
2. **Emails and identifiers** stay on one line and truncate in the middle (`truncationMode(.middle)`), for example `test@…park`.
3. **Values such as dates and times in form rows** must not be truncated. Give the value column priority (`layoutPriority`, flexible label column) so the full value fits on iPhone 13 mini.
4. **User-entered body text** (titles, descriptions) keeps wrapping as today.

## A9. Tokens (decided 2026-11-29)

In files touched by this pass only, replace hard-coded corner radii, shadows, colours and spacing with the existing `DPRadius`, `DPSpacing`, `DPColor`, `DPChrome` and shadow tokens where an equivalent exists. This is not an app-wide refactor, and it must not visibly change anything beyond rounding to the nearest token.

## B1–B5. Per-screen items (decided 2026-11-29)

### B1. D-Day
- The detail badge uses the same colour rule as the D-Day list, and its text meets contrast on every badge colour (no white text on yellow).
- The D-Day edit screen opened from the detail no longer has its own delete button; delete lives only in the detail footer.
- An empty D-Day list shows an empty state with an add action.

### B2. Team manage
- The dark header card becomes a standard navigation bar, the same as My info and Settings. The dark section bands become the standard section titles used elsewhere.
- Demoting a manager uses a fitting icon instead of a trash can.
- Removing a member is a light text or icon button that opens the shared confirmation.
- Managers get a badge.
- The "no team" screen is tidied to the standard empty state.

### B3. Team schedule editor
It behaves like the Calendar schedule editor:
- a spinner in the save button while saving, with dismissal blocked;
- the shared discard confirmation when closing with changes;
- the title distinguishes add from edit ("팀 일정 추가" / "팀 일정 수정").

### B4. Schedule search
The duplicated hint text ("Enter a title or description to search.") appears only once.

### B5. Month picker
- One month picker modal everywhere: the Calendar style, with `DPModalHeader` and footer [취소][이번 달]. It replaces the native sheets in Team and Guest.
- The Components package extracts it as a shared component, `ios/Dutypark/Components/DPMonthPickerModal.swift`, and records its API here before others adopt it.

#### `DPMonthPickerModal` API

```swift
struct DPMonthPickerModal: View {
    struct Labels {
        let title: String                  // header, e.g. "연월 선택"
        let cancel: String                 // footer, "취소"
        let currentMonth: String           // footer, "이번 달"
        let month: (Int) -> String         // grid label for 1...12
        let previousYear: (Int) -> String  // VoiceOver label, given the target year
        let nextYear: (Int) -> String
    }
    static let maximumPanelHeightRatio: CGFloat  // 0.9

    init(
        selectedYear: Int,
        selectedMonth: Int,
        availableHeight: CGFloat,          // DPModalOverlay's availableSize.height
        labels: Labels,
        identifierPrefix: String,          // also "<prefix>.previousYear/.nextYear/.month.N/.cancel/.current"
        onDismissabilityChange: @escaping (Bool) -> Void = { _ in },
        onSelect: @escaping (_ year: Int, _ month: Int) async -> Void,
        onCurrentMonth: @escaping () async -> Void,
        dismiss: @escaping () -> Void      // DPModalOverlay's dismiss
    )
}

// Host it the same way as other compact modals:
.fullScreenCover(isPresented: $showsMonthPicker) {
    DPModalOverlay(
        onDismiss: { showsMonthPicker = false; monthPickerCanDismiss = true },
        canDismiss: monthPickerCanDismiss
    ) { availableSize, dismiss in
        DPMonthPickerModal(..., availableHeight: availableSize.height, ...,
                           onDismissabilityChange: { monthPickerCanDismiss = $0 }, dismiss: dismiss)
    }
}
// Present with `withoutPresentationAnimation { showsMonthPicker = true }`.
```

- The modal awaits `onSelect` or `onCurrentMonth` with a spinner in 이번 달, blocks dismissal meanwhile, and then calls `dismiss`.
- Feedback: the year arrows emit `.selection`, and the footer buttons tick through their button styles. The month grid is silent, so the host's committed month change owns the routine haptic. Pass `emitFeedback: false` (or the equivalent) to the host's "go to today" in `onCurrentMonth`, so that one tap gives one haptic.

## B6–B7. Per-screen items (decided 2026-11-29)

### B6. My info
- **Sessions.** Show the current device plus the 5 most recent sessions.
  - Then a "모두 보기 (N)" / "View all (N)" row that pushes a full session list screen.
  - "Sign out all other devices" stays.
- **Session IP.**
  - Show IPv6 in compressed form (`::1`).
  - Show loopback addresses (`::1`, `127.0.0.1`) as "로컬" / "Local".
- **Profile photo menu.** "Use default image" (trash icon) uses the destructive role and style.

### B7. Other
- Todo detail: attachment thumbnails are no longer clipped at the modal's leading edge.
- Notifications:
  - Bulk actions such as mark all read are disabled when there is nothing to act on.
  - The unread indicator looks the same in the list and in the Home dropdown.
- Team calendar: the team name chip at the top leading edge is not interactive, so style it as plain title text rather than a button-like chip.
- Settings and My info: one toggle style everywhere, the app's toggle style.

## Status (2026-11-29)

### Done
- A1 (with A2 folded into rule 4), A3, A4, A5, A6, A7, A8, A9 and B1–B7 are implemented in the iOS app. The full `DutyparkTests` run on the integrated tree passed.
- The Home, Social, Todo, Settings, Support, Notifications, OAuth, Attachments and root `Localizable` catalogs follow the shared copy style in `docs/design/shared-i18n.md`, guarded by `SharedCopyStyleTests`.

### Open
- `Errors.xcstrings` still has 27 copy-style violations. They are deferred to the shared-i18n pilot, which generates that catalog (`docs/design/shared-i18n.md`).
- Some UI-test string constants are stale and still expect the old copy: `NotificationConfirmationVisualUITests` lines 155 and 177, and `SettingsRootConfirmationVisualUITests` line 60. `DutyparkUITests` are opt-in and were not run.
- Mobile web parity (W*) is tracked in `docs/design/mobile-web-parity.md`.
