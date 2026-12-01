# Web CSS layering

Shared component classes in `style.css` move into `@layer components`, so that Tailwind utilities on an element override them as expected. This document holds the diagnosis, the decisions, the work packages and how to verify them.

Paths are relative to `frontend/src`. Line numbers are as of `9783018c`.

## Problem
- Tailwind v4 puts its own CSS in cascade layers (`theme`, `base`, `components`, `utilities`). Every rule in `style.css` after `@import 'tailwindcss'` is unlayered, and unlayered CSS beats every layer whatever its specificity. Rules built with `@apply` and Vue `<style scoped>` blocks are unlayered too.
- So a utility next to a component class (`.form-label`, `.form-control`, `.card-body`, `.modal-*`, `.duty-header-search-icon`) silently does nothing when both set the same property. `mobile-web-parity.md` accepted this as a rule ("Breakpoint and CSS rules"), and `style.test.ts` already guards one case: the unlayered `.line-clamp-2` that blocked `max-sm:line-clamp-3`.
- The consequences:
  - About 30 template sites carry utilities that have never rendered. Most were written in the same commit as the class that beats them (`5121fe12` modal refactor, `41144b03` account deletion).
  - 14 `!` utilities exist only to beat a component class (`DutyTypeModal`, `YearMonthPicker`, `OtherDutiesModal`, `AccountDeletionModal`, `SocialAccountConnectionModal`).
  - `.duty-header-search-icon` repeats the template's `sm:hidden` inside its own rule, because the utility cannot win.
  - Several custom classes reuse Tailwind utility names (`row-7`, `text-dp-text-on-dark-*`, `text-dp-text-on-light`, `bg-dp-overlay-scrim*`, and `cursor-pointer`, which WP0 removes).
  - About 45 global classes are unused.
- The full audit (conflict tables, unused classes, hard-coded colours) is in the analyzer output described under Verification.

## Decisions (2026-12-01)

### D1. Architecture
- Shared and page classes in `style.css` move into `@layer components`.
- Vendor overrides stay unlayered, so they still beat the vendors' own unlayered CSS: SweetAlert2 (`.swal2-*`, `.colored-toast*`), Pickr (`.pcr-*`, `.pickr`), the cropper overrides in `ImageCropModal.vue`, and the sortable classes.
- The phone block stays unlayered and last. It still has to beat utilities on the element, for example `.m-btn-primary` over `bg-dp-accent`.
- Guard tests from the audit's option (b) keep the structure in place (see Guard tests).

### D2. Keep what renders today
Desktop and phone stay pixel-identical. Utilities that have never rendered are deleted, not restored:
- `text-dp-text-primary` on `.form-label` (labels stay secondary).
- `sm:px-6 sm:py-6` on `.modal-actions` (desktop footers stay 16px).
- `py-10` on the support empty states (they stay `p-4`).
- `rounded-xl` on the `FriendTagSelector` input (it stays `rounded-lg`).
- `mb-0` on the `DutyTypeModal` inline label (the 4px gap stays).
- The `ScheduleForm` input padding (`py-1.5`, `px-2`, `focus:border-transparent`).
- The scoped-noise utilities: `LocaleSwitcher`, `NotificationBell`, `NotificationDropdown`.
- `w-full` in the `panel-class` of the two bottom-sheet modals.

Keep any utility that partly renders. The `text-sm` / `text-xs` on `ScheduleForm` labels, `AppFooter` links and `DutyCalendarContent` bubbles lose only their line-height; their font-size applies.

### D3. Other duties modal height
`OtherDutiesModal` gets back the viewport-relative body height from before the modal refactor, capped at today's value: `max-h-[min(580px,calc(90dvh-180px))]`. Tall screens are unchanged; short screens shrink the body instead of overflowing. This is one of the two intended pixel changes.

