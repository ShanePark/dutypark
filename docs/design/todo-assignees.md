# Todo assignees (할 일 담당자): design and implementation

This document records the product decisions for to-do assignees, the data model, the API contract, the notification rules and copy, and where the feature lives on the backend, web and iOS. The feature has shipped. If the code has moved since, follow the described intent and the named anchors (function, key and test names).

Written 2026-11-29 against `dev` at `9a76f6b5`. Brought up to date with the code on 2026-12-22.

> **The detail view belongs to `docs/design/todo-detail-redesign.md` (2026-12-02).** It replaced D5, D11 and the detail-view parts of D7 and D10: every participant can now change assignees from the detail view. The rows below state the current rule and keep what they replaced as history. R and Q numbers refer to that document.

---

## 0. How to use this document

- §1–§4 (decisions, model, contract, notifications) are binding. If something is genuinely undecided, ask the user instead of inventing behavior.
- §5 (backend), §6 (web) and §7 (iOS) say where each part is implemented and which tests cover it.
- §8 and §9 record how it landed and what the repository does not confirm. §10 lists what is out of scope.

---

## 1. Product decisions (binding)

| # | Topic | Decision |
|---|---|---|
| D1 | Model | An assignee is a stronger kind of tag. Every assignee other than the owner is also a tag row (`todo_tags`). Visibility, per-viewer board order, block cleanup and status notifications therefore keep working through tags unchanged. The form has two fields, **참여자** (the tags, called 태그 until R10 renamed them) then **담당자** (D9): friends are tagged first and assigned from the tags. |
| D2 | Permissions | Assignees and tags have **identical permissions**: view, change status, complete, reopen, change assignees (D5) and leave. They differ only in display and notifications. |
| D3 | Count | **Multiple** assignees, and the owner can be one of them. |
| D4 | Existing data | Existing tags stay as plain tags. The migration only adds columns with `FALSE` defaults. There is no backfill. |
| D5 | Who assigns | **Every participant** (R6). The **owner** assigns through the create or edit form (D9) and from the detail view. A **tagged member** assigns from the detail view only. Only participants can be assigned: a friend who is not tagged yet has to be tagged by the owner first. A tagged member who is unassigned stays tagged. History: the first version let every participant toggle assignees one by one in the detail view; from 2026-11-30 to 2026-12-02 only the owner could assign, in the form (D11). |
| D6 | Leaving | There is no separate leave action for assignees. The existing "leave" (untag self, **참여 취소** since R11) deletes the tag row and with it the assignment. |
| D7 | Board | The detail view shows assignees in their own 담당자 section, apart from the participants (R2–R4), and its people carry no badge (D10). Cards have no assignee row or label: their tag chips include assigned members (decided 2026-11-29, after a separate card row cut names to one character on narrow English cards). An assigned chip is the normal tag chip plus a small accent check badge at its top-right corner (decided 2026-11-30; this replaces a solid accent fill whose white text reached only 3.7:1 contrast). There is **no** "내 담당" filter. |
| D9 | Tag-first form | Decided 2026-11-30; this replaces the earlier form, which offered every friend as an assignee and kept tags and assignees as disjoint lists. In the create and edit forms the tag section comes **before** the assignee section, so the flow reads top to bottom: tag, then assign. The assignee candidates are exactly the to-do's owner (the "나 / Me" pill when the viewer is the owner) followed by the currently tagged members, in tag order. A friend who is not tagged is not offered. Assigning someone keeps them tagged, so the form's tag list includes every assignee other than the owner. **Untagging a member also unassigns them; unassigning keeps the tag.** With nothing tagged, the owner is still offered, so self-assignment stays possible, and while friends exist but none is tagged a hint reads `참여자를 추가하면 담당자로 지정할 수 있습니다.` / `Add participants to assign them.` (`duty.todo.labels.assigneeTagHint`, iOS `Todo/todo.field.assigneeTagHint`; reworded by R10). A member tagged and assigned in the same save gets only `TODO_ASSIGNED` (§4.2). |
| D10 | Tagged people stay listed | Decided 2026-11-30. An assignee is still a tag, so every list that shows tags keeps them: badged with the check on cards (D7), plain in the detail view. They are never removed or deduped out of the tags, whoever is viewing. **Card on a to-do tagged to you:** the author chip leads, marked as the author, with the badge when the author is assigned. Web (`isOwner`) draws an accent border; iOS (`isAuthor`) only says it in VoiceOver, because `DPMemberTagChip` keeps that border for the `.regular` size and cards use `.compact`. The other tagged people follow, the same as the owner's card: the assignees first, then the remaining tags, each person once, with the same 2 visible and "+N". You are left out of the card (your own assignment shows only in the detail view). **Detail:** 참여자 lists the author and every tag, the viewer included (R4). **Everyone in the detail view is plain**: an avatar and a name, with no check badge and no accent, even when assigned. The detail has its own 담당자 section, so the badge only repeated it; cards keep the badge because they have no assignee row. Two marks exist outside this rule: the author's crown (R4) and the 담당 pill in the phone participants sheet (R5). The backend sends every tag to a tagged viewer (`TodoResponse.from` maps `todo.tags` without a viewer filter), and no client hides them. |
| D11 | Read-only detail (replaced) | Decided 2026-11-30, because the detail view's candidate list read like an assignee list: every participant appeared as a pill, assigned or not. **Replaced on 2026-12-02** by R6, R7 and R9: the detail view edits assignees in place again, for every participant, and shows **+ 담당자 지정** instead of hiding an empty row. Two parts still hold. (1) Outside edit mode, 담당자 lists only the actual assignees, in `assignees` order (P4), without a badge, and the viewer reads **나 / Me**. (2) The per-member toggle path it removed stays gone: `PUT` / `DELETE /api/todos/{id}/assignees/{memberId}`, `TodoService.assign` / `unassign`, web `todoApi.assign` / `unassign`, and iOS `setAssignment` and repository `assign` / `unassign`. The detail view saves the whole list through `PUT /api/todos/{id}/assignees` instead (§3.2). |
| D8 | Notifications | New type `TODO_ASSIGNED`. Whenever an actor makes **another** person an assignee who was not assigned before, that person gets `TODO_ASSIGNED` with the actor as sender. The paths are the owner's create or edit form, and the detail view, where any participant can be the actor and the owner can be a recipient (R12). The 10-minute repeat suppression applies (§4.1). A member who gets `TODO_ASSIGNED` gets **no** `TODO_TAGGED` from the same request. Assigning yourself and unassigning anyone send nothing. |

