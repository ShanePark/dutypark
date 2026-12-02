# To-do detail redesign: design and implementation plan

This is the source of truth for the redesigned to-do detail view and for assignee changes made from it. It records the product decisions, the API contract, the copy, and the work packages for the backend, web and iOS.

Where this document and `docs/design/todo-assignees.md` disagree, this document wins. It supersedes these decisions there:
- **D5** (only the owner assigns);
- **D11** (read-only detail);
- the detail-view parts of **D7** and **D10**.

Everything else in that document still applies: the data model, the form flow (D9), cards, notification types, and the repeat suppression.

If the code has changed since this was written, follow the intent and the named anchors (functions, keys, test names), not the line numbers.

- Written 2026-12-02 against `dev` at `52cae2ab`.
- Visual reference: the Claude Design canvas "할 일 상세 화면 재설계" (https://claude.ai/artifact/N7seX5UGFhWipBBt1jv3L9). Use the boards marked "채택" and every board in rows 3 and 4. Boards B and C were rejected.

---

## 0. How to use this document

1. Read §1–§4 first: decisions, API contract, notifications and copy. They are binding.
2. Each work package (WP) has a single owner and an exclusive set of files. Do not edit files owned by another WP.
3. Follow RED → GREEN → REFACTOR. Each WP lists the failing tests to write first.
4. Do not invent behavior that is not here. If something is genuinely undecided, stop and ask the user.

---

## 1. Product decisions (binding)

| # | Topic | Decision |
|---|---|---|
| R1 | Model | A to-do is an issue. The detail view shows **everyone involved** and, among them, **who is responsible**. |
| R2 | Desktop layout | Issue-style, two columns (canvas "A · 이슈형 2단 — 데스크톱").<br>**Header:** the title, then one muted line, `{author} · {date time} 작성` (§4.1), then the close button. No author row, no author chip, no "태그된 할 일" text.<br>**Left column:** the content with its existing copy button, then the attachments (heading `첨부 {count}`, 2-column grid).<br>**Right column** (fixed width, secondary background, left border), top to bottom:<br>• 상태: the existing status picker or badge.<br>• 마감일: the due date, when there is one.<br>• 담당자: the heading with a **변경** text button, then one avatar + name row per assignee.<br>• 참여자: the heading with the count, then one avatar + name row per participant.<br>**Footer:** the actions (R8). |
| R3 | Phone layout | The same content in one column (canvas "A · 이슈형 2단 — 휴대폰"). Under the header comes a **label-left property table** with rows 상태, 마감일, 담당자 and 참여자, then the content and the attachments. This applies to responsive web below the modal's existing two-column breakpoint, and to iOS. |
| R4 | People groups | **담당자** lists only the assignees, in `assignees` order. The viewer reads **나 / Me**.<br>**참여자** lists the author first, then every tagged member in tag order, the viewer included. Each person appears once. The author carries a small neutral **작성 / Author** pill. Assignees stay in 참여자; there is no assigned mark in that list on desktop.<br>All people are plain: no check badge and no accent tone (as D10). Cards are unchanged. |
| R5 | Phone participants | The 참여자 row collapses into:<br>• an overlapping avatar stack (at most 4 avatars);<br>• the summary `{first} 외 {n}명` / `{first} and {n} others`, where `{first}` is the author's name;<br>• a chevron.<br>The whole row is one button. It opens a **participants sheet** titled `참여자 {count}`, which lists every participant with an avatar and name, plus the **작성** pill and a **담당 / Assigned** pill. With only the author, the summary is just the name. |
| R6 | Who changes assignees | **Every participant** (the owner and every tagged member) can change assignees from the detail view, through **변경 / Change**. This reverses D5 and D11. The owner's create and edit forms keep working exactly as today (D9). |
| R7 | Picker | **Revised 2026-12-02: in-place editing, no popover or sheet.** Nothing opens on top of the detail modal. **변경** (or **+ 담당자 지정**, R9) switches the 담당자 section into edit mode in place:<br>• The assignee rows are replaced by a checklist of all participants, in R4 order. Each row shows the avatar, the name, the **작성** pill on the author, and a checkbox. The current assignees are pre-checked.<br>• Under the checklist is a row with `{count}명 선택` / `{count} selected`, then 취소 and 완료.<br>• **Desktop web:** the checklist sits in the right column, in place of the assignee rows. The heading's 변경 button is hidden while editing.<br>• **Phone web and iOS:** the 담당자 row of the property table expands in place, and the checklist spans the full table width under the label.<br>• While editing, the 참여자 section (desktop) or the collapsed 참여자 row (phone, iOS) is hidden, because the checklist already lists every participant.<br>Toggling only changes local state. **완료 saves the whole list in one request** (§3). 완료 with an unchanged selection leaves edit mode without a request. 취소, Escape (web), and closing the modal discard the edit. While saving, the checkboxes and buttons are disabled. On failure, edit mode stays with the selection kept, and the error shows (§4.1). On success, edit mode ends and the detail updates from the response. Unchecking everyone is allowed. On web, entering edit mode moves focus to the first checkbox, and leaving it returns focus to 변경 or + 담당자 지정. Escape while editing cancels the edit; it does not close the modal. |
| R8 | Footer | The footer holds only actions. The status control moves out of the footer into the side column (R2) or the property table (R3), so status shows once.<br>**Tagged viewer:** the existing report menu where it exists today, and **참여 취소 / Leave to-do** in warning style: danger text, danger-tinted background and border, and the dark theme uses the same danger tokens as Delete. The ⋯ "more" button on the canvas is **not** added: the content keeps its own copy button.<br>**Owner:** 수정 and 삭제, as today. |
| R9 | No assignees | 담당자 shows only a **+ 담당자 지정 / + Assign** button (accent, dashed border, accent background). It enters the same in-place edit mode (R7). There is no "없음" text and no separate 변경 button. |
| R10 | Rename | "태그된 친구" becomes **참여자 / Participants** in the detail view and in the create and edit forms on both web and iOS. On web that is the form field label "친구 태그". The form hint becomes `참여자를 추가하면 담당자로 지정할 수 있습니다.` / `Add participants to assign them.`. Notification copy is unchanged. |
| R11 | Leave copy | The tagged viewer's button is **참여 취소 / Leave to-do**. Its confirmation, success and failure copy follows the same wording (§4.1), on web (both the calendar and the board) and iOS. The schedule untag copy, which shares some entries today, is unchanged. |
| R12 | Notifications | When a participant changes assignees, **only people who were newly made assignees** get `TODO_ASSIGNED`, with the actor as sender. The actor never notifies themself. The 10-minute repeat suppression is unchanged. Nobody is notified when they are unassigned, and the author is not told about others' changes. **This now includes the owner:** when a tagged member assigns the owner, the owner gets `TODO_ASSIGNED`. Today `applyAssignees` never notifies the owner, because only the owner could act. |
| R13 | iOS copy button | iOS keeps its text selection and adds no copy button. (Web keeps its existing `CopyTextButton`.) |

### Implementation-level decisions (binding)

| # | Topic | Decision | Reason |
|---|---|---|---|
| Q1 | Endpoint shape | A new `PUT /api/todos/{id}/assignees` replaces the whole assignee list (§3). It is not the per-member endpoint that D11 removed (`/{id}/assignees/{memberId}`), which stays gone. | One request per 완료. A replace-all body avoids partial states. |
| Q2 | Assignee source | Assignees must already be participants. This endpoint never adds or removes tags. | Matches the picker (R7), which only offers participants. |
| Q3 | Error statuses | A caller who is neither the owner nor tagged gets 400 `Todo assignment is not allowed` (`IllegalArgumentException`, the same style as `verifyStatusChangePermission`). An id that is not a participant gets 400 `todo.assignee.notParticipant` (the existing key and copy), and nothing is saved. | Follows the existing todo conventions. The error copy already exists. |
| Q4 | Response | 200 with the caller's `TodoResponse`. | Web `applyTodoUpdate` and iOS `performMutation` can patch it in without refetching (as P1 did). |
| Q5 | Locking | The handler loads the todo with `findTodoForTagUpdate` (`findByIdForUpdate`). | It is concurrent with tag edits and leave, like `editTodo`. |
| Q6 | Offline (iOS) | The picker needs the network. Offline, 완료 fails with the existing offline error, and the selection is kept. | Same as P8 in the assignee plan. |

---

## 2. Data model

No migration. Use `todos.owner_assigned` and `todo_tags.assigned` as they are.

---

## 3. API contract

### 3.1 `PUT /api/todos/{id}/assignees`

Request body (`TodoAssigneesRequest`, new, in `todo/domain/dto/`):

```json
{ "assigneeIds": [12, 34] }
```

- `assigneeIds: List<Long>` is required and may be empty. Duplicates are ignored.

Rules:
1. The caller must be the owner or a tagged member. Otherwise 400 `Todo assignment is not allowed`, and an audit log line in the style of the status-change denial.
2. Every id must be a participant: the owner, or a member with a tag row. Otherwise 400 `todo.assignee.notParticipant`, and nothing changes.
3. Assignees are set **exactly** to the list: `ownerAssigned = ownerId ∈ list`, and each tag gets `assigned = member ∈ list`. No tag row is added or removed, and positions and tag order are untouched.
4. The existing audit events `todo.assigned` and `todo.unassigned` are written per change.
5. Notifications follow R12 (§3.2).

Response: 200, `TodoResponse` for the caller.

### 3.2 Notifications

In `TodoService.applyAssignees`, the owner branch also publishes `TodoAssignedEvent` when the owner was not assigned before, is assigned now, and is not the actor. The tag branch is unchanged. Nothing else changes: the type, the payload, the listener, the APNs mapping and the suppression all stay.

The create and edit forms are unaffected, because their actor is always the owner.

### 3.3 REST Docs

Add a `todos/assignees` snippet and an `index.adoc` section next to the tag sections ("Replace assignees").

---

## 4. Copy

All strings live in `shared/i18n/messages/*.json`, following `shared/i18n/README.md` and the style in `docs/design/shared-i18n.md`. The entry keys below are suggestions; reuse existing entries where marked. Where web and iOS show the same text, use one entry with both web paths and an iOS key.

### 4.1 Strings

| Use | ko | en | Notes |
|---|---|---|---|
| Header author line | `{name} · {dateTime} 작성` | `Created by {name} · {dateTime}` | `{name}` is `나` / `you` for the viewer's own to-do. |
| Author name for the viewer | `나` | `you` | A lowercase variant inside the sentence. Reuse only if an entry with this exact value exists. |
| Status label | `상태` | `Status` | Reuse an existing entry if one matches. |
| Due label | `마감일` | `Due` | Reuse the existing due-date label if it matches. |
| Assignees label | `담당자` | `Assignees` | Existing `duty.todo.fields.assignees` / `Todo/todo.field.assignees`. |
| Participants label | `참여자` | `Participants` | Changes the value of the existing entry `duty.todo.labels.taggedFriends`, which iOS `Todo/todo.field.tags` uses in the detail and form. Also add the web form path that replaces `duty.todo.fields.friendTag`. |
| Participants heading with count | `참여자 {count}` | `Participants {count}` | Desktop column and phone sheet title. |
| Phone summary | `{name} 외 {count}명` | `{name} and {count} other \| {name} and {count} others` | Plural (README §plural). `{count}` ≥ 1. |
| Author pill | `작성` | `Author` | |
| Assigned pill (phone sheet) | `담당` | `Assigned` | |
| Change button | `변경` | `Change` | |
| Empty assign button | `담당자 지정` | `Assign` | The `+` is an icon, not text. |
| Picker title | `담당자 지정` | `Choose assignees` | The same entry as above if the same ko value fits; en differs, so this is a separate entry. |
| Picker hint | `참여자 중에서 고릅니다` | `Choose from participants` | |
| Picker count (desktop footer) | `{count}명 선택` | `{count} selected` | |
| Picker done (phone) | `완료 · {count}명` | `Done · {count}` | |
| Picker done (desktop) / cancel | `완료` / `취소` | `Done` / `Cancel` | Reuse common entries. |
| Picker save failure | `담당자를 바꾸지 못했습니다.` | `Couldn't change assignees.` | Web toast; iOS error key in `Todo`. |
| Form hint | `참여자를 추가하면 담당자로 지정할 수 있습니다.` | `Add participants to assign them.` | Changes the value of `duty.todo.labels.assigneeTagHint` / `Todo/todo.field.assigneeTagHint`. |
| Leave button | `참여 취소` | `Leave to-do` | Replaces web `duty.todo.actions.removeTag` and iOS `Todo/todo.action.leaveTag`. |
| Leave confirm title | `참여를 취소할까요?` | `Leave this to-do?` | Web calendar and board, and iOS `Todo/todo.confirm.leaveTitle`. **Split** the iOS key off the shared `duty.untagConfirm.title` entry; schedules keep theirs. |
| Leave confirm message | `"{title}" 할 일이 내 목록에서 사라지고, 담당자였다면 담당도 해제됩니다.` | `"{title}" will leave your list, and you'll be unassigned if you were an assignee.` | Web. iOS `Todo/todo.confirm.leaveMessage` uses the same text without the title: `이 할 일이 내 목록에서 사라지고, 담당자였다면 담당도 해제됩니다.` / `This to-do will leave your list, and you'll be unassigned if you were an assignee.` |
| Leave confirm action | `참여 취소` | `Leave` | A new todo-only entry; web DutyView stops using the shared `duty.untagConfirm.action`. |
| Leave success | `참여를 취소했습니다.` | `You left the to-do.` | Web calendar and board toasts. |
| Leave failure | `참여를 취소하지 못했습니다.` | `Couldn't leave the to-do.` | Web toasts and iOS `Todo/todo.error.leaveTag`. |

### 4.2 Remove when unused

Delete these entries once no source references them. The integration step owns this.
- `duty.todo.labels.taggedTodo`.
- `duty.todo.labels.owner` and `Todo/todo.field.owner`, if the author row was their only use.
- `duty.todo.fields.friendTag`, if replaced by a path on the participants entry.
- The old leave entries that the new ones replace (the `todoBoard.messages.untag*`, `duty.todo.messages.untag*` and `todoBoard.actions.untag` values), unless an entry is still referenced. Keep `duty.untagConfirm.*` and every schedule entry.

---

## 5. Work packages

| WP | Owner of | Depends on |
|---|---|---|
| WP-S Strings | `shared/i18n/messages/*.json`, `shared/i18n/catalogs.json`, generated `frontend/src/i18n/messages/{ko,en}.ts` and `ios/**/*.xcstrings` | — |
| WP-B Backend | `src/main/kotlin/.../todo/**`, `src/test/kotlin/.../todo/**`, `src/docs/asciidoc/index.adoc` | — |
| WP-W Web | `frontend/src/**` except the generated i18n files | WP-S (keys); the contract in §3 |
| WP-I iOS | `ios/Dutypark/**`, `ios/DutyparkTests/**` except `.xcstrings` | WP-S (keys); the contract in §3 |

WP-S and WP-B start in parallel. WP-W and WP-I start in parallel once WP-S has committed its keys. Their unit tests do not need the backend.

### 5.1 WP-S: Strings

1. Add and change the entries in §4.1, with exact ko and en values, web paths and iOS `Table/key` names. Split shared entries where §4.1 says so.
2. Do **not** delete anything yet (§4.2): the old keys are still referenced.
3. Run `npm run i18n` and `npm run i18n:check` in `frontend/`.
4. Hand WP-W and WP-I the final key list (web paths and iOS keys).

### 5.2 WP-B: Backend

**RED** (in `TodoServiceTest` and `TodoControllerTest`):
- The owner replaces assignees with a tagged member and themself. The flags are set exactly, and the tagged member gets one `TodoAssignedEvent`.
- A tagged member assigns another tagged member and the owner. Both get `TodoAssignedEvent`; the actor gets none.
- A tagged member assigns themself. No event.
- Unassigning: an empty list clears `ownerAssigned` and every tag's `assigned`. No event.
- An already-assigned member who stays assigned: no new event.
- A non-participant id gives `todo.assignee.notParticipant`, and nothing changes, including the other ids in the same request.
- A caller who is not a participant gets 400, and nothing changes.
- Tags, tag order and positions are unchanged after a replace.
- Controller: `PUT /api/todos/{id}/assignees` returns 200 with `assignees` and `isAssignedToMe` updated, and is documented as `todos/assignees`.
- Keep `inline assignee endpoints are gone…`. The per-member paths must still 404/405.

**GREEN:**
- Add `TodoAssigneesRequest`.
- Add `TodoController.replaceAssignees`.
- Add `TodoService.replaceAssignees(loginMember, id, assigneeIds)`: lock (Q5), check participation (Q3), validate ids (rule 2), call `applyAssignees` with the logged-in member as actor, and return `TodoResponse`.
- Add the owner-branch publish to `applyAssignees` (§3.2).
- Add the `index.adoc` section.

**Verify:** run the focused Gradle tests first (`TodoServiceTest`, `TodoControllerTest`, `TodoEntityTest`, `NotificationRepeatSuppressionIntegrationTest`), then `./gradlew test`.

### 5.3 WP-W: Web

**Files:**
- `components/duty/TodoDetailModal.vue`
- `components/duty/TodoAddModal.vue` (label key only)
- `api/todo.ts`
- `types/index.ts`
- `views/duty/DutyView.vue`
- `views/todo/TodoBoardView.vue`
- New components under `components/todo/`: the in-place assignee editor (R7; it may reuse `TodoAssigneePicker.vue`'s candidate logic) and the participants sheet.
- Their tests.

**RED** (vitest):
- **View mode:** no author row and no `taggedTodo` text. The header line shows the author and date. 담당자 lists only the assignees, with "Me" for the viewer. 참여자 lists the author first with the 작성 pill, then the tags; the count is right; the viewer is included; each person appears once.
- **Empty assignees:** only the "+ Assign" button.
- **Picker (in-place editor, R7):** it opens from 변경 for the owner and for a tagged viewer. Candidates are all participants in R4 order, and the current assignees are pre-checked. Toggling does not call the API. 완료 calls `todoApi.replaceAssignees(id, ids)` once. An unchanged selection makes no call. 취소 and Escape discard. Failure keeps edit mode and the selection and shows the error. Success updates the modal from the response.
- **Phone width:** the participants row is one button and opens the sheet with the 작성 and 담당 pills.
- **Footer:** a tagged viewer sees 참여 취소 with the danger classes and no edit or delete; the owner sees edit and delete and no 참여 취소.
- **Forms:** the add and edit forms use the participants label and the new hint.
- **Leave copy:** DutyView and TodoBoardView use the new keys.
- **Update tests that encode superseded decisions** (for example `TodoDetailModal.test.ts` "assignees only through the edit form", the `taggedFriends` row assertions, and the `TodoBoardView.test.ts` untag copy) to the new decisions. Do not delete coverage.

**GREEN:**
- Add `todoApi.replaceAssignees(id: number, assigneeIds: number[]): Promise<Todo>` → `PUT /todos/{id}/assignees`.
- Emit the updated todo to the parents through the existing update path (`applyTodoUpdate` / the board equivalent).
- Use the modal's existing breakpoint for two columns and the existing theme tokens (`--dp-*`); light and dark are both required.
- Reuse the member avatars that `MemberTagChips` already uses (profile photo or initial).
- The in-place editor moves focus to the first checkbox and returns it to the trigger, cancels on Escape without closing the modal, and sets `aria-expanded` on 변경.
- Touch targets are at least 44px on phone widths.

**Verify:**
- Run focused vitest, then `npm run type-check`, `npm run build` and `npm test`.
- Do a browser check with Playwright headless on `http://localhost:5173` as `test@duty.park`, in ko **and** en, light **and** dark, at desktop and phone widths:
  - the owner view and a tagged view;
  - the picker save and cancel;
  - the empty state;
  - the participants sheet;
  - the 참여 취소 confirm.
- A tagged view needs a friend on the dev account. If none exists, report it; do not create accounts.

### 5.4 WP-I: iOS

**Files:**
- `Features/Todo/TodoModalViews.swift` (the detail body and footer)
- `Features/Todo/TodoView.swift` (`TodoMemberTagAdapter`, and the form label and hint keys)
- `Features/Todo/TodoAssigneePicker.swift` (the rows reused by the in-place editor, R7)
- `Features/Todo/TodoRepository.swift`
- `Features/Todo/TodoViewModel.swift`
- Their tests

**RED** (Swift Testing):
- **Adapter:** participants are ordered with the author first and include the viewer; assignees use "Me".
- **Summary:** the phone summary string, including the single-participant case.
- **View model:** `replaceAssignees(todo:ids:)` calls the repository once and patches the todo from the response. An unchanged selection makes no call. Failure keeps the selection and surfaces `todo.error.replaceAssignees` (or the key WP-S chose). Offline returns the offline error (Q6).
- **Repository:** `PUT todos/{id}/assignees` with the body `{ "assigneeIds": [...] }`.
- **Source checks:** the footer shows `todo.action.leaveTag` (now 참여 취소) in the destructive style; the author row and `todo.field.owner` are gone from the detail.
- **Haptics:** a picker toggle is `.selection`. A completed save is `.success`; a failed save is `.error`. 취소 is silent, with no outcome feedback. The leave intent stays `.warning`. Done with no changes is silent.
- Update the existing tests that assert the old author or tag rows (`TodoMemberTagTests` detail cases, `TodoViewModelTests` footer and key checks) to the new decisions.

**GREEN:**
- The R3 property table, the R5 collapsed participants and their sheet, the R7 in-place assignee editor (reusing `TodoAssigneePicker` rows), R8 and R9.
- Add `replaceAssignees` to the repository protocol, the API repository and the test fakes.
- Use the shared `sensoryFeedback` helper.

**Verify:**
- Run focused `-only-testing:DutyparkTests/<Class>` runs, following `ios/README.md` and the simulator resource rules in `AGENTS.md`.
- Do not run `DutyparkUITests`.

### 5.5 Integration (main agent)

1. Review the combined diff against this document.
2. Delete the dead entries (§4.2), then run `npm run i18n` and `npm run i18n:check`.
3. Run the full `./gradlew test`, the web `npm test`, type-check and build, and the full `DutyparkTests` once.
4. Do the browser check (§5.3) if a WP did not already record it.
5. Install the iOS build on `iPhone 13 mini` and on the physical iPhone, or report the exact blocker.
6. Commit each WP locally as it completes. Push and PR only on an explicit request. A PR needs exactly one release note (`frontend/src/releaseNotes/README.md`).

---

## 6. Out of scope

- Card and calendar layouts. Cards keep their badge (D7).
- Status changes and their permissions.
- Adding or removing participants from the detail view. Participants change only in the owner's form; tagged members can only leave.
- The schedule untag copy.
- Notification copy.