### D4. Typography
- No `@tailwindcss/typography` dependency.
- Drop the no-op `prose-sm` and `sm:prose-base` tokens from the templates.
- Give `.prose` list markers. Verified 2026-12-01 in headless Chromium on `/terms` (19 lists, 70 items) and `/privacy` (8 lists, 44 items): every `ol`/`li` computes `list-style-type: none`, because preflight removes markers and `.prose ul, .prose ol` only sets margin and padding.
- Add `.prose ul { list-style: disc }` and `.prose ol { list-style: decimal }`. This is the second intended pixel change: the Terms and Privacy pages, `PolicyModal`, `AiSchedulePolicyModal` and the SSO sign-up terms boxes.
- WP0 adds `.prose a`.

### D5. Transitions (accepted side effect, no pixel change)
- `.hover-interactive`, `.hover-close-btn` and `.hover-bg-light` set `transition: all 0.15s ease`.
- At 20 sites the template also has a `transition*` utility. After WP3 the utility wins: same 150ms, narrower property list, Tailwind easing.
- The scoped `.schedule-item` rule stays unlayered and is unaffected.
- Still frames do not change.
- If this is unwanted, the WP1 owners delete those utilities instead. The analyzer lists the sites.

### D6. Bottom-sheet modals become centred dialogs
Decided 2026-12-01 from phone mockups (390×844, ko and en, light and dark).
- `AccountDeletionModal` and `SocialAccountConnectionModal` stop being phone bottom sheets. They use the centred card with a 1rem radius that every other modal uses (W2) and that iOS `DPModalOverlay` uses. Remove `!items-end sm:!items-center`, `!rounded-t-2xl` and the other bottom-sheet classes.
- `AccountDeletionModal` footer: one row, `[이전 / Back]` in the phone outline style (A4) and the primary or danger action, with equal widths. Today the English final step clips "Permanently delete account" past the panel edge. Long labels wrap between words, the same way the SweetAlert phone rule does, so nothing clips at 360px.
- `SocialAccountConnectionModal` footer: only the full-width "연결 해제 / Disconnect" action. Drop "닫기 / Close"; the header X dismisses (A1 rule 2, and iOS has no footer here). The SweetAlert confirm after it stays.
- Delete the template's `flex-col-reverse sm:flex-row` on both footers, so layering cannot turn them into stacked footers.

### D7. Interaction states that paint over utilities live in `@layer utilities`
Decided 2026-12-01 after a regression from `046061b8` (WP3).
- **What broke.** WP3 moved the helper state rules into `@layer components` together with their classes. Utilities outrank that layer, so a `bg-*`, `text-*`, `ring-*` or `cursor-*` utility on the same element now beat the helper's `:hover` (or `:focus`, `:disabled`) rule. Before WP3 the unlayered helper won.
  - Example: `.hover-interactive:hover` no longer turned `bg-dp-bg-tertiary` buttons grey on hover.
  - Affected sites included the admin inquiry and report filters, the admin team Close button, the friend search rows, the `TeamView` duty-type cards, and the `ScheduleList` icon and delete buttons.
- **Decision.** Keep the layered architecture. A state rule moves into one `@layer utilities` block, placed just before the vendor marker, when it sets a property that its element's base rules do not set.
  - A base rule is a rule in `@layer components` whose selector names no state.
  - Inside the utilities layer, `.x:hover` (0,2,0) beats `bg-*` (0,1,0) on specificity.
  - It ties with Tailwind's `hover:bg-*` (0,2,0), and wins on source order because the block follows Tailwind's generated utilities. That is the pre-WP3 result.
- **What moves.**
  - The `hover-*` helpers, `.modal-back-btn`, `.month-btn` and `.close-btn` states.
  - The `.btn-primary:disabled` and `.form-control*` focus, invalid-focus, disabled and readonly states.
  - The `.duty-type-btn` hover.
  - The calendar navigation hover, active and focus-visible rules, and the `.this-month-bubble` active and focus-visible rules.
  - `.duty-header-search-icon:focus-visible`, the `.duty-quick-btn` hover filter and `.prose tbody tr:hover`.