### Implementation-level decisions (binding)

| # | Topic | Decision | Reason |
|---|---|---|---|
| P1 | Assignment endpoint response | The per-member endpoints returned **200 with the updated `TodoResponse`** for the caller, until D11 removed them. Their replacement, `PUT /api/todos/{id}/assignees` (§3.2), returns the same (Q4). | The status endpoints already return the todo. iOS `performMutation` and web `applyTodoUpdate` patch it in without refetching. |
| P2 | Error statuses | Follow the existing todo conventions. A non-friend in the form's `assigneeIds` gets the existing 403 `todo.tag.notFriend`. On `PUT /api/todos/{id}/assignees`, a caller outside the to-do gets 403 `todo.forbidden`, and an id outside the to-do gets 400 `todo.assignee.notParticipant` (Q3). `Todo.setAssigned` throws `todo.assignee.notParticipant` too, as an entity guard; no request reaches that guard, because the service checks the ids first and `applyAssignees` only walks the owner and the current tags. | Consistency with the existing tag and status endpoints. |
| P3 | Duplicate-create shortcut | `addTodo` already returns an existing todo with the same status, title and content without syncing tags. It does the same for assignees, so they are ignored on that path. | This keeps the earlier behavior. |
| P4 | Assignee order | Owner first (when `ownerAssigned`), then tagged assignees ordered by `TodoTag.id` ascending, with a null id last. | Deterministic across platforms. |
| P5 | Assignee pickers | One form picker component per platform: web `TodoAssigneePicker.vue`, iOS `TodoAssigneePicker`. It is a wrap of toggle pills with no search, used only by the create and edit form (local selection). The detail view has its own in-place editor since 2026-12-02 (R7): web `TodoAssigneeEditor.vue`, iOS `TodoAssigneeEditorView`. `FriendTagSelector` and `DPFriendTagSelector` are shared with schedules and were **not** modified for this. | Those selectors' copy and ids are hardwired to tags. |
| P6 | "Me" label | The current member reads **나 / Me** (no name) on their own pill in the form and wherever they are listed in the detail view (`duty.todo.labels.me`, iOS `Todo/todo.field.me`). The detail's created-by line is a sentence, so it says `나` / `you` (redesign §4.1). | |
| P7 | Notification copy | Mirror the sibling `todoTagged` templates, with the same text on web and iOS. See §4.3. | One wording for all to-do notifications. They said `TODO` until 2026-11-30, when the shared copy pass (`7b586b16`) changed them to `할 일` / `to-do`. |
| P8 | Offline (iOS) | An offline create is allowed only when `assigneeIds` is empty, the same rule as tags. The edit form has no offline update path, and neither does the detail editor: it opens offline, but 완료 fails with the offline error and keeps the selection (Q6). | No offline update path exists. |
| P9 | Feedback on toggle | Form selection keeps the form's own feedback (§7.3), and a saved edit keeps the save feedback. The detail editor gives a selection tick per toggle and the save's outcome (redesign §5.4). The assignee names outside edit mode are display-only and silent. | AGENTS.md haptic rules. |

