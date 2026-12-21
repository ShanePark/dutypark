# To-do detail redesign: design and implementation

This is the source of truth for the to-do detail view and for assignee changes made from it. It records the product decisions, the API contract, the copy, and where each part lives on the backend, web and iOS. The redesign has shipped.

Where this document and `docs/design/todo-assignees.md` disagree, this document wins. It replaced these decisions there:
- **D5** (only the owner assigns);
- **D11** (read-only detail);
- the detail-view parts of **D7** and **D10**.

Everything else in that document still applies: the data model, the form flow (D9), cards, notification types, and the repeat suppression.

If the code has changed since this was written, follow the intent and the named anchors (functions, keys, test names).

- Written 2026-12-02 against `dev` at `52cae2ab`. Brought up to date with the code on 2026-12-22.
- Visual reference: the Claude Design canvas "할 일 상세 화면 재설계" (https://claude.ai/artifact/N7seX5UGFhWipBBt1jv3L9). Use the boards marked "채택" and every board in rows 3 and 4. Boards B and C were rejected. Where the canvas and §1 differ (the author mark, the picker), §1 is what shipped.

---

## 0. How to use this document

- §1–§4 (decisions, model, API contract and notifications, copy) are binding. If something is genuinely undecided, ask the user instead of inventing behavior.
- §5 says where each side implements them and which tests cover them. Code comments cite the R and Q numbers.

---

## 1. Product decisions (binding)

| # | Topic | Decision |
|---|---|---|
| R1 | Model | A to-do is an issue. The detail view shows **everyone involved** and, among them, **who is responsible**. |
| R2 | Desktop layout | Issue-style, two columns (canvas "A · 이슈형 2단 — 데스크톱").<br>**Header:** the title, then one muted line, `{author} · {date time} 작성` (§4.1), then the close button. No author row, no author chip, no "태그된 할 일" text.<br>**Left column:** the content with its copy button, then the attachments (the attachment grid's own heading, `첨부파일 ({count})`, 2 columns).<br>**Right column** (fixed width, secondary background, left border), top to bottom:<br>• 상태: the status picker, or a read-only badge.<br>• 마감일: the due date, when there is one.<br>• 담당자: the heading with a **변경** text button, then one avatar + name row per assignee.<br>• 참여자: the heading with the count, then one avatar + name row per participant.<br>**Footer:** the actions (R8). |
| R3 | Phone layout | The same content in one column (canvas "A · 이슈형 2단 — 휴대폰"). Under the header comes a **label-left property table** with rows 상태, 마감일, 담당자 and 참여자, then the content and the attachments. This applies to responsive web below 640px (`useIsPhone`), and to iOS. |
| R4 | People groups | **담당자** lists only the assignees, in `assignees` order. The viewer reads **나 / Me**.<br>**참여자** lists the author first, then every tagged member in tag order, the viewer included. Each person appears once. The author wears a small **gold crown** on their avatar (since 2026-12-02, `6a580409`; it replaced a neutral 작성 pill), and screen readers hear **작성자 / Author**. Assignees stay in 참여자; there is no assigned mark in that list on desktop.<br>All people are plain otherwise: no check badge and no accent tone (as D10). Cards are unchanged. |
| R5 | Phone participants | The 참여자 row collapses into:<br>• an overlapping avatar stack (at most 4 avatars; iOS puts the crown on the author's there too, web does not);<br>• the summary `{first} 외 {n}명` / `{first} and {n} others`, where `{first}` is the author's name, or 나 / Me on the viewer's own to-do;<br>• a chevron.<br>The whole row is one button. It opens a **participants sheet** titled `참여자 {count}`, which lists every participant with an avatar (the author's with the crown) and name, plus a **담당 / Assigned** pill on assignees. With only the author, the summary is just the name. |
| R6 | Who changes assignees | **Every participant** (the owner and every tagged member) can change assignees from the detail view, through **변경 / Change**. This reversed D5 and D11. The owner's create and edit forms work as D9 describes. |
| R7 | Picker | **In-place editing, no popover or sheet** (revised 2026-12-02, before it shipped). Nothing opens on top of the detail modal. **변경** (or **+ 담당자 지정**, R9) switches the 담당자 section into edit mode in place:<br>• The assignee rows are replaced by a checklist of all participants, in R4 order. Each row shows the avatar (the author's with the crown), the name and a checkbox. The current assignees are pre-checked. An author an older shared to-do knows only by name has no member id and is left out.<br>• Under the checklist is a row with `{count}명 선택` / `{count} selected`, then 취소 and 완료.<br>• **Desktop web:** the checklist sits in the right column, in place of the assignee rows. The heading's 변경 button is hidden while editing.<br>• **Phone web and iOS:** the 담당자 row of the property table expands in place, and the checklist spans the full table width under the label.<br>• While editing, the 참여자 section (desktop) or the collapsed 참여자 row (phone, iOS) is hidden, because the checklist already lists every participant.<br>Toggling only changes local state. **완료 saves the whole list in one request** (§3). 완료 with an unchanged selection leaves edit mode without a request. 취소, Escape (web), and closing the modal discard the edit. While saving, the checkboxes and buttons are disabled, and the modal cannot be closed, because a late response would land on whichever to-do is open by then (web since `dcc54293`). On failure, edit mode stays with the selection kept, and an error alert shows (§4.1). On success, edit mode ends and the detail updates from the response. Unchecking everyone is allowed. On web, entering edit mode moves focus to the first checkbox, and leaving it returns focus to 변경 or + 담당자 지정. Escape while editing cancels the edit; it does not close the modal, and the Escape that dismisses the error alert does not cancel the edit. |
| R8 | Footer | The footer holds only actions. The status control sits in the side column (R2) or the property table (R3), so status shows once.<br>**Tagged viewer:** the report menu where the to-do can be reported, and **참여 취소 / Leave to-do** in warning style: danger text, danger-tinted background and border, and the dark theme uses the same danger tokens as Delete. The ⋯ "more" button on the canvas was **not** added: the content keeps its own copy button.<br>**Owner:** 수정 and 삭제.<br>On web, a detail opened from the calendar also keeps its button back to the list. |
| R9 | No assignees | 담당자 shows only a **+ 담당자 지정 / + Assign** button (accent, dashed border, accent background). It enters the same in-place edit mode (R7). There is no "없음" text and no separate 변경 button. |
| R10 | Rename | "태그된 친구" became **참여자 / Participants** in the detail view and in the create and edit forms on both web and iOS. On web that was the form field label "친구 태그". The form hint became `참여자를 추가하면 담당자로 지정할 수 있습니다.` / `Add participants to assign them.`. Notification copy was not part of this. |
| R11 | Leave copy | The tagged viewer's button is **참여 취소 / Leave to-do**. Its confirmation, success and failure copy follows the same wording (§4.1), on web (both the calendar and the board) and iOS. The schedule untag copy has its own entries (`duty.untagConfirm.*`). |
| R12 | Notifications | When a participant changes assignees, **only people who were newly made assignees** get `TODO_ASSIGNED`, with the actor as sender. The actor never notifies themself. The 10-minute repeat suppression applies. Nobody is notified when they are unassigned, and the author is not told about others' changes. **This includes the owner:** when a tagged member assigns the owner, the owner gets `TODO_ASSIGNED`. |
| R13 | iOS copy button | iOS keeps its text selection and has no copy button. (Web keeps its `CopyTextButton`.) |

### Implementation-level decisions (binding)

| # | Topic | Decision | Reason |
|---|---|---|---|
| Q1 | Endpoint shape | `PUT /api/todos/{id}/assignees` replaces the whole assignee list (§3). It is not the per-member endpoint that D11 removed (`/{id}/assignees/{memberId}`), which stays gone. | One request per 완료. A replace-all body avoids partial states. |
| Q2 | Assignee source | Assignees must already be participants. This endpoint never adds or removes tags. | Matches the picker (R7), which only offers participants. |
| Q3 | Error statuses | A caller who is neither the owner nor tagged gets 403 `todo.forbidden`, the same as `verifyStatusChangePermission`. (It was 400 `Todo assignment is not allowed` until 2026-12-13, `624cc655`.) An id that is not a participant gets 400 `todo.assignee.notParticipant`, and nothing is saved. | Follows the existing todo conventions. |
| Q4 | Response | 200 with the caller's `TodoResponse`. | Web `applyTodoUpdate` and iOS `performMutation` patch it in without refetching (as P1 did). |
| Q5 | Locking | `replaceAssignees` loads the todo with `findTodoForTagUpdate` (`findByIdForUpdate`). | It is concurrent with tag edits and leave, like `editTodo`. |
| Q6 | Offline (iOS) | The picker needs the network. Offline, 완료 fails with the existing offline error, and the selection is kept. | Same as P8 in the assignee document. |

---

## 2. Data model

No migration. It uses `todo.owner_assigned` and `todo_tags.assigned` as they are.

---

## 3. API contract

### 3.1 `PUT /api/todos/{id}/assignees`

Request body (`TodoAssigneesRequest` in `todo/domain/dto/`):

```json
{ "assigneeIds": [12, 34] }
```

- `assigneeIds: List<Long>` is required and may be empty. Duplicates are ignored.

Rules:
1. The caller must be the owner or a tagged member. Otherwise 403 `todo.forbidden`, and an audit log line in the style of the status-change denial.
2. Every id must be a participant: the owner, or a member with a tag row. Otherwise 400 `todo.assignee.notParticipant`, and nothing changes.
3. Assignees are set **exactly** to the list: `ownerAssigned = ownerId ∈ list`, and each tag gets `assigned = member ∈ list`. No tag row is added or removed, and positions and tag order are untouched.
4. The audit events `todo.assigned` and `todo.unassigned` are written per change.
5. Notifications follow R12 (§3.2).

Response: 200, `TodoResponse` for the caller.

### 3.2 Notifications

In `TodoService.applyAssignees`, the owner branch publishes `TodoAssignedEvent` when the owner was not assigned before, is assigned now, and is not the actor. The tag branch does the same for tagged members. The type, the payload, the listener, the APNs mapping and the suppression are the ones in `todo-assignees.md` §4.

The create and edit forms never reach the owner branch's event, because their actor is always the owner.

### 3.3 REST Docs

The `todos/assignees` snippet is the "REPLACE ASSIGNEES" section of `src/docs/asciidoc/index.adoc`, after the tag sections.

---

## 4. Copy

All strings live in `shared/i18n/messages/*.json`, following `shared/i18n/README.md` and the style in `docs/design/shared-i18n.md`.

### 4.1 Strings

Web paths below without a prefix are under `duty.todo.`; iOS keys are in the `Todo` table.

| Use | ko | en | Web path | iOS key |
|---|---|---|---|---|
| Header author line | `{name} · {dateTime} 작성` | `Created by {name} · {dateTime}` | `labels.createdBy` | `todo.detail.createdBy` |
| Author name in that line, for the viewer's own to-do | `나` | `you` | `labels.authorSelf` | `todo.detail.authorSelf` |
| Status label | `상태` | `Status` | `fields.status` | `todo.field.status` |
| Due label | `마감일` | `Due` | `labels.due` | `todo.detail.due` |
| Assignees label | `담당자` | `Assignees` | `fields.assignees` | `todo.field.assignees` |
| Participants label, in the detail and the forms | `참여자` | `Participants` | `fields.participants` | `todo.field.tags` |
| Participants heading with count (desktop column, phone sheet title) | `참여자 {count}` | `Participants {count}` | `labels.participantsCount` | `todo.detail.participantsCount` |
| Phone summary | `{name} 외 {others}` | `{name} and {others}` | `labels.participantsSummary` | `todo.detail.participantsSummary` |
| `{others}` in the summary (plural, `{count}` ≥ 1) | `{count}명` | `{count} other \| {count} others` | `labels.participantsSummaryOthers` | `todo.detail.participantsSummaryOthers` |
| Author, for screen readers only (R4) | `작성자` | `Author` | `labels.authorBadge` | `todo.detail.authorBadge` |
| Assigned pill (phone sheet) | `담당` | `Assigned` | `labels.assignedBadge` | `todo.detail.assignedBadge` |
| Change button | `변경` | `Change` | `common.actions.change` | `todo.action.change` |
| Empty assign button (the `+` is an icon, not text) | `담당자 지정` | `Assign` | `actions.assign` | `todo.action.assign` |
| Editor count | `{count}명 선택` | `{count} selected` | `assigneePicker.selectedCount` | `todo.assigneePicker.selectedCount` |
| Editor done / cancel | `완료` / `취소` | `Done` / `Cancel` | `common.actions.done` / `cancel` | `common.done` / `common.cancel` |
| Editor save failure (an error alert on both) | `담당자를 바꾸지 못했습니다.` | `Couldn't change assignees.` | `messages.replaceAssigneesFailed` | `todo.error.replaceAssignees` |
| Form hint | `참여자를 추가하면 담당자로 지정할 수 있습니다.` | `Add participants to assign them.` | `labels.assigneeTagHint` | `todo.field.assigneeTagHint` |
| Leave button | `참여 취소` | `Leave to-do` | `actions.removeTag` | `todo.action.leaveTag` |
| Leave confirm title | `참여를 취소할까요?` | `Leave this to-do?` | `messages.untagTitle` | `todo.confirm.leaveTitle` |
| Leave confirm message, web | `"{title}" 할 일이 내 목록에서 사라지고, 담당자였다면 담당도 해제됩니다.` | `"{title}" will leave your list, and you'll be unassigned if you were an assignee.` | `messages.untagConfirm` | — |
| Leave confirm message, iOS | `이 할 일이 내 목록에서 사라지고, 담당자였다면 담당도 해제됩니다.` | `This to-do will leave your list, and you'll be unassigned if you were an assignee.` | — | `todo.confirm.leaveMessage` |
| Leave confirm action | `참여 취소` | `Leave` | `messages.untagAction` | `todo.confirm.leaveAction` |
| Leave success | `참여를 취소했습니다.` | `You left the to-do.` | `messages.untagged` | — |
| Leave failure | `참여를 취소하지 못했습니다.` | `Couldn't leave the to-do.` | `messages.untagFailed` | `todo.error.leaveTag` |

The board reads the same leave entries through its own paths: `todoBoard.messages.untagTitle`, `untagConfirm`, `untagSuccess`, `untagFailed` and `todoBoard.actions.untag`.

Planned but not in the catalogs, because in-place editing (R7) dropped the picker that needed them: a picker title (`Choose assignees`), a picker hint (`참여자 중에서 고릅니다`) and a counting done button (`완료 · {count}명`).

### 4.2 Removed entries

These went with their last use: `duty.todo.labels.taggedTodo`, `duty.todo.labels.owner` and `Todo/todo.field.owner`, `duty.todo.labels.taggedFriends`, `duty.todo.labels.assignees` and `duty.todo.fields.friendTag`. The `untag*` paths stayed and carry the new leave copy. `duty.untagConfirm.*` serves only schedules now.

---

## 5. Implementation

### 5.1 Strings

The entries in §4.1 are in `shared/i18n/messages/duty.json`, `common.json` and `todo.json`.

### 5.2 Backend

- `TodoController.replaceAssignees` → `TodoService.replaceAssignees(loginMember, todoId, assigneeIds)`: lock (Q5), check the caller (`verifyAssignmentPermission`, Q3), validate every id (rule 2), then `applyAssignees` with the logged-in member as actor.
- Tests: the `replaceAssignees …`, `owner replaces assignees …` and `tagged member assign…` cases in `TodoServiceTest`; `tagged member replaces assignees` (which writes the `todos/assignees` snippet), `replace assignees rejects a non participant caller or id and changes nothing` and `inline assignee endpoints are gone and leave the assignment unchanged` in `TodoControllerTest`.

### 5.3 Web

| File (`frontend/src/`) | What it holds |
|---|---|
| `components/duty/TodoDetailModal.vue` | Both layouts, the `participants` list and summary, the edit-mode state and the save. It emits `assignees-updated` with the response. The view modal is `3xl` wide and the edit form `xl`. |
| `components/todo/TodoAssigneeEditor.vue` | The in-place checklist (R7): `role="checkbox"` rows, the count, 취소 and 완료. It takes focus when it opens and handles Escape; the modal returns focus to the trigger. |
| `components/todo/TodoParticipantsSheet.vue` | The phone participants sheet (R5), a dialog that returns focus to the row that opened it. |
| `components/todo/TodoParticipantAvatar.vue` | The avatar with the author's crown (R4). |
| `api/todo.ts` | `todoApi.replaceAssignees(id, assigneeIds)` |
| `views/duty/DutyView.vue`, `views/todo/TodoBoardView.vue` | `@assignees-updated="applyTodoUpdate"`, and the leave confirmation. |

- Touch targets are at least 44px on phone widths, and every color comes from the theme tokens (`--dp-*`), so light and dark both work.
- The plan asked for `aria-expanded` on 변경. It is not there: the button hides while the editor is open. The phone participants row does carry `aria-haspopup="dialog"` and `aria-expanded`.
- Tests: `TodoDetailModal.behavior.test.ts`, `TodoDetailModal.test.ts`, `TodoAssigneeEditor.test.ts`, `TodoParticipantsSheet.test.ts`, `api/todo.test.ts` and `TodoBoardView.test.ts` (the leave copy).

### 5.4 iOS

| File (`ios/Dutypark/Features/Todo/`) | What it holds |
|---|---|
| `TodoModalViews.swift` | `TodoDetailModal`: the created-by line (`TodoDetailHeader`), the property table, the 담당자 and 참여자 values, the footer. |
| `TodoAssigneePicker.swift` | `TodoAssigneeEditor` (the edit state and its save outcomes), `TodoAssigneePickerSelection` and `TodoAssigneeEditorView` (the checklist). The form's `TodoAssigneePicker` pills are in the same file. |
| `TodoParticipants.swift` | `TodoParticipant`, the summary, the avatar stack, the crown (`TodoAuthorCrownBadge`), the assigned pill and `TodoParticipantsSheet`. |
| `TodoView.swift` | `TodoMemberTagAdapter.detailParticipants` and `detailAssigneeItems`. |
| `TodoViewModel.swift`, `TodoRepository.swift` | `replaceAssignees`: an unchanged list makes no request, offline fails with `todo.error.offlineReadOnly`, and the response is patched into the board. |

- The calendar opens the same `TodoDetailModal`. Offline, its status control is a read-only badge.
- **Haptics:** a checklist toggle is `.selection`. A completed save is `.success`; a failed save is `.error`, and an offline one `.warning`. 변경, 취소 and an unchanged 완료 are silent. Opening the participants sheet is `.routine`. 참여 취소 gives its `.warning` on press. The footer buttons take their press feedback from their button styles, so do not add `model.emitHaptic(` between `secondaryActions` and `reportMenu` in `TodoModalViews.swift`; a `TodoMemberTagTests` source check forbids it.
- Tests: `TodoDetailAssigneesTests` (participants, summary, editor, repository, layout and crown), the detail cases in `TodoMemberTagTests`, and `TodoViewModelTests`.

### 5.5 Not confirmed in the repository

The plan ended with a browser check (owner and tagged views, ko/en, light/dark, desktop and phone), one full `DutyparkTests` run, and installs on `iPhone 13 mini` and a physical iPhone. Nothing in the repository records their results.

---

## 6. Out of scope

- Card and calendar layouts. Cards keep their badge (D7).
- Status changes and their permissions.
- Adding or removing participants from the detail view. Participants change only in the owner's form; tagged members can only leave.
- The schedule untag copy.
- Notification copy.