- **What stays in `@layer components`.**
  - The helpers' base rules, including their `transition`. D5 stays as decided.
  - State rules that only change properties their own base rules already set, such as the `.btn-*` hover background and the `.form-control[aria-invalid]` border. A utility on the element already beats the base value there, so the state rule cannot lose to a utility that would not also have beaten the base.
- **Pixels.** Only the pre-WP3 state behaviour comes back. Two of the restored states:
  - `FriendSearchModal`'s current page button (`bg-dp-accent` plus `.hover-bg-light`) again turns grey on hover, as it did before WP3. Whether it should is a separate UX question, and the rule does not special-case it.
  - `EmptyState`'s action button gets `cursor: not-allowed` from `.btn-primary:disabled` again. It has no disabled binding, so this cannot render today.

## Rules after this change
- Shared classes go in `@layer components` in `style.css`. A utility on the same element overrides them, so `max-sm:`, `sm:` and plain utilities work without `!`.
- Interaction state rules (`:hover`, `:active`, `:focus*`, `:disabled`, `[readonly]`, `[disabled]`, `[aria-*]`) that set a property their element's base rules leave to utilities go in the `@layer utilities` block before the vendor marker (D7). That block holds nothing else. Base rules, including transitions, stay in `@layer components`.
- Only vendor overrides and the phone block are unlayered. They sit at the end of `style.css`, in that order, each after a marker comment.
- New phone-only tweaks on a single element use `max-sm:` utilities. Use the phone block only to change a component class or many sites at once.
- Do not name a custom class like a Tailwind utility. Do not add classes that nothing uses.
- Scoped `<style>` blocks stay unlayered and still beat utilities. Do not put a utility on an element for a property its scoped class already sets.
- Once WP3 lands, this replaces the "Component classes … are unlayered" rule in `mobile-web-parity.md`.

## Work packages
Concurrent work packages never edit the same file. `style.css` and `style.test.ts` have one owner at a time: WP0, then WP2, then WP3.