---

## 2. Data model

### 2.1 Migration

`src/main/resources/db/migration/v2/V2.2.62__todo_assignees.sql`. Versioned migrations are immutable; any follow-up needs a new version.

```sql
ALTER TABLE `todo_tags`
    ADD COLUMN `assigned` BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE `todo`
    ADD COLUMN `owner_assigned` BOOLEAN NOT NULL DEFAULT FALSE;
```

The database is MySQL 8.0. Tests use H2 with `ddl-auto: create-drop` and Flyway disabled, so the entity mappings define the test schema. The SQL only runs against the dev and production MySQL.

### 2.2 Invariants

- A non-owner assignee **always** has a tag row: `assigned` is a column on that row. Deleting the row (owner untags, member leaves, completed-board clear, block, account deletion) removes the assignment with no extra code.
- The owner's assignment lives in `todo.owner_assigned`. Owned todos are deleted on account deletion, so it needs no cleanup.
- `todo_tags` still has no unique `(todo_id, member_id)` constraint. That is out of scope.

---

## 3. API contract

### 3.1 `TodoRequest` (create `POST /api/todos`, update `PUT /api/todos/{id}`)

`assigneeIds: List<Long>? = null`, after `tagFriendIds`. Only the owner can update a to-do through this endpoint.

- The list may contain the owner's own id. Duplicates are ignored.
- Each non-owner id must be an existing member (otherwise 400 `common.badRequest`, from `Member not found`) and a friend of the owner (otherwise 403 `todo.tag.notFriend`). The friend check is skipped when that member is already tagged, the same as tags.
- Effective tags = `tagFriendIds ∪ (assigneeIds − ownerId)`.

**Create:** `null` and `[]` both mean no assignees.

**Update matrix** (`T` = `tagFriendIds`, `A` = `assigneeIds`):

| T | A | Result |
|---|---|---|
| null | null | Tags and assignees are unchanged. |
| list | null | Tags are synced to `T`. Retained tags keep their `assigned` flag, and removed tags lose it. `ownerAssigned` is unchanged. iOS builds released before this feature depend on this row. |
| null | list | Missing non-owner assignees are added as tags. No tag is removed. Assignees are then set **exactly** to `A`: `ownerAssigned = ownerId ∈ A`, and each tag gets `assigned = member ∈ A`. |
| list | list | Tags are synced to `T ∪ (A − owner)`, then assignees are set exactly to `A`. |

### 3.2 Participant assignment endpoint

`PUT /api/todos/{id}/assignees` with `{ "assigneeIds": [12, 34] }` sets the whole assignee list. Any participant may call it, and every id must already be a participant; it never adds or removes tags. The full contract is in `todo-detail-redesign.md` §3.1.

The first version had `PUT` and `DELETE /api/todos/{id}/assignees/{memberId}`. They were removed on 2026-11-30 (D11) and did not come back.

