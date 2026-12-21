# Web CSS layering

Shared component classes in `style.css` live in `@layer components`, so that Tailwind utilities on an element override them as expected. This document holds the diagnosis, the decisions, the rules that follow and how they are guarded.

All of it is in place: the layering landed in `046061b8` and D7 in `d2207492`, both on 2026-12-01. Paths are relative to `frontend/src`.

## Problem (before the change)
- Tailwind v4 puts its own CSS in cascade layers (`theme`, `base`, `components`, `utilities`). Every rule in `style.css` after `@import 'tailwindcss'` was unlayered, and unlayered CSS beats every layer whatever its specificity. Rules built with `@apply` and Vue `<style scoped>` blocks are unlayered too.
- So a utility next to a component class (`.form-label`, `.form-control`, `.card-body`, `.modal-*`, `.duty-header-search-icon`) silently did nothing when both set the same property. `mobile-web-parity.md` accepted this as a rule, and `style.test.ts` guarded only one case: the unlayered `.line-clamp-2` that blocked `max-sm:line-clamp-3`.
- The consequences:
  - About 30 template sites carried utilities that had never rendered. Most were written in the same commit as the class that beats them (`5121fe12` modal refactor, `41144b03` account deletion).
  - 14 `!` utilities existed only to beat a component class (`DutyTypeModal`, `YearMonthPicker`, `OtherDutiesModal`, `AccountDeletionModal`, `SocialAccountConnectionModal`).
  - `.duty-header-search-icon` repeated the template's `sm:hidden` inside its own rule, because the utility could not win.
  - Several custom classes reused Tailwind utility names (`row-7`, `text-dp-text-on-dark-*`, `text-dp-text-on-light`, `bg-dp-overlay-scrim*` and `cursor-pointer`).
  - About 45 global classes were unused.

## Decisions (2026-12-01)

### D1. Architecture
- Shared and page classes in `style.css` go in `@layer components`. `:root` / `.dark`, `body` / `html` and `[v-cloak]` go in `@layer base`.
- Vendor overrides stay unlayered, so they still beat the vendors' own unlayered CSS: SweetAlert2 (`.swal2-*`, `.colored-toast*`), Pickr (`.pcr-*`, `.pickr`), the cropper overrides in `ImageCropModal.vue`, and the sortable classes.
- The phone block stays unlayered and last. It still has to beat utilities on the element, for example `.m-btn-primary` over `bg-dp-accent`, and `.modal-footer-safe` over a footer's padding utility.
- Guard tests keep the structure in place (see Guard tests).

### D2. Keep what renders today
Desktop and phone stay pixel-identical. Utilities that had never rendered were deleted, not restored:
- `text-dp-text-primary` on `.form-label` (labels stay secondary).
- `sm:px-6 sm:py-6` on `.modal-actions` (desktop footers stay 16px).
- `py-10` on the support empty states (they stay `p-4`).
- `rounded-xl` on the `FriendTagSelector` input (it stays `rounded-lg`).
- `mb-0` on the `DutyTypeModal` inline label (the 4px gap stays).
- The `ScheduleForm` input padding (`py-1.5`, `px-2`, `focus:border-transparent`).
- The scoped-noise utilities: `LocaleSwitcher`, `NotificationBell`, `NotificationDropdown`.
- `w-full` in the `panel-class` of the two former bottom-sheet modals (D6).

Utilities that partly render stay. The `text-sm` / `text-xs` on `ScheduleForm` labels, `AppFooter` links and `DutyCalendarContent` bubbles lose only their line-height; their font-size applies.

### D3. Other duties modal height
`OtherDutiesModal` gets back the viewport-relative body height from before the modal refactor, capped at the refactored value: `max-h-[min(580px,calc(90dvh-180px))]`. Measured with 24 friends, the modal's own height cap already shrinks the body on short screens, so this limit never binds and nothing changed on screen.

### D4. Typography
- No `@tailwindcss/typography` dependency.
- The no-op `prose-sm` and `sm:prose-base` tokens are gone from the templates.
- `.prose` has list markers: `disc` for `ul`, `decimal` for `ol`. Before, every `ol`/`li` on `/terms` and `/privacy` computed `list-style-type: none`, because preflight removes markers and `.prose ul, .prose ol` only set margin and padding. This was an intended pixel change on the Terms and Privacy pages, `PolicyModal`, `AiSchedulePolicyModal` and the SSO sign-up terms boxes.
- `.prose a` styles links in rendered policy markdown. Preflight makes links inherit their colour and decoration, and the rendered HTML has no utility classes.
- `.prose .policy-table-scroll` scrolls a wide policy table inside its own box (`ebb2fe0e`).