| WP | Owns | Work | Depends on | Pixels |
|---|---|---|---|---|
| WP0 | `style.css`, `style.test.ts` | **Done:** delete the unlayered `a` / `a:hover` rules (preflight already sets `color: inherit; text-decoration: inherit` in `@layer base`), remove the unlayered `.cursor-pointer`, add `.prose a`, guard the three in `style.test.ts` | – | links that relied on the forced `inherit` now show their utility colour |
| WP1a | `views/member/MemberView.vue`, `views/team/TeamView.vue`, `components/member/CalendarVisibilityCard.vue`, `components/member/DutyPatternCard.vue` | Delete `text-dp-text-primary` on `.form-label` (MemberView 1157, 1173, 1189, 1243, 1304; TeamView 982, 1004, 1018, 1029). Delete `sm:px-6 sm:py-6` on `.modal-actions` (MemberView 1206, 1264, 1317; CalendarVisibilityCard 272; DutyPatternCard 394) | – | none |
| WP1b | `components/duty/ScheduleForm.vue`, `OtherDutiesModal.vue`, `SearchResultModal.vue`, `TodoDetailModal.vue`, `components/team/DutyTypeModal.vue`, `components/common/FriendTagSelector.vue` | Delete `py-1.5`, `px-2` and `focus:border-transparent` on the `.form-control` inputs (ScheduleForm 194, 234, 274, 307; keep the label `text-sm`). Delete `max-h-[calc(90dvh-180px)] sm:max-h-[calc(90vh-180px)]` (OtherDutiesModal 138; D3 comes back in WP4). Delete `px-3 sm:px-4` beside `.modal-actions` (SearchResultModal 170). Delete `p-3` / `sm:p-4` beside `.modal-actions-compact` (TodoDetailModal 617). Delete `mb-0` (DutyTypeModal 399) and `rounded-xl` (FriendTagSelector 181) | – | none |
| WP1c | `views/support/MyInquiryList.vue`, `MyReportList.vue`, `components/layout/LocaleSwitcher.vue`, `components/common/NotificationBell.vue`, `NotificationDropdown.vue` | Delete `py-10` beside `.card-body` (MyInquiryList 78, MyReportList 122), `w-[18rem] sm:w-80` (LocaleSwitcher 126), the badge `text-xs` (NotificationBell 86) and `shadow-lg` (NotificationDropdown 109) | – | none |
| WP1d | `components/member/AccountDeletionModal.vue`, `SocialAccountConnectionModal.vue` (`panel-class` only) | Delete `w-full` from `panel-class`; once layered it would compete with `.modal-container`'s width. Leave the footer classes and the `!` utilities alone (D6) | – | none |
| WP1e | `components/common/AiSchedulePolicyModal.vue`, `PolicyModal.vue`, `views/auth/SsoSignupView.vue`, `views/policy/TermsView.vue`, `PrivacyView.vue` | Delete the `prose-sm` and `sm:prose-base` tokens (D4) | – | none |
| WP2 | `style.css`, `style.test.ts` | Delete the unused classes and the custom classes that reuse utility names (first check `text-dp-text-on-dark-muted` against the Tailwind value, since `ImageViewer` uses it). Add `.prose` list markers (D4) | WP0 | `.prose` lists only |
| WP3 | `style.css`, `style.test.ts` | **Done:** wrap the component and page sections in `@layer components`. Move the vendor rules (including `.sortable-*`) to a marked unlayered vendor section before the phone block. Remove the duplicate `≥640px` hide from `.duty-header-search-icon`, since `sm:hidden` now wins. Add guards G1–G3. Also: `:root`/`.dark`, `body`/`html` and `[v-cloak]` went into `@layer base`; `.modal-footer-safe` moved into the phone block so the safe-area inset still beats footer padding utilities; the dead `px-3` on the `ScheduleForm` counter input was deleted (D2). `rounded-full` beside `.hover-close-btn` (28 sites) now wins, but both are a full circle, so it was left | WP1a–e, WP2, **D6 decided and applied** | none (D5 aside) |
| WP4 | `components/team/DutyTypeModal.vue`, `components/common/YearMonthPicker.vue`, `components/duty/OtherDutiesModal.vue` | **Done:** turn the `!` workarounds into plain utilities: `!flex … !text-xs` and `!space-y-3` (DutyTypeModal), `!space-y-0` (YearMonthPicker, OtherDutiesModal). Add `max-h-[min(580px,calc(90dvh-180px))]` to OtherDutiesModal (D3). Measured with 24 friends: the modal's own height cap already shrinks the body on short screens, so D3 never binds and nothing changes on screen | WP3 (the WP1b owner, or after it) | OtherDuties body on short screens |
| WP-D6 | `components/member/AccountDeletionModal.vue`, `SocialAccountConnectionModal.vue` | **Done:** apply D6: centred dialog, footers as decided, remove the bottom-sheet `!` utilities and `flex-col-reverse sm:flex-row`. A phone-block helper `.modal-actions .m-btn-wrap` lets the equal-width labels wrap between words | WP1d; lands **before** WP3 | per D6 |

- WP1a–e can run in parallel with each other and with WP2.
- WP3 is blocked until WP-D6 lands. Once the class is layered, the `flex-col-reverse` written on those two footers would start to render and silently stack them.
- `FriendCard.vue`'s `!h-11 !w-11` ties with another utility, not a component class. It stays.

**Follow-ups, not in this pass:**
- Turn the hard-coded colours into tokens: the shadows on SweetAlert, calendar nav and `duty-quick-btn`, the SweetAlert focus colour, and Kakao/Naver in `@theme`.
- Replace the `.dark .x` copies with tokens.
- Merge `.form-control` / `-neutral` / `-card` and the `.modal-body-form*` variants.
- Move page-only classes (calendar nav, this-month bubble, friend card, `duty-quick-btn`, `dashboard-panel-header`) into their components.
- Layer `styles/intro.css`.