### 3.3 `TodoResponse` (every endpoint that returns todos)

Two fields after `tags`:

```kotlin
val assignees: List<MemberPreviewDto> = listOf(),
val isAssignedToMe: Boolean = false,
```

- `assignees` is ordered by P4.
- `isAssignedToMe` is `true` when the viewer is the owner and `ownerAssigned` is set, or when the viewer's tag row has `assigned`. Both clients decode and carry it, but no screen reads it yet.
- **`tags` still lists every tagged member, assignees included.** Older clients keep showing everyone, and current clients rely on it: cards dedupe the assignees out of the remaining tags themselves (D10), and the detail view lists all of them as participants.

Endpoints affected (all in `TodoController`): `GET /api/todos`, `/completed`, `/board`, `/status/{status}`, `/calendar`, `/due`, `/overdue`, `POST /api/todos`, `PUT /{id}`, `PUT /{id}/assignees`, `PATCH /{id}/status`, `/{id}/complete` and `/{id}/reopen`.

### 3.4 Error code

`todo.assignee.notParticipant`:
- ko `이 할 일에 참여 중인 사람만 담당자로 지정할 수 있습니다.`
- en `Only people on this to-do can be assigned.`

The copy is the shared entry `apiErrors.todo.assignee.notParticipant` (web `apiErrors.todo`, iOS `Errors/todo.assignee.notParticipant`). The backend has no message files. `TodoService.replaceAssignees` returns it for an id outside the to-do, and the `Todo.setAssigned` entity guard throws it as well (P2).

---

## 4. Notifications

### 4.1 Backend

- `NotificationType.TODO_ASSIGNED`, right after `TODO_TAGGED`. The type column is `VARCHAR(50)` with no DB enum constraint, so it needed no migration.
- Event:
  ```kotlin
  data class TodoAssignedEvent(val todoId: UUID, val actorId: Long, val assignedMemberId: Long, val todoTitle: String)
  ```
- Payload:
  ```kotlin
  data class TodoAssignedPayload(override val version: Int = 1, override val actor: NotificationActorSnapshot, val todoTitle: String) : ActorNotificationPayload
  ```
- Reference type: `TODO`, so it routes to `/todo` like the other todo notifications.
- The block-pair suppression in `processNotificationEvent` applies unchanged.
- Repeat suppression: `NotificationService.REFERENCE_COOLDOWN_TYPES` includes `TODO_ASSIGNED`, so the same actor assigning the same person to the same to-do again within 10 minutes (`REPEAT_COOLDOWN`) sends nothing.
- APNs: `titledAlert(actor, title, "todoAssigned")`, which produces loc-key `notifications.items.todoAssigned` with `[actor, title]`, or `notifications.items.todoAssignedFallback` with `[title]` when there is no actor.

### 4.2 When it fires (exhaustive)

| Path | Recipients |
|---|---|
| Create with `assigneeIds` | Each non-owner assignee. These get no `TODO_TAGGED`. |
| Update with `A ≠ null` | Each non-owner member whose `assigned` went false → true, including a new tag created by this request (no `TODO_TAGGED` for them). A new tag that is not an assignee still gets `TODO_TAGGED`. |
| `PUT /{id}/assignees` | Each participant whose assignment went false → true, except the actor. This includes the owner when a tagged member assigns them (R12). |
| Self-assign, owner self-assign, unassigning anyone | Nobody. |

### 4.3 Copy (exact strings)

Each template is one entry in `shared/i18n/messages/notifications.json`. It feeds the web path of the same name and the iOS key without `.v1`, in both `Localizable` (APNs) and `Notifications`:

| Entry | ko | en |
|---|---|---|
| `notifications.items.todoAssigned.v1` | `{actorName}님이 회원님을 "{todoTitle}" 할 일의 담당자로 지정했습니다.` | `{actorName} assigned you to the to-do "{todoTitle}".` |
| `notifications.items.todoAssignedFallback.v1` | `회원님이 "{todoTitle}" 할 일의 담당자로 지정되었습니다.` | `You were assigned to the to-do "{todoTitle}".` |

The iOS catalogs hold them with plain `%@` placeholders, like `todoTagged`; the actor template sets `iosPositional: false` for that.