### D5. Transitions (accepted side effect, no pixel change)
- `.hover-interactive`, `.hover-close-btn` and `.hover-bg-light` set `transition: all 0.15s ease`.
- At about 20 sites the template also has a `transition*` utility. Now the utility wins: same 150ms, narrower property list, Tailwind easing.
- The scoped `.is-dragging .schedule-item` rule stays unlayered and is unaffected.
- Still frames did not change.

### D6. Bottom-sheet modals become centred dialogs
Decided 2026-12-01 from phone mockups (390×844, ko and en, light and dark).
- `AccountDeletionModal` and `SocialAccountConnectionModal` stop being phone bottom sheets. They use the centred card with a 1rem radius that every other modal uses (W2) and that iOS `DPModalOverlay` uses. `!items-end sm:!items-center`, `!rounded-t-2xl` and the other bottom-sheet classes are gone.
- `AccountDeletionModal` footer: one row, `[이전 / Back]` in the phone outline style (A4) and the primary or danger action, with equal widths. Long labels such as "Permanently delete account" wrap between words through the phone-block helper `.modal-actions .m-btn-wrap`, the same way the SweetAlert phone rule does, so nothing clips at 360px.
- `SocialAccountConnectionModal` footer: only the full-width "연결 해제 / Disconnect" action. There is no "닫기 / Close"; the header X dismisses (A1 rule 2, and iOS has no footer here). The SweetAlert confirm after it stays.
- Neither footer has `flex-col-reverse sm:flex-row`, which layering would have turned into stacked footers. `components/member/memberModalLayout.test.ts` guards both modals.

### D7. Interaction states that paint over utilities live in `@layer utilities`
Decided 2026-12-01 after a regression from `046061b8`.
- **What broke.** `046061b8` moved the helper state rules into `@layer components` together with their classes. Utilities outrank that layer, so a `bg-*`, `text-*`, `ring-*` or `cursor-*` utility on the same element beat the helper's `:hover` (or `:focus`, `:disabled`) rule. Before, the unlayered helper won.
  - Example: `.hover-interactive:hover` no longer turned `bg-dp-bg-tertiary` buttons grey on hover.
  - Affected sites included the admin inquiry and report filters, the admin team Close button, the friend search rows, the `TeamView` duty-type cards, and the `ScheduleList` icon and delete buttons.
- **Decision.** Keep the layered architecture. A state rule moves into one `@layer utilities` block, placed just before the vendor marker, when it sets a property that its element's base rules do not set.
  - A base rule is a rule in `@layer components` whose selector names no state.
  - Inside the utilities layer, `.x:hover` (0,2,0) beats `bg-*` (0,1,0) on specificity.
  - It ties with Tailwind's `hover:bg-*` (0,2,0), and wins on source order because the block follows Tailwind's generated utilities. That is the result from before the layering.
- **What is in the block.**
  - The `hover-*` helpers, `.modal-back-btn`, `.month-btn` and `.close-btn` states.
  - The `.btn-primary:disabled` and `.form-control*` focus, invalid-focus, disabled and readonly states.
  - The `.duty-type-btn` hover.
  - The calendar navigation hover, active and focus-visible rules, and the `.this-month-bubble` active and focus-visible rules.
  - `.duty-header-search-icon:focus-visible`, the `.duty-quick-btn` hover filter and `.prose tbody tr:hover`.
- **What stays in `@layer components`.**
  - The helpers' base rules, including their `transition`. D5 stays as decided.
  - State rules that only change properties their own base rules already set, such as the `.btn-*` hover background and the `.form-control[aria-invalid]` border. A utility on the element already beats the base value there, so the state rule cannot lose to a utility that would not also have beaten the base.
- **Pixels.** Only the state behaviour from before the layering came back. One restored state was then dropped on purpose: `FriendSearchModal`'s current page button no longer takes `.hover-bg-light`, because the grey hover hid its white number (`e462f168`).