## Verification

### Conflict analyzer
- The audit's analyzer is in `/private/tmp/claude-501/-Users-shane-Documents-GitHub-dutypark/6f763cf0-06f6-498a-b1bf-79c22836b6b5/scratchpad/audit/`. It lives in a session scratchpad that can be cleared, so the WP3 owner copies the folder somewhere stable first.
- It compiles `style.css` with Tailwind and scans every template and TS class string. For each element it lists the properties where a global or scoped class and a utility both set a value. It covers shorthands, breakpoints, pseudo-states, dark mode, `!` and dynamic `:class`. Rules inside a non-utility layer are skipped, so after WP3 it reports only unlayered (scoped, vendor, phone) conflicts.
- **Known gap.** The analyzer compares a class's pseudo-state rules only with utilities under the same pseudo-state. It never compared a component `:hover` rule with a plain `bg-*` on the same element, and it skipped layered rules. That is why the WP3 gate missed the D7 regression.
- `cascade.mjs` in the same folder closes the gap. It resolves the full cascade (layer, `!important`, specificity, source order) for every element, in each state, theme and width, and diffs two compiled stylesheets: `node cascade.mjs flat.a.css flat.b.css out.json`. Use it whenever a change moves rules between layers.
- It loads `@tailwindcss/node`, `@tailwindcss/oxide`, `lightningcss`, `postcss` and `@vue/compiler-sfc` from `frontend/node_modules`. These are transitive dependencies, which is why it is a manual tool and not a test.
- Run it from that folder:
  ```sh
  cp /Users/shane/Documents/GitHub/dutypark/frontend/src/style.css style.head.css   # analyze.mjs reads style.head.css for line numbers
  node build.mjs style.head.css compiled.head.css
  node flatten.mjs compiled.head.css flat.css
  node analyze.mjs                                    # writes results.json
  node summary.mjs                                    # summary; report.mjs prints one class
  ```
- **Gate before WP3.** Run it on the tree with WP1a–e, WP2 and the D6 footer change applied. Every row where a global `style.css` class wins with a different value, at all widths, must be gone. Allowed rows:
  - `.duty-header-search-icon` against `sm:hidden` (same result).
  - The 20 `transition` rows (D5).

  Scoped-class rows are unaffected by layering and may stay: `AdminNavTiles` active tile, `MoreView` hover pill, the unread notification title, `ScheduleList` dragging, `FriendTagSelector--flat`, and the line-height-only `text-*` rows.
- **After WP3.** The output must equal the gate's scoped, phone-only and vendor rows. Nothing new may appear.

### Computed-style diff
- Add a `--styles` mode to the screenshot harness (`scratchpad/css-shots/capture.js`, same folder as above; copy it with the analyzer).
- For every shot, dump each visible element's computed style to JSON, keyed by its DOM path: `display`, box model, `gap`, `flex-*`, `width`, `max-height`, radius, colours, `box-shadow`, `list-style-type`, `transition-*`.
- Capture before WP1 and after each work package, and diff.
- Expected differences only:
  - `list-style-type` under `.prose` (WP2);
  - `transition-*` at the D5 sites (WP3);
  - the `OtherDutiesModal` body `max-height` on short viewports (WP4);
  - whatever D6 decides.