---

## 5. Backend

`<pkg>` = `src/main/kotlin/com/tistory/shanepark/dutypark`.

### 5.1 Entities and DTOs

| File (`<pkg>/todo/domain/`) | What it holds |
|---|---|
| `entity/Todo.kt` | `ownerAssigned` (a body property, not a constructor parameter, because tests build `Todo(...)` positionally), `isAssigned(member)`, `assignedMembers()` (P4 order) and `setAssigned(target, assigned)`, which returns whether the flag changed and throws `todo.assignee.notParticipant` for a non-participant. |
| `entity/TodoTag.kt` | `assigned`, also a body property. |
| `dto/TodoRequest.kt`, `dto/TodoResponse.kt` | The fields in §3.1 and §3.3. `TodoResponse.from` uses already-fetched associations, so reads run no extra query (`TodoReadQueryIntegrationTest`). |
| `dto/TodoAssigneesRequest.kt` | The body of `PUT /{id}/assignees` (redesign §3.1). |

### 5.2 `TodoService` and `TodoController`

- `addTodo` syncs the tags to `tagFriendIds ∪ non-owner assignees`, then calls `applyAssignees`. The duplicate shortcut (P3) returns before both.
- `editTodo` follows the §3.1 matrix. It loads the todo with the locked lookup (`findTodoForTagUpdate`) when either list is present, then uses `syncTodoTags`, or `ensureTagged` when only `assigneeIds` is sent.
- `replaceAssignees` serves `PUT /{id}/assignees`: `verifyAssignmentPermission`, then the participant check on every id, then `applyAssignees`.
- `applyAssignees` is the only writer of the flags. It publishes `TodoAssignedEvent` for everyone newly assigned by someone else, the owner included, and writes the audit events `todo.assigned` / `todo.unassigned` per change (`auditAssignment`).
- `addTagToTodo(notifyTagged)` and `syncTodoTags(suppressTaggedFor)` keep `TODO_TAGGED` from going to a member who gets `TODO_ASSIGNED` in the same request.
- Assignment never changes a position or the tag order.

### 5.3 Notifications

`TODO_ASSIGNED` has a counterpart next to every `TODO_TAGGED` one: `NotificationType.kt`, `NotificationEvents.kt` (`TodoAssignedEvent`), `NotificationPayload.kt` (`TodoAssignedPayload`), `NotificationPayloadCodec.kt` (`payloadClass`), `NotificationEventListener.kt` (`handleTodoAssigned`), `NotificationService.kt` (`REFERENCE_COOLDOWN_TYPES`) and `ApnsPushService.kt` (`localizedAlert`).

### 5.4 Tests

- `TodoEntityTest`: the `setAssigned …` and `assignedMembers …` cases.
- `TodoServiceTest`: the `addTodo …`, `editTodo …` and `untagSelf removes assignment with tag` cases cover the §3.1 matrix and §4.2; the `replaceAssignees …` cases cover the detail endpoint.
- `TodoControllerTest`: `create with assigneeIds returns assignees and tags include them`, `board response includes assignees for tagged viewer`, `inline assignee endpoints are gone and leave the assignment unchanged`, and the replace cases. They also write the REST Docs snippets.
- `NotificationEventListenerTest`, `NotificationPayloadCodecTest`, `ApnsPushServiceTest`, `ApnsLocKeyCoverageTest` and `NotificationRepeatSuppressionIntegrationTest` for the notification.
- `BlockServiceIntegrationTest`: `block removes todo assignment with tags`.

---

## 6. Web

All paths are under `frontend/src/`.

### 6.1 Types and API

- `types/index.ts`: `Todo.assignees` / `isAssignedToMe`, `assigneeIds?` on the create and update requests, and `TODO_ASSIGNED` in the notification type and payload maps.
- `api/todo.ts`: create and update carry `assigneeIds`; `todoApi.replaceAssignees` serves the detail view. There is no `assign` / `unassign` (D11).

### 6.2 Forms