## Rules
- Shared classes go in `@layer components` in `style.css`. A utility on the same element overrides them, so `max-sm:`, `sm:` and plain utilities work without `!`.
- Interaction state rules (`:hover`, `:active`, `:focus*`, `:disabled`, `[readonly]`, `[disabled]`, `[aria-*]`) that set a property their element's base rules leave to utilities go in the `@layer utilities` block before the vendor marker (D7). That block holds nothing else. Base rules, including transitions, stay in `@layer components`.
- Only vendor overrides and the phone block are unlayered. They sit at the end of `style.css`, in that order, each after a marker comment.
- New phone-only tweaks on a single element use `max-sm:` utilities. Use the phone block only to change a component class or many sites at once.
- Do not name a custom class like a Tailwind utility. Do not add classes that nothing uses.
- Scoped `<style>` blocks stay unlayered and still beat utilities. Do not put a utility on an element for a property its scoped class already sets.
- `FriendCard.vue`'s `!h-11 !w-11` ties with another utility, not a component class. It stays.

## Open follow-ups
None of these is done yet:
- Turn the hard-coded colours into tokens: the shadows on SweetAlert, calendar nav and `duty-quick-btn`, the SweetAlert focus colour, and Kakao/Naver in `@theme`, which repeat the values of `--dp-kakao*` and `--dp-naver*`.
- Replace the `.dark .x` copies with tokens.
- Merge `.form-control` / `-neutral` / `-card` and the `.modal-body-form*` variants.
- Move page-only classes (calendar nav, this-month bubble, friend card, `duty-quick-btn`) into their components.
- Layer `styles/intro.css`.

## Verification
- `npx vitest run src/style.test.ts` and the tests of the touched components, then `npm run type-check`, `npm run build` and `npm test`.
- Headless Playwright against the running `http://localhost:5173`, signed in as the local development account, in light and dark, `ko` and `en`. Use 360, 390, 639, 640 and 1280 wide (639 and 640 are the breakpoint edge), and 390×667 for tall modals. Check hover, focus and disabled states as well as still frames.
- When a change moves rules between layers, compare the full cascade before and after: layer, `!important`, specificity and source order, for every element, in each state, theme and width. Comparing a class's state rules only with utilities under the same pseudo-state is not enough; that is how the D7 regression was missed.
- The conflict analyzer, cascade diff and screenshot scripts used for this change were session tools and are not in the repository.

## Guard tests
They are in `style.test.ts`, read source text and need no extra dependency.

- **G1. Layer structure.**
  - Scans `style.css` with a brace-depth scanner.
  - Every rule with a class selector before the vendor marker must sit inside `@layer base`, `@layer components` or, for D7 state rules, `@layer utilities`.
  - Every unlayered rule between the vendor marker and the phone marker must name a vendor class (`.swal2-`, `.colored-toast`, `.pcr-`, `.pickr`, `.sortable-`).
  - No `@layer` may follow the vendor marker, and the phone block stays last.
- **G2. No custom class reuses a utility name.**
  - Collects the class names defined in `style.css` and `styles/intro.css`.
  - Compiles them with `compile` from `tailwindcss` (a direct dependency), a `loadStylesheet` that reads `tailwindcss/index.css` from `node_modules`, and the `@theme` block from `style.css`.
  - Fails if Tailwind generates a rule for any of them. This catches `row-7`, `cursor-pointer`, `text-dp-text-on-dark-*` and the `line-clamp-2` case.
  - Scoped blocks are out of scope: their `.hidden` in `FileUploader` and `ImageCropModal` only touches plain `class="hidden"` elements.
- **G3. No unused global classes.**
  - Every class defined inside `@layer components` or `@layer utilities` must appear as a whole token in some `src/**/*.{vue,ts}` file other than tests.
  - The prefixes that are built at runtime are allowed: `modal-size-`, `modal-height-`, `modal-overlay-padding-`, `dday-badge-upcoming-`.
- **G4. Interaction state rules (D7).**
  - Compiles `style.css` with the G2 compiler and reads the generated rules, with nesting resolved and each rule's layer recorded.
  - For every state rule in `@layer components`, it takes the subject element: the last compound selector, with the state pseudo-classes and attributes removed.
  - Every property the rule sets must also be set by a non-state `@layer components` rule for the same subject. A shorthand covers its longhands (`border` covers `border-color`), except radius and offset.
  - The `@layer utilities` block must contain only state rules.
- **Not added: a conflict test.** Once global classes are layered, a template utility can only be blocked by a scoped class or by the phone block. G1 keeps that set small. A full conflict test would need `postcss`, `lightningcss` and `@vue/compiler-sfc` as direct dev dependencies, which needs its own approval.