### Screenshots
- `capture.js` already covers A1–A10 (links, cursor, deletion, policy, login) and B1–B7 (member, team, schedule, duty type, support, other duties, search). The B shots are light theme only, at 1280 desktop and 390 phone.
- `diff.js` diffs two capture folders.
- Add:
  - **Themes:** dark for every B shot.
  - **Widths:** 360, 639 and 640 (the breakpoint edge) besides 390 and 1280. Use a short 390×667 phone for `OtherDutiesModal` and tall modals.
  - **Hover and focus:**
    - `.form-control` focus ring and `[aria-invalid]` border;
    - `.hover-close-btn`, `.modal-back-btn`, `.hover-lift`, `.hover-interactive`, `.btn-outline`, `.month-btn`;
    - calendar month arrows and capsule;
    - `.dashboard-panel-header` underline, `.friend-card` hover and active.
  - **Modals:**
    - `DayDetailModal` read-only, create, and the nested schedule editor;
    - `DDayDetailModal`, `DDayModal`;
    - `TodoDetailModal` (`.modal-actions-compact`);
    - `YearMonthPicker`, `HelpModal`, `ImageCropModal`;
    - team manage modals and `DutyTypeModal`;
    - `SearchResultModal` with paging;
    - `CalendarVisibilityCard`, `DutyPatternCard`;
    - both bottom-sheet modals;
    - a SweetAlert confirm (W1) and a toast;
    - the Pickr colour picker.
  - **Pages:**
    - Duty month header with the search icon at 639 and 640;
    - Friends with cards and the sorting state;
    - Dashboard, More, notification list with an unread item, admin nav tiles;
    - Todo board, including drag state if it can be captured;
    - Intro;
    - empty support lists;
    - Terms and Privacy (D4).
- Capture every shot in `ko` and `en`.
- Expected pixel differences are the same as in the computed-style diff.

### Commands and browser
- Per work package: `npx vitest run src/style.test.ts` and the tests of the touched components.
- Integration: `npm run type-check`, `npm run build`, `npm test`.
- Browser: headless Playwright against the running `http://localhost:5173`, signed in as the local development account, in light and dark, `ko` and `en`, at the widths above.

## Guard tests
Add these to `style.test.ts` in WP3. They read source text like the existing tests and need no new dependency.

- **G1. Layer structure.**
  - Scan `style.css` with a brace-depth scanner (extend the existing `declarationsFor` helpers).
  - Every rule with a class selector before the vendor marker must sit inside `@layer base`, `@layer components` or, for D7 state rules, `@layer utilities`.
  - Every unlayered rule between the vendor marker and the phone marker must name a vendor class (`.swal2-`, `.colored-toast`, `.pcr-`, `.pickr`, `.sortable-`).
  - The existing "phone block is last, no `@layer` after its marker" test stays.
- **G2. No custom class reuses a utility name.**
  - Collect the class names defined in `style.css` and `styles/intro.css`.
  - Compile them with `compile` from `tailwindcss` (a direct dependency): pass a `loadStylesheet` that reads `tailwindcss/index.css` from `node_modules`, and the `@theme` block from `style.css`, then call `build(names)`.
  - Fail if Tailwind generates a rule for any of them. This catches `row-7`, `cursor-pointer`, `text-dp-text-on-dark-*` and the `line-clamp-2` case.
  - Scoped blocks are out of scope: their `.hidden` in `FileUploader` and `ImageCropModal` only touches plain `class="hidden"` elements.
- **G3. No unused global classes.**
  - Every class defined inside `@layer components` or `@layer utilities` must appear as a whole token in some `src/**/*.{vue,ts}` file other than tests.
  - Allow the prefixes that are built at runtime: `modal-size-`, `modal-height-`, `modal-overlay-padding-`, `dday-badge-upcoming-`.
- **G4. Interaction state rules (D7).** Added 2026-12-01 with D7.
  - Compile `style.css` with the G2 compiler and read the generated rules, with nesting resolved and each rule's layer recorded.
  - For every state rule in `@layer components`, take its subject element: the last compound selector, with the state pseudo-classes and attributes removed.
  - Every property the rule sets must also be set by a non-state `@layer components` rule for the same subject. A shorthand covers its longhands (`border` covers `border-color`), except radius and offset.
  - The `@layer utilities` block must contain only state rules.
- **Not added: a conflict test.** Once global classes are layered, a template utility can only be blocked by a scoped class or by the phone block. G1 keeps that set small, and the analyzer above checks it when a work package needs it. Running the analyzer in CI would mean adding `postcss`, `lightningcss` and `@vue/compiler-sfc` as direct dev dependencies. That needs its own approval and is not part of this plan.