- `components/todo/TodoAssigneePicker.vue` (P5): `v-model` of the selected ids over caller-ordered `candidates`. Each pill is a button with `aria-pressed`, an avatar and a name, and the `currentMemberId` pill reads `duty.todo.labels.me`. It has no search, confirm or clear-all, and does not sort.
- `components/duty/TodoAddModal.vue` and the edit mode of `components/duty/TodoDetailModal.vue` implement D9 the same way:
  - The participants selector (`FriendTagSelector`, every friend) comes first, then the picker with `duty.todo.labels.assigneeTagHint` under it while friends exist and none is tagged.
  - Candidates are the current member, then the tagged members in the order of the tag list. In the edit form a tag that is no longer a friend is named from the to-do's own tags, so it stays assignable while it is tagged.
  - A watcher on the tag list drops the assignment of everyone just untagged.
  - Create sends `assigneeIds` only when someone is assigned. Edit always sends it, like `tagFriendIds`.
- `utils/formDismissal.ts`: `assigneeIds` is part of the unsaved-changes check, compared as a set.
- `views/todo/TodoBoardView.vue` and `views/duty/DutyView.vue` pass the current member's id and photo down (the login state has no photo, so it is loaded separately). `DutyView`'s `mapToLocalTodo` copies `assignees` and `isAssignedToMe`.

The detail view itself is described in the redesign document.

### 6.3 Card: `components/todo/KanbanCard.vue`

One chip list, as in D7 and D10. An assigned chip keeps the normal tag chip look and gets the check badge from `components/common/MemberTagChips.vue` (`.member-tag-chip--assignee::after`):
- a 14px circle in `--dp-accent`, at `top: -5px; right: -1px`, with a 2px `--dp-bg-card` ring (`box-shadow`) and `pointer-events: none`;
- a white check at 9×9.

It must not be clipped and must not touch the avatar or the next chip. Its accessible name is `{name}, {duty.todo.fields.assignee}` (singular, "담당자" / "Assignee"), with the same ", " joining as the owner label.

### 6.4 Notification renderer

`TODO_ASSIGNED` in `notifications/renderers/v1.ts` and `renderers/index.ts` mirrors `TODO_TAGGED`.

### 6.5 Tests

`TodoAssigneePicker.test.ts`, `KanbanCard.test.ts`, `TodoAddModal.test.ts`, `TodoAddModal.behavior.test.ts` (`TodoAddModal tag-first assignees`), `TodoDetailModal.behavior.test.ts` (the `edit mode …` cases), `formDismissal.test.ts`, `api/todo.test.ts`, `notificationFormatter.test.ts`, `systemIcon.test.ts` and `DutyView.test.ts` (`DutyView todo assignment`).

---

## 7. iOS

All paths are under `ios/Dutypark/`.

### 7.1 Models and offline

- `Domain/Models/TodoModels.swift`: `TodoDTO.assignees` / `isAssignedToMe` decode with `decodeIfPresent`, because boards cached before this feature have neither. `TodoRequest.assigneeIds` is optional, so old outbox files decode without a schema bump.
- `Features/Todo/TodoViewModel.swift`: `supportsOfflineCreate` requires empty assignees (P8).
- `Core/Offline/OfflineOutboxStore.swift`: `enqueueTodoCreate` and the entry normalization reject a request with assignees, and `todoRequest(_:)` copies `assigneeIds`. `Core/Offline/OfflineSyncCoordinator.swift` copies it too.

### 7.2 Draft

`TodoDraft` (in `TodoViewModel.swift`) holds `assigneeIDs` beside `taggedFriendIDs`, which includes every assignee (D9). A `didSet` on `taggedFriendIDs` drops the assignment of everyone just untagged.

### 7.3 Form: `TodoFormSheet` in `Features/Todo/TodoView.swift`

- The `todo.field.tags` section comes before the `todo.field.assignees` section, with `todo.field.assigneeTagHint` under the picker while the tag selector is shown and nothing is tagged.
- `TodoAssigneeCandidates.form(…)` lists the account first, then the tagged members. A `Set` holds no order, so the order is the to-do's tags as it lists them (`preservedTags`), then newly tagged friends in friend order. `preservedAssignees` only supplies the account's photo record.
- `TodoAssigneePicker` (`Features/Todo/TodoAssigneePicker.swift`) reports toggles and has no haptics of its own. `TodoAssigneeFeedback` gives one event per toggle and stays silent when the tags changed too, since the tag selector reports that change itself.

### 7.4 Card: `TodoCard` in `TodoView.swift`

- `TodoMemberTagAdapter.cardItems` orders the chips as in D10, with a limit of 2 and "+N".
- An assigned chip gets the same check badge as web (`Components/DPMemberTagChip.swift`, `DPMemberTagBadge`): a 14pt `DPColor.accent` circle, a white bold `checkmark` at 8pt, and a 2pt `DPColor.backgroundCard` ring, as an overlay offset to the top-right (5pt above, 1pt past the trailing edge). The compact card chip is only 20pt tall, so a badged chip pads its trailing edge to `DPMemberTagBadge.nameClearance` (15pt) and the badge never covers the end of the name. The web chip is taller and needs no extra padding.
- Its accessibility label is `todo.chip.accessibilityLabel` with the singular `todo.field.assignee` as the role.

### 7.5 Notifications

`NotificationModels.swift` (`todoAssigned` ↔ `TODO_ASSIGNED`) and `NotificationPresentation.swift` mirror `todoTagged`.

### 7.6 Tests (`ios/DutyparkTests`)

| File | Cases |
|---|---|
| `DomainContractDecodingTests` | `decodesTodoAssigneesAndFlag`; `decodesTodoBoardCountsAndNullableDates` guards boards without the fields. |
| `TodoDraftDirtyStateTests` | `assigneeChangesMakeDraftDirty`, `draftFromTodoKeepsAssigneesAmongTags`, `untaggingDropsTheAssignmentAndUnassigningKeepsTheTag`, `requestSendsEveryTagAndTheAssignees` |
| `TodoOfflineTests` | `offlineCreateWithAssigneesIsUnsupported`, `offlineCreateWithoutAssigneesStillQueues` |
| `OfflineOutboxStoreTests`, `OfflineSyncCoordinatorTests` | `todoRequestRoundTripPreservesAssigneeIds`, `testNormalizedTodoRequestKeepsAssigneeIds` |
| `TodoMemberTagTests` | The card chips, the badge geometry, the form candidates, order and feedback. |
| `ReleaseReviewLayoutTests` | `assigneePillKeepsItsWidthWhenSelected`, `wrappedAssigneeRowsSitOnlyTheTouchSlackApart` |
| `NotificationFeatureTests` | `todoAssignedUsesAssignedTemplate`, `todoAssignedWithoutAnActorUsesFallbackTemplate`, and `.todoAssigned` in the avatar and push loc-key cases. |

---

## 8. How it landed

| Date | Commits | What |
|---|---|---|
| 2026-11-29 | `2a1cb932`, `147f49c4`, `8d323aba`, `36eaa73e` | The API and notifications, the strings, web, and iOS. |
| 2026-11-29 | `27d9153b` | Assignees move into the card's tag chips (D7). |
| 2026-11-30 | `d658504c`, `89b985be`, `c4da5cb3`, `cc7a0eba`, `f5a853d7` | The check badge, tag-first forms (D9), and the read-only, plain detail (D10, D11). |
| 2026-12-02 | `ca866bf3`, `c6bb49ca` | The replace endpoint and the detail redesign, which replaced D5 and D11. |
| 2026-12-13 | `624cc655` | An outsider's request gets 403 `todo.forbidden` instead of 400 (P2). |

---

## 9. Not confirmed in the repository

The original checklists left these open, and nothing in the repository records them as done:
- applying `V2.2.62__todo_assignees.sql` on the dev MySQL;
- the web browser check in ko/en and light/dark;
- one full `DutyparkTests` run and the install on `iPhone 13 mini` and a physical iPhone.

For later changes, follow the verification rules in `AGENTS.md` and `ios/README.md`.

---

## 10. Out of scope

- A "내 담당" filter (D7).
- Different permissions for assignees (D2).
- Assigning someone who is not a participant from the detail view (D5).
- Offline updates (P8).
- Showing assignees on calendar bubbles.
- Changes to the seed script.
- Fixing the existing gaps: unfriending does not remove tags, and `todo_tags` has no unique constraint.
