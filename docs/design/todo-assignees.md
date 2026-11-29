# Todo assignees (할 일 담당자): design and implementation plan

This is the only source of truth for the feature. It records the product decisions, the API contract, the per-file changes on the backend, web and iOS, the exact copy, the tests, and the verification and completion checklists. Anyone, in any session, working from this file should end up with the same result. If the code has changed since this was written (line numbers drift), follow the described intent and the named anchors (function and variable names), not the line numbers.

Written 2026-11-29 against `dev` at `9a76f6b5`.

---

## 0. How to use this document

1. Read §1–§4 (decisions, model, contract, notifications). They are binding.
2. Each work package (§5 Backend, §6 Web, §7 iOS) has a single owner and an exclusive set of files. Do not edit files owned by another WP.
3. Follow RED → GREEN → REFACTOR. Each WP lists its failing tests first.
4. Do not invent behavior that is not here. If something is genuinely undecided, stop and ask the user. Do not pick silently.
5. Tick the checklists in §9 as you go.

---

## 1. Product decisions (binding)

| # | Topic | Decision |
|---|---|---|
| D1 | Model | An assignee is a stronger kind of tag. Every assignee other than the owner is also a tag row (`todo_tags`). Visibility, per-viewer board order, block cleanup and status notifications therefore keep working through tags unchanged. The form has two fields, **태그** then **담당자** (D9): friends are tagged first and assigned from the tags. |
| D2 | Permissions | Assignees and tags have **identical permissions**: view, change status, complete, reopen and leave, exactly as tags today. They differ only in display and notifications. |
| D3 | Count | **Multiple** assignees, and the owner can be one of them. |
| D4 | Existing data | Existing tags stay as plain tags. The migration only adds columns with `FALSE` defaults. There is no backfill. |
| D5 | Who assigns | The **owner**, through the create or edit form, can assign or unassign themself and any **tagged** friend (D9). The **owner and tagged members**, through the detail view, can assign or unassign **any current participant**: the owner, themself, or any tagged member. The detail view never adds new people, because adding people is tagging and stays owner-only. A tagged member who is unassigned stays tagged. |
| D6 | Leaving | There is no new leave action. The existing "leave" (untag self) deletes the tag row and with it the assignment. |
| D7 | Board | The detail view shows assignees separately from tags. Cards have no assignee row or label: their tag chips include assigned members (decided 2026-11-29, after a separate card row cut names to one character on narrow English cards). An assigned chip is the normal tag chip plus a small accent check badge at its top-right corner (decided 2026-11-30; this replaces a solid accent fill whose white text reached only 3.7:1 contrast). There is **no** "내 담당" filter. |
| D9 | Tag-first form | Decided 2026-11-30; this replaces the earlier form, which offered every friend as an assignee and kept tags and assignees as disjoint lists. In the create and edit forms the tag section comes **before** the assignee section, so the flow reads top to bottom: tag, then assign. The assignee candidates are exactly the to-do's owner (the "나 / Me" pill when the viewer is the owner) followed by the currently tagged members, in tag order. A friend who is not tagged is not offered. Assigning someone keeps them tagged, so the form's tag list includes every assignee other than the owner. **Untagging a member also unassigns them; unassigning keeps the tag.** With nothing tagged, the owner is still offered, so self-assignment stays possible, and while friends exist but none is tagged a hint reads `친구를 태그하면 담당자로 지정할 수 있습니다.` / `Tag friends to assign them.` (`duty.todo.labels.assigneeTagHint`, iOS `Todo/todo.field.assigneeTagHint`). The detail view's toggles already offered only participants (D5) and are unchanged. The backend is unchanged: a member tagged and assigned in the same save still gets only `TODO_ASSIGNED` (§4.2). |
| D10 | Tagged people stay listed | Decided 2026-11-30. An assignee is still a tag, so every chip list that shows tags keeps them, badged with the check (D7). They are never removed or deduped out of the tags, whoever is viewing. **Card on a to-do tagged to you:** the author chip leads, with the author styling (web `isOwner`, iOS `isAuthor`) and the badge when the author is assigned. The other tagged people follow, the same as the owner's card: the assignees first, then the remaining tags, each person once, with the same 2 visible and "+N". You are left out of the card (your own assignment shows only in the detail view). **Detail:** the "태그된 친구" row lists every tag, the viewer included, and badges the assignees. The backend already sends every tag to a tagged viewer (`TodoResponse.from` maps `todo.tags` without a viewer filter), and nothing in this document hides them (D5), so it is unchanged. |
| D8 | Notifications | New type `TODO_ASSIGNED`. Whenever an actor makes **another** member an assignee who was not assigned before, that member gets `TODO_ASSIGNED` with the actor as sender. This covers the owner through the form, the owner through the detail view, and a tagged member through the detail view (including assigning the owner). A member who gets `TODO_ASSIGNED` gets **no** `TODO_TAGGED` from the same request. Assigning yourself and unassigning anyone send nothing. |

### Decisions made while writing this plan (implementation-level, binding)

| # | Topic | Decision | Reason |
|---|---|---|---|
| P1 | Assignment endpoint response | `PUT`/`DELETE /api/todos/{id}/assignees/{memberId}` return **200 with the updated `TodoResponse`** for the caller. | The status endpoints already return the todo. iOS `performMutation` and web `DutyView.applyTodoUpdate` can patch it in without refetching. |
| P2 | Error statuses | Follow the existing todo conventions. A caller who is not the owner or a tagged member gets `IllegalArgumentException`, which is 400 `common.badRequest` (the same as `verifyStatusChangePermission`). An unknown target member gets `IllegalArgumentException("Member not found")`, which is 400. A target who is not a participant gets `BadRequestException("todo.assignee.notParticipant")`, which is 400 with that code. A non-friend in `assigneeIds` gets the existing 403 `todo.tag.notFriend`. | Consistency with the existing tag and status endpoints. |
| P3 | Duplicate-create shortcut | `addTodo` already returns an existing todo with the same status, title and content without syncing tags. It does the same for assignees, so they are ignored on that path. | This keeps today's behavior. |
| P4 | Assignee order | Owner first (when `ownerAssigned`), then tagged assignees ordered by `TodoTag.id` ascending, with a null id last. | Deterministic across platforms. |
| P5 | Assignee pickers | A **new** shared picker component per platform: web `TodoAssigneePicker.vue`, iOS `TodoAssigneePicker`. It is a wrap of toggle pills with no search, used both by the form (local selection) and by the detail view (immediate API call). `FriendTagSelector` and `DPFriendTagSelector` are **not** modified. | Those selectors are shared with schedules, and their copy and ids are hardwired to tags. |
| P6 | "Me" label | The current member's own pill reads **나 / Me** (no name), in both the form and the detail view. | |
| P7 | Notification copy | Mirror the sibling `todoTagged` templates per platform, including the word `TODO` and the platform's quote style (web `[...]`, iOS `"..."`). See §4.3. | Existing notification templates keep `TODO` (`SharedCopyStyleTests`). |
| P8 | Offline (iOS) | An offline create is allowed only when `assigneeIds` is empty, the same rule as tags. Assignment toggles are online-only, like `leaveTag`. | No offline update path exists today. |
| P9 | Feedback on toggle | Web: no success toast for a detail toggle (the pill state is the feedback). Failure shows `showError(resolveApiErrorMessage(...))`. iOS: `.success` haptic only after the call returns, `.error` on failure, `.warning` when offline. No press haptic. | AGENTS.md haptic rules. |

---

## 2. Data model

### 2.1 Migration

Create `src/main/resources/db/migration/v2/V2.2.62__todo_assignees.sql`. First re-check that `V2.2.61__member_activity_timestamps.sql` is still the highest. If a higher version exists, use the next free one and update this line. Versioned migrations are immutable once created.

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

Add `assigneeIds: List<Long>? = null` after `tagFriendIds`.

- The list may contain the owner's own id. Duplicates are ignored.
- Each non-owner id must be an existing member (otherwise 400 `common.badRequest`, from `Member not found`) and a friend of the owner (otherwise 403 `todo.tag.notFriend`). The friend check is skipped when that member is already tagged, the same as tags today.
- Effective tags = `tagFriendIds ∪ (assigneeIds − ownerId)`.

**Create:** `null` and `[]` both mean no assignees.

**Update matrix** (`T` = `tagFriendIds`, `A` = `assigneeIds`):

| T | A | Result |
|---|---|---|
| null | null | Tags and assignees are unchanged. |
| list | null | Tags are synced to `T`. Retained tags keep their `assigned` flag, and removed tags lose it. `ownerAssigned` is unchanged. Released iOS builds depend on this row. |
| null | list | Missing non-owner assignees are added as tags. No tag is removed. Assignees are then set **exactly** to `A`: `ownerAssigned = ownerId ∈ A`, and each tag gets `assigned = member ∈ A`. |
| list | list | Tags are synced to `T ∪ (A − owner)`, then assignees are set exactly to `A`. |

### 3.2 Participant assignment endpoints

```
PUT    /api/todos/{id}/assignees/{memberId}   → 200 TodoResponse
DELETE /api/todos/{id}/assignees/{memberId}   → 200 TodoResponse
```

- **Caller:** the owner or a currently tagged member. Anyone else gets 400 `common.badRequest` (P2). A todo that doesn't exist behaves exactly like the existing tag endpoints.
- **Target:** `memberId` must exist (otherwise 400 `common.badRequest`) and be the owner or a currently tagged member (otherwise 400 `todo.assignee.notParticipant`).
- `PUT` sets the owner's `ownerAssigned` or the tag row's `assigned`. `DELETE` clears it. Both are idempotent.
- `PUT` publishes `TODO_ASSIGNED` to the target only when the target is not the caller **and** was not already assigned. `DELETE` never notifies.
- Neither call changes `position` or `tagOrder`. Never call `bumpTodoToTopOfStatus` or `topPositionForViewer` here.
- Response: `TodoResponse` built for the caller (viewer = caller).

### 3.3 `TodoResponse` (every endpoint that returns todos)

Add two fields after `tags`:

```kotlin
val assignees: List<MemberPreviewDto> = listOf(),
val isAssignedToMe: Boolean = false,
```

- `assignees` is ordered by P4.
- `isAssignedToMe` is `true` when the viewer is the owner and `ownerAssigned` is set, or when the viewer's tag row has `assigned`.
- **`tags` still lists every tagged member, assignees included.** Released clients keep showing everyone. New clients display `tags − assignees` as tags.

Endpoints affected (all in `TodoController`): `GET /api/todos`, `/completed`, `/board`, `/status/{status}`, `/calendar`, `/due`, `/overdue`, `POST /api/todos`, `PUT /{id}`, `PATCH /{id}/status`, `/{id}/complete`, `/{id}/reopen`, and the two new endpoints.

### 3.4 New error code

`todo.assignee.notParticipant`:
- ko `이 할 일에 참여 중인 사람만 담당자로 지정할 수 있습니다.`
- en `Only people on this to-do can be assigned.`

It is added to web `apiErrors.todo` and iOS `Errors.xcstrings`. The backend has no message files.

---

## 4. Notifications

### 4.1 Backend

- `NotificationType.TODO_ASSIGNED`, inserted right after `TODO_TAGGED`. The type column is `VARCHAR(50)` with no DB enum constraint, so no migration is needed.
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
- APNs: `titledAlert(actor, title, "todoAssigned")`, which produces loc-key `notifications.items.todoAssigned` with `[actor, title]`, or `notifications.items.todoAssignedFallback` with `[title]` when there is no actor.

### 4.2 When it fires (exhaustive)

| Path | Recipients |
|---|---|
| Create with `assigneeIds` | Each non-owner assignee. These get no `TODO_TAGGED`. |
| Update with `A ≠ null` | Each non-owner member whose `assigned` went false → true, including a new tag created by this request (no `TODO_TAGGED` for them). A new tag that is not an assignee still gets `TODO_TAGGED` as today. |
| `PUT /assignees/{memberId}` | The target, if target ≠ caller and it was not already assigned. The target can be the owner. |
| `DELETE /assignees/{memberId}`, self-assign, owner self-assign | Nobody. |

### 4.3 Copy (exact strings)

**Web** (`notifications.items.*.v1`, sibling `todoTagged` style):

| Key | ko | en |
|---|---|---|
| `todoAssigned.v1` | `{actorName}님이 [{todoTitle}] TODO의 담당자로 지정했습니다.` | `{actorName} assigned you to TODO [{todoTitle}].` |
| `todoAssignedFallback.v1` | `[{todoTitle}] TODO의 담당자로 지정되었습니다.` | `You were assigned to TODO [{todoTitle}].` |

**iOS**: `notifications.items.todoAssigned` and `notifications.items.todoAssignedFallback`, with **identical values** in both `Resources/Localizable.xcstrings` (APNs) and `Resources/Notifications.xcstrings`:

| Key | ko | en |
|---|---|---|
| `notifications.items.todoAssigned` | `%@님이 "%@" TODO의 담당자로 지정했습니다.` | `%@ assigned you to TODO "%@".` |
| `notifications.items.todoAssignedFallback` | `"%@" TODO의 담당자로 지정되었습니다.` | `You were assigned to TODO "%@".` |

Use the same placeholder form (`%@` or positional) that the sibling `todoTagged` entry uses in each catalog.

---

## 5. WP-B: Backend

**Owner files (exclusive):**
- the migration
- `todo/domain/entity/Todo.kt`, `TodoTag.kt`
- `todo/domain/dto/TodoRequest.kt`, `TodoResponse.kt`
- `todo/service/TodoService.kt`, `todo/controller/TodoController.kt`
- `notification/domain/enums/NotificationType.kt`, `notification/event/NotificationEvents.kt`, `notification/event/NotificationEventListener.kt`, `notification/domain/payload/NotificationPayload.kt`, `notification/service/NotificationPayloadCodec.kt`
- `push/apns/service/ApnsPushService.kt`
- `src/docs/asciidoc/index.adoc`
- the corresponding tests under `src/test/...`

`<pkg>` = `src/main/kotlin/com/tistory/shanepark/dutypark`.

### 5.1 RED: write these tests first

`todo/domain/entity/TodoEntityTest.kt`:
- `setAssigned on owner toggles ownerAssigned`
- `setAssigned on tagged member toggles tag flag`
- `setAssigned on non participant throws notParticipant`
- `assignedMembers orders owner first then tags by id`

`todo/service/TodoServiceTest.kt` (Mockito, follow the existing helpers `memberWithId`, `otherMember`, `createTodo`, `ReflectionTestUtils.setField`):
- `addTodo with assigneeIds tags non owner assignees and marks them assigned`
- `addTodo with own id in assigneeIds sets ownerAssigned`
- `addTodo publishes TodoAssignedEvent and no TodoTaggedEvent for assignees`
- `addTodo publishes TodoTaggedEvent only for non assignee tags`
- `addTodo rejects non friend assignee with todo.tag.notFriend`
- `editTodo with tags only keeps assigned flag on retained tags` (matrix row 2)
- `editTodo with tags only drops assignment of removed tag`
- `editTodo with assignees only adds missing tags and sets assignees exactly` (row 3)
- `editTodo with both syncs union and sets assignees exactly` (row 4)
- `editTodo promoting existing tag to assignee publishes TodoAssignedEvent`
- `editTodo with null assigneeIds leaves ownerAssigned unchanged`
- `assign by owner to tagged member sets flag and notifies`
- `assign by tagged member to owner sets ownerAssigned and notifies owner`
- `assign by tagged member to another tagged member notifies target`
- `assign self does not notify`
- `assign already assigned is idempotent and does not notify`
- `unassign clears flag keeps tag and does not notify`
- `assign by non participant throws IllegalArgumentException`
- `assign to non participant throws todo.assignee.notParticipant`
- `assign does not change position or tag order`
- `untagSelf removes assignment with tag`

`todo/controller/TodoControllerTest.kt` (RestDocs, `makeThemFriend`, `.withAuth`):
- `assign and unassign endpoints` (documents `todos/assign` and `todos/unassign`; asserts 200 and the body's `assignees` and `isAssignedToMe`)
- `assign by stranger returns 400`
- `assign non participant returns 400 todo.assignee.notParticipant`
- `create with assigneeIds returns assignees and tags include them`
- `board response includes assignees for tagged viewer`

Also:
- `notification/event/NotificationEventListenerTest.kt`: `handleTodoAssigned uses todo payload and todo url`, mirroring the `handleTodoTagged` test.
- `notification/service/NotificationPayloadCodecTest.kt`: a `TodoAssignedPayload` round-trip.
- `push/apns/service/ApnsPushServiceTest.kt`: `TODO_ASSIGNED uses todoAssigned loc key and args` and the fallback without an actor.
- `member/block/service/BlockServiceIntegrationTest.kt`: `block removes todo assignment with tags`, next to the existing "block removes todo tags in both directions".

Confirm each fails for the intended reason (missing symbol, wrong value), not because of a broken fixture.

### 5.2 Entities

`Todo.kt`:
- Add a body property (not a constructor parameter; tests build `Todo(...)` positionally):
  ```kotlin
  @Column(name = "owner_assigned", nullable = false)
  var ownerAssigned: Boolean = false
  ```
- Add methods:
  ```kotlin
  fun isAssigned(member: Member): Boolean =
      if (member.id == this.member.id) ownerAssigned
      else tags.any { it.member.id == member.id && it.assigned }

  fun assignedMembers(): List<Member> = buildList {
      if (ownerAssigned) add(member)
      addAll(tags.filter { it.assigned }.sortedBy { it.id ?: Long.MAX_VALUE }.map { it.member })
  }

  /** Returns true when the flag actually changed. */
  fun setAssigned(target: Member, assigned: Boolean): Boolean {
      if (target.id == member.id) {
          if (ownerAssigned == assigned) return false
          ownerAssigned = assigned
          return true
      }
      val tag = tags.find { it.member.id == target.id }
          ?: throw BadRequestException("todo.assignee.notParticipant")
      if (tag.assigned == assigned) return false
      tag.assigned = assigned
      return true
  }
  ```

`TodoTag.kt`, a body property:

```kotlin
@Column(name = "assigned", nullable = false)
var assigned: Boolean = false
```

### 5.3 DTOs

- `TodoRequest`: `val assigneeIds: List<Long>? = null` after `tagFriendIds`.
- `TodoResponse`: the two fields from §3.3. In `from(...)`:
  ```kotlin
  assignees = todoEntity.assignedMembers().map { it.toMemberPreviewDto() },
  isAssignedToMe = todoEntity.isAssigned(viewer),
  ```
  `tags` mapping stays exactly as is. This uses already-fetched associations, so the read query count is unchanged (`TodoReadQueryIntegrationTest` must stay green).

### 5.4 `TodoService`

**1. `addTodoTagToTodo` / `addTagToTodo(todo, friend, actor)`:** add a parameter `notifyTagged: Boolean = true` and call `publishTodoTaggedEvent` only when it is true. Everything else is unchanged.

**2. `syncTodoTags(todo, ids, actor)`:** add a parameter `suppressTaggedFor: Set<Long> = emptySet()` and pass `notifyTagged = friendId !in suppressTaggedFor` to `addTagToTodo`.

**3. New private helper `applyAssignees`:**
```kotlin
private fun applyAssignees(todo: Todo, assigneeIds: Set<Long>, actor: Member, auditActor: AuditActor) {
    // owner
    if (todo.setAssigned(todo.member, todo.member.id in assigneeIds)) auditAssignment(todo, todo.member, todo.ownerAssigned, auditActor)
    // tags
    todo.tags.toList().forEach { tag ->
        val target = tag.member
        val wasAssigned = tag.assigned
        if (todo.setAssigned(target, target.id in assigneeIds)) {
            auditAssignment(todo, target, tag.assigned, auditActor)
            if (!wasAssigned && tag.assigned && target.id != actor.id) publishTodoAssignedEvent(todo, actor, target)
        }
    }
}
```
- The audit-actor type is `AuditActor` (`common.logging`), produced by `loginMember.toAuditActor()`.
- `auditAssignment` calls `log.auditEventAfterCommit(if (assigned) "todo.assigned" else "todo.unassigned", actor, todoTarget(todo), mapOf("assigneeMemberId" to target.id))`.

**4. Helper `ensureTagged`:**
```kotlin
private fun ensureTagged(todo: Todo, memberIds: Collection<Long>, auditActor: AuditActor) {
    memberIds.forEach { id ->
        val friend = memberRepository.findById(id).orElseThrow { IllegalArgumentException("Member not found") }
        addTagToTodo(todo, friend, auditActor, notifyTagged = false)
    }
}
```
`addTagToTodo` already returns early when tagged and enforces the friend check.

**5. `addTodo(...)`:** add a parameter `assigneeIds: List<Long> = emptyList()` after `tagFriendIds`. Keep the duplicate shortcut as is (P3). Replace the single `syncTodoTags(todo, tagFriendIds, loginMember.toAuditActor())` call (right after `todoRepository.save(todo)`) with the block below. `todo.member` is `lockedMember`, which has the same id as `member`.
```kotlin
val auditActor = loginMember.toAuditActor()
val assigneeSet = assigneeIds.toSet()
val nonOwnerAssignees = assigneeSet - member.id!!
syncTodoTags(todo, (tagFriendIds + nonOwnerAssignees).distinct(), auditActor, suppressTaggedFor = nonOwnerAssignees)
applyAssignees(todo, assigneeSet, member, auditActor)
```

**6. `editTodo(...)`:** add a parameter `assigneeIds: List<Long>? = null`.
- Change the locked-lookup condition to `if (tagFriendIds != null || assigneeIds != null)`.
- Replace `tagFriendIds?.let { syncTodoTags(todo, it, loginMember.toAuditActor()) }` with:
  ```kotlin
  val auditActor = loginMember.toAuditActor()
  val assigneeSet = assigneeIds?.toSet()
  val nonOwnerAssignees = assigneeSet?.minus(todo.member.id!!) ?: emptySet()
  if (tagFriendIds != null) {
      syncTodoTags(todo, (tagFriendIds + nonOwnerAssignees).distinct(), auditActor, suppressTaggedFor = nonOwnerAssignees)
  } else if (nonOwnerAssignees.isNotEmpty()) {
      ensureTagged(todo, nonOwnerAssignees, auditActor)
  }
  assigneeSet?.let { applyAssignees(todo, it, member, auditActor) }
  ```
- Leave status bump and status events where they are.

**7. `publishTodoAssignedEvent(todo, actor, target)`:** mirrors `publishTodoTaggedEvent` and publishes `TodoAssignedEvent(todo.id, actor.id!!, target.id!!, todo.title)`.

**8. `verifyParticipant(todo, member, operation)`:**
- If `isOwner || isTaggedMember`, return.
- Otherwise log a warning in the same shape as `verifyStatusChangePermission` and throw `IllegalArgumentException("Todo assignment is not allowed")`.

**9. Public endpoints:**
```kotlin
@Transactional
fun assign(loginMember: LoginMember, id: UUID, memberId: Long): TodoResponse = setAssignment(loginMember, id, memberId, true)
@Transactional
fun unassign(loginMember: LoginMember, id: UUID, memberId: Long): TodoResponse = setAssignment(loginMember, id, memberId, false)

private fun setAssignment(loginMember: LoginMember, id: UUID, memberId: Long, assigned: Boolean): TodoResponse {
    val todo = findTodoForTagUpdate(id)
    val member = findMember(loginMember)
    verifyParticipant(todo, member, if (assigned) "assign" else "unassign")
    val target = memberRepository.findById(memberId).orElseThrow { IllegalArgumentException("Member not found") }
    if (todo.setAssigned(target, assigned)) {
        auditAssignment(todo, target, assigned, loginMember.toAuditActor())
        if (assigned && target.id != member.id) publishTodoAssignedEvent(todo, member, target)
    }
    return toResponse(todo, member)
}
```
Copy the transaction annotation style from `tagFriend`.

### 5.5 `TodoController`

- Thread `assigneeIds` through:
  - `addTodo`: `assigneeIds = todoRequest.assigneeIds.orEmpty()`
  - `editTodo`: `assigneeIds = todoRequest.assigneeIds`
- Add, after `untagSelf`:
  ```kotlin
  @PutMapping("/{id}/assignees/{memberId}")
  fun assign(@Login loginMember: LoginMember, @PathVariable id: UUID, @PathVariable memberId: Long): TodoResponse =
      todoService.assign(loginMember, id, memberId)

  @DeleteMapping("/{id}/assignees/{memberId}")
  fun unassign(@Login loginMember: LoginMember, @PathVariable id: UUID, @PathVariable memberId: Long): TodoResponse =
      todoService.unassign(loginMember, id, memberId)
  ```

### 5.6 Notifications

| File | Change |
|---|---|
| `NotificationType.kt` | `TODO_ASSIGNED` after `TODO_TAGGED`. |
| `NotificationEvents.kt` | `TodoAssignedEvent` after `TodoTaggedEvent`. |
| `NotificationPayload.kt` | `TodoAssignedPayload` after `TodoTaggedPayload`. |
| `NotificationPayloadCodec.kt` | `NotificationType.TODO_ASSIGNED -> TodoAssignedPayload::class.java` in `payloadClass` (an exhaustive `when`). |
| `NotificationEventListener.kt` | `handleTodoAssigned(event: TodoAssignedEvent)`, a copy of `handleTodoTagged` with `eventName = "todo_assigned"`, `memberId = event.assignedMemberId`, `type = TODO_ASSIGNED`, `actorId = event.actorId`, and payload `TodoAssignedPayload(actor = actorSnapshot(event.actorId), todoTitle = event.todoTitle)`. Same annotations. |
| `ApnsPushService.kt` | In `localizedAlert`: `NotificationType.TODO_ASSIGNED -> titledAlert(actor, (notificationPayload as? TodoAssignedPayload)?.todoTitle.orEmpty(), "todoAssigned")`. |

Then run `grep -rn "TODO_TAGGED\|TodoTaggedPayload\|TodoTaggedEvent" src/main` and make sure every hit has a `TODO_ASSIGNED` counterpart, or is deliberately tag-only (the `addTagToTodo` publisher).

### 5.7 REST Docs

In `TodoControllerTest`:
- `todoRequestFields()`: add `fieldWithPath("assigneeIds").type(JsonFieldType.ARRAY).optional().description("담당자 회원 ID 목록 (본인 포함 가능, null이면 변경 없음)")`.
- `todoResponseFields(prefix)`: add `subsectionWithPath("${prefix}assignees").description("담당자 목록 (작성자 우선)")` and `fieldWithPath("${prefix}isAssignedToMe").description("조회자가 담당자인지 여부")`.
- New snippets `todos/assign` and `todos/unassign` with `pathParameters(id, memberId)` and `todoResponseFields("")`.

In `src/docs/asciidoc/index.adoc`, after `=== UNTAG SELF`:
```
=== ASSIGN
operation::todos/assign[]

=== UNASSIGN
operation::todos/unassign[]
```
Match the blank-line spacing of the neighboring sections.

### 5.8 Not changed (verify, do not edit)

- `BlockService`, `AccountDeletionDatabaseCleaner`, `TodoRepository` queries, `AttachmentPermissionEvaluator`, `scripts/seed-local-demo-content.sh`.

### 5.9 Verification

```bash
./gradlew test --tests 'com.tistory.shanepark.dutypark.todo.*'
```
```bash
./gradlew test --tests 'com.tistory.shanepark.dutypark.notification.*' --tests 'com.tistory.shanepark.dutypark.push.apns.service.ApnsPushServiceTest' --tests 'com.tistory.shanepark.dutypark.member.block.service.BlockServiceIntegrationTest'
```
```bash
./gradlew test
```

Then, against the dev DB (`(cd dutypark_dev_db && docker compose up -d)`), confirm that the migration applies on the user's running backend at `:8080`. Never restart it yourself. If it is not running, report that the migration was not exercised against MySQL.

---

## 6. WP-W: Web

**Owner files (exclusive), all under `frontend/src/`:**
- `types/index.ts`, `api/todo.ts`
- `components/duty/TodoAddModal.vue`, `components/duty/TodoDetailModal.vue`
- `components/todo/KanbanCard.vue`, new `components/todo/TodoAssigneePicker.vue`
- `views/todo/TodoBoardView.vue`, `views/duty/DutyView.vue`
- `utils/formDismissal.ts`
- `notifications/renderers/v1.ts`, `notifications/renderers/index.ts`
- `i18n/messages/ko.ts`, `i18n/messages/en.ts` (only the keys listed in §6.9)
- the tests next to each of these

### 6.1 RED: write these tests first (vitest)

- `utils/formDismissal.test.ts`: the fixture gains `assigneeIds: [2]`. New case: `assignee changes make the todo draft dirty`.
- `components/todo/TodoAssigneePicker.test.ts` (host renderer `src/test/hostRenderer.ts`):
  - `renders candidates in given order with me label`
  - `click emits toggle with next state`
  - `v-model mode emits update:modelValue`
  - `disabled pills do not emit`
  - `pressed pills expose aria-pressed true`
- `components/duty/TodoDetailModal.behavior.test.ts`:
  - The fixture gains `assignees: [], isAssignedToMe: false`. Add `TodoAssigneePicker` to the null-component mocks.
  - New cases: `owner viewer sees assignee picker with participants`, `tagged viewer sees owner and other tags as participants`, `edit mode splits tags and assignees`.
- `components/duty/TodoAddModal.test.ts` (raw source): asserts `<TodoAssigneePicker` appears before `<FriendTagSelector`, and that `assigneeIds` is in the save emit.
- `components/todo/KanbanCard.test.ts` (raw): asserts the assignee branch uses `todo.assignees`.
- `utils/notificationFormatter.test.ts`: add `todoAssigned` and `todoAssignedFallback` to `templates`, `TODO_ASSIGNED` to `supportedTypes`, and a case row mirroring `TODO_TAGGED`.
- `notifications/systemIcon.test.ts`: add `TODO_ASSIGNED` to the member-avatar types.
- `api/todo.test.ts`: `assign uses PUT assignees path and returns todo` and `unassign uses DELETE`.

### 6.2 Types: `types/index.ts`

- `Todo`, after `tags`:
  ```ts
  assignees: TodoTagMember[]
  isAssignedToMe: boolean
  ```
- `TodoCreateRequest` and `TodoUpdateRequest`: `assigneeIds?: number[]` after `tagFriendIds`.
- `NotificationType` union: `'TODO_ASSIGNED'` after `'TODO_TAGGED'`.
- `TodoAssignedPayloadV1 extends ActorNotificationPayloadV1 { todoTitle: string }`.
- `NotificationPayloadByTypeV1`: `TODO_ASSIGNED: TodoAssignedPayloadV1`.
- `NotificationPayloadByTypeV0`: `TODO_ASSIGNED: UnknownNotificationPayloadV0`.

### 6.3 API: `api/todo.ts`

Add to `todoApi`, next to `untagSelf`:
```ts
async assign(id: string, memberId: number): Promise<Todo> {
  const response = await apiClient.put<Todo>(`/todos/${id}/assignees/${memberId}`)
  return response.data
},
async unassign(id: string, memberId: number): Promise<Todo> {
  const response = await apiClient.delete<Todo>(`/todos/${id}/assignees/${memberId}`)
  return response.data
},
```
Match the existing return style in the file. Add `assigneeIds?: number[]` to `LegacyTodoRequest` only if type-check requires it.

### 6.4 `components/todo/TodoAssigneePicker.vue` (new)

```ts
export interface AssigneeCandidate { id: number; name: string; hasProfilePhoto?: boolean; profilePhotoVersion?: number }
props: {
  candidates: AssigneeCandidate[]      // already ordered by caller
  modelValue?: number[]                // selected ids (form mode)
  selectedIds?: number[]               // selected ids (detail mode; used when modelValue undefined)
  currentMemberId?: number | null      // pill for this id reads t('duty.todo.labels.me')
  disabled?: boolean
}
emits: {
  'update:modelValue': [ids: number[]]
  toggle: [payload: { memberId: number; assigned: boolean }]
}
```

- **Rendering:** a `flex flex-wrap gap-2` list of `<button type="button">` pills. Each pill holds a `ProfileAvatar` (size matching `MemberTagChips` compact) and a label.
  - `aria-pressed` is the selected state, and `:disabled="disabled"`.
  - The label is `candidate.id === currentMemberId ? t('duty.todo.labels.me') : candidate.name`.
- **Selected style:** reuse the accent tokens that `MemberTagChips` uses for `tone="accent"`. Unselected uses the neutral tone. Use theme tokens only, so light and dark both work.
- **Click:** compute `next = !selected`, emit `toggle({ memberId, assigned: next })`, and when `modelValue !== undefined` also emit `update:modelValue` with the id added or removed. Keep the given order and do not sort.
- No search, no confirm, no clear-all.

### 6.5 `TodoAddModal.vue`

- New prop `currentMemberId?: number | null`, default `null`.
- State: `const assigneeIds = ref<number[]>([])`. Add it to `emptyDraft()`, the open-watcher reset, `handleClose` and the post-save reset, everywhere `tagFriendIds` is reset.
- `hasUnsavedChanges()` passes `assigneeIds: assigneeIds.value`.
Superseded on 2026-11-30 by D9 (tag-first). The current rule:
- `assigneeCandidates` (computed): `[{ id: currentMemberId, name: '' }]` when `currentMemberId != null`, followed by the tagged friends in `tagFriendIds` order (the order they were tagged).
- `FriendTagSelector :friends` gets every friend. Assigning does not touch `tagFriendIds`.
- `watch(tagFriendIds, (ids, previous) => …)` removes from `assigneeIds` every id that was just untagged. Unassigning never changes the tags.
- Template: the friend-tag section (`v-if="friends.length > 0 || tagFriendIds.length > 0"`) comes **before** the assignee section, both with the same wrapper class:
  ```html
  <div v-if="assigneeCandidates.length > 0" class="todo-add-modal-side-section">
    <label class="form-label">{{ t('duty.todo.fields.assignees') }}</label>
    <TodoAssigneePicker v-model="assigneeIds" :candidates="assigneeCandidates" :current-member-id="props.currentMemberId" />
    <p v-if="showsAssigneeTagHint" class="mt-1 text-xs text-dp-text-muted">{{ t('duty.todo.labels.assigneeTagHint') }}</p>
  </div>
  ```
  `showsAssigneeTagHint` is `friends.length > 0 && tagFriendIds.length === 0`.
- Save emit sends every tag in `tagFriendIds` (assignees included) and `assigneeIds`.
- Save emit adds `assigneeIds: assigneeIds.value.length ? [...assigneeIds.value] : undefined`.

### 6.6 `TodoDetailModal.vue`

**New props and emits:**
- Prop `currentMemberId?: number | null` (default `null`).
- Emit `'assignment-toggle': [payload: { todoId: string; memberId: number; assigned: boolean }]`.

**Edit-mode state:**
- Add `editAssigneeIds = ref<number[]>([])`.
- Initialization, everywhere `editTagFriendIds` is initialized (`hasUnsavedEditChanges`, the open watcher, the deep `props.todo` watcher, `enterEditMode`, `cancelEdit`):
  ```ts
  const assigneeIdsOf = (todo) => todo.assignees.flatMap(a => a.id == null ? [] : [a.id])
  editAssigneeIds.value = assigneeIdsOf(props.todo)
  editTagFriendIds.value = props.todo.tags.flatMap(t => t.id == null ? [] : [t.id])
  ```
  Extract this into one local function so the five sites stay identical. (D9: the tags keep every assignee; before 2026-11-30 the editor removed assignees from the tag list.)
- `hasUnsavedEditChanges` passes `assigneeIds` to both drafts.
- `saveEdit` emits `assigneeIds: [...editAssigneeIds.value]` (always sent, like `tagFriendIds`).

**Edit-mode UI** (owner only, the existing `!isTagged` gating). Superseded on 2026-11-30 by D9; the current rule:
- The friend-tag selector (every friend) comes first, then the assignee section with the same hint as the add modal:
  ```html
  <div v-if="editAssigneeCandidates.length > 0">
    <label class="form-label">{{ t('duty.todo.fields.assignees') }}</label>
    <TodoAssigneePicker v-model="editAssigneeIds" :candidates="editAssigneeCandidates" :current-member-id="props.currentMemberId" />
  </div>
  ```
- `editAssigneeCandidates`: me (`currentMemberId`), then the members in `editTagFriendIds` order: the to-do's tags as the response lists them, then newly tagged friends in the order they were tagged. A tag that is no longer a friend is named from `props.todo.tags`, so it stays assignable while it is tagged.
- The same untag watch as the add modal removes untagged members from `editAssigneeIds`.

**View-mode people block** (replace the current owner/tags block):
1. When `isTaggedTodo`: the existing "작성자" row (`taggedOwnerMembers`) stays as is.
2. A "담당자" row, always shown:
   - Label `t('duty.todo.labels.assignees')`.
   - `<TodoAssigneePicker :candidates="participantCandidates" :selected-ids="assignedIds" :current-member-id="props.currentMemberId" :disabled="!props.canChangeStatus || props.statusChangePending" @toggle="p => emit('assignment-toggle', { todoId: todo.id, ...p })" />`
   - `participantCandidates`:
     - the owner first: when the viewer is the owner (`!isTagged`), `{ id: currentMemberId, ... }`; otherwise `taggedByMember`, skipped if its id is null;
     - then `todo.tags` in response order, skipping null ids.
   - `assignedIds` = `todo.assignees` ids.
   - When `currentMemberId` is null and the viewer is the owner, omit the owner pill.
3. A "태그된 친구" row (`t('duty.todo.labels.taggedFriends')`): `MemberTagChips` of **every** `todo.tags` entry, with `isAssignee` set for the ids in `assignedIds` (D10; before 2026-11-30 this row left the assignees out, so an assigned member vanished from it). Hide it when the list is empty. Tagged viewers also see the other tags; this is intended (D5).

The footer is unchanged: untag-self, edit, delete and report keep their current gating.

### 6.7 Parents

**`views/todo/TodoBoardView.vue`:**
- `const authStore = useAuthStore()` and `const currentMemberId = computed(() => authStore.user?.id ?? null)`.
- Pass `:current-member-id="currentMemberId"` to `TodoAddModal` and `TodoDetailModal`.
- `handleAddTodo` passes `assigneeIds: data.assigneeIds`. `handleUpdateTodo` passes `assigneeIds: data.assigneeIds`.
- New `handleAssignmentToggle({ todoId, memberId, assigned })`:
  - same structure as `handleUpdateTodo`: return early if `pendingStatusTodoIds` has it, add, then `try { assigned ? await todoApi.assign(todoId, memberId) : await todoApi.unassign(todoId, memberId); await loadBoard(); re-find selectedTodo by id } catch (e) { console.error(e); showError(resolveApiErrorMessage(e, { fallbackKey: 'duty.todo.messages.assignFailed' }, t)) } finally { delete }`;
  - no success toast;
  - bind it with `@assignment-toggle="handleAssignmentToggle"`.

**`views/duty/DutyView.vue`:**
- `mapToLocalTodo` copies `assignees: apiTodo.assignees ?? []` and `isAssignedToMe: apiTodo.isAssignedToMe ?? false`.
- Pass `:current-member-id="loggedInUserId"` (the existing auth-store id) to `TodoDetailModal`.
- `handleTodoUpdate` passes `assigneeIds: data.assigneeIds`.
- New `handleTodoAssignmentToggle`: same pending pattern as `handleTodoUpdate`; `const updated = assigned ? await todoApi.assign(...) : await todoApi.unassign(...)`, then `applyTodoUpdate(updated)`. Failure uses the same `showError(resolveApiErrorMessage(...assignFailed...))`.

**`utils/formDismissal.ts`:**
- `TodoDismissalDraft.assigneeIds: readonly number[]`.
- `hasUnsavedTodoChanges` adds `|| !sameValuesAsSet(initialDraft.assigneeIds, draft.assigneeIds)`.

### 6.8 `components/todo/KanbanCard.vue`

Superseded on 2026-11-29 (see D7). The card has no assignee row or label.
- One chip list (D10): on a to-do tagged to the viewer, the author first (`isOwner`, badged when assigned); then the assignees other than the signed-in member and the author; then the remaining tags without the signed-in member; each person once, with a max of 2 visible and "+N". Before 2026-11-30 a tagged viewer's card showed only the author.
- An assigned chip keeps the normal tag chip look and gets a check badge (`MemberTagChips.vue`, `.member-tag-chip--assignee::after`):
  - a 14px circle in `--dp-accent`, at `top: -5px; right: -1px`, with a 2px `--dp-bg-card` ring (`box-shadow`) and `pointer-events: none`;
  - a white lucide check (`M20 6 9 17l-5-5`, stroke 3.5, round caps and joins) at 9×9.
  It must not be clipped and must not touch the avatar or the next chip.
- Its accessible name is `{name}, {duty.todo.fields.assignee}` (singular, "담당자" / "Assignee"), with the same ", " joining as the owner label. The author chip gets the badge when the author is an assignee.
- In the detail view, the "태그된 친구" chips use `tone="neutral"` so that they do not read like the selected assignee pills. In the tagged branch, the owner chip keeps the accent tone and gets the badge when the owner is an assignee.
- The signed-in member's own assignment shows only in the detail view.

### 6.9 i18n (exact keys and values)

| Key | ko | en |
|---|---|---|
| `duty.todo.fields.assignees` | `담당자` | `Assignees` |
| `duty.todo.labels.assignees` | `담당자` | `Assignees` |
| `duty.todo.labels.me` | `나` | `Me` |
| `duty.todo.messages.assignFailed` | `담당자를 변경하지 못했습니다.` | `Failed to update assignees.` |
| `apiErrors.todo.assignee.notParticipant` | §3.4 | §3.4 |
| `notifications.items.todoAssigned.v1` / `todoAssignedFallback.v1` | §4.3 | §4.3 |

- Place each key next to its sibling (`friendTag`, `owner`, `untagFailed`, `tag.notFriend`, `todoTagged`).
- `inquiryHistoryMessages.test.ts` enforces ko/en key parity, and `messageCompilation.test.ts` enforces compilation.

### 6.10 Notification renderer

- `renderers/v1.ts`: `TODO_ASSIGNED` is a copy of the `TODO_TAGGED` renderer using `todoAssigned` and `todoAssignedFallback`.
- `renderers/index.ts`: `TODO_ASSIGNED: { 1: rendererV1<'TODO_ASSIGNED'>(notificationRenderersV1.TODO_ASSIGNED) }`.
- Run `grep -rn "TODO_TAGGED\|todoTagged" frontend/src` and give every non-test hit a counterpart.

### 6.11 Verification

```bash
cd frontend && npx vitest run src/components/todo src/components/duty src/utils src/notifications src/api src/views/todo src/views/duty src/i18n
```
```bash
cd frontend && npm run type-check
```
```bash
cd frontend && npm run build
```
```bash
cd frontend && npm test
```

**Browser check** (headless Playwright, `http://localhost:5173`, signed in as `test@duty.park` / `12345678`; never use demo or seed accounts; do not restart servers). Do every step in **ko and en**, in **light and dark**:
1. Create a todo with 나 + one friend as assignees and another friend as a tag. Confirm that the card's tag chips show the assigned friend with the check badge and the tagged friend without it.
2. Open the detail view. The 담당자 pills show the owner (나) and both friends, with 나 and the first friend pressed. The 태그된 친구 row shows only the second friend.
3. Toggle the second friend on, then off. The pill state follows each toggle without a toast, and the board order does not change.
4. Edit mode: the assignee and tag lists are split correctly. Picking a tagged friend as an assignee removes them from the tag selector. Save and reopen to confirm.
5. Check a mobile width (375px) for the add and detail modals, and the keyboard focus ring on the pills.

If no friend exists for the dev account, report that steps 1–4 were limited to self-assignment. Do not create accounts.

---

## 7. WP-I: iOS

**Owner files (exclusive), all under `ios/`:**
- `Dutypark/Domain/Models/TodoModels.swift`, `Dutypark/Domain/Models/NotificationModels.swift`
- `Dutypark/Features/Todo/*` (`TodoRepository.swift`, `TodoViewModel.swift`, `TodoView.swift`, `TodoModalViews.swift`, new `TodoAssigneePicker.swift`, `Todo.xcstrings`)
- `Dutypark/Features/Notifications/NotificationPresentation.swift`
- `Dutypark/Core/Offline/OfflineOutboxStore.swift`, `Dutypark/Core/Offline/OfflineSyncCoordinator.swift`
- `Dutypark/Features/Calendar/CalendarViewModel.swift` (only the `TodoDTO(` call, if the compiler requires it)
- `Dutypark/Resources/Errors.xcstrings`, `Localizable.xcstrings`, `Notifications.xcstrings`
- the matching `DutyparkTests` files

`Dutypark.xcodeproj` uses file-system synchronized groups (`PBXFileSystemSynchronizedRootGroup`), so a new Swift file under `Dutypark/Features/Todo/` joins the app target without editing `project.pbxproj`.

### 7.1 RED: write these tests first (Swift Testing unless the file is XCTest)

- `DomainContractDecodingTests`:
  - `decodesTodoAssigneesAndFlag`: a JSON with `assignees` and `isAssignedToMe`.
  - The existing `decodesTodoBoardCountsAndNullableDates` must keep passing with `Fixtures/todo-board.json`, which has no assignees. That is the backward-compatibility guard.
- `TodoDraftDirtyStateTests`:
  - `assigneeChangesMakeDraftDirty`
  - `draftFromTodoSplitsTagsAndAssignees`
  - `requestSendsDisjointTagAndAssigneeIDs`
- `TodoViewModelTests`:
  - `setAssignmentPatchesReturnedTodoAndEmitsSuccessAfterRepository`
  - `setAssignmentFailureSetsErrorKeyAndEmitsError`
  - `setAssignmentOfflineIsRejectedWithWarning`
  - Extend `FakeTodoRepository` with `assign` and `unassign`, which record calls and return a configured `TodoDTO`.
- `TodoOfflineTests`:
  - `offlineCreateWithAssigneesIsUnsupported`
  - `offlineCreateWithoutAssigneesStillQueues`
- `OfflineOutboxStoreTests` and `OfflineSyncCoordinatorTests`:
  - `todoRequestRoundTripPreservesAssigneeIds`
  - `normalizedTodoRequestKeepsAssigneeIds`
- `NotificationFeatureTests`:
  - `todoAssignedUsesAssignedTemplate` and its fallback
  - add `.todoAssigned` to `memberNoticesKeepTheirProfileAvatar`
  - add the `todoAssigned` keys to the push loc-key cases (the both-catalogs equality check)
- `TodoMemberTagTests`:
  - `cardShowsAssigneesWhenPresent`
  - `detailParticipantsListOwnerThenTags`

Every other repository double (`TodoCacheIntegrityRepository`, `TodoOfflineRepository`, `TodoFlowRepository`) gains no-op or throwing `assign` and `unassign`, matching each double's `leaveTag` style.

### 7.2 Models: `TodoModels.swift`

`TodoDTO`:
- Add `let assignees: [MemberPreviewDTO]` and `let isAssignedToMe: Bool` after `tags`.
- Add a custom `init(from decoder:)` that decodes every existing field as today (same keys), plus:
  ```swift
  assignees = try container.decodeIfPresent([MemberPreviewDTO].self, forKey: .assignees) ?? []
  isAssignedToMe = try container.decodeIfPresent(Bool.self, forKey: .isAssignedToMe) ?? false
  ```
  Declare a `CodingKeys` enum listing every property. Follow the in-file precedent `TodoCompletedCleanupResponse`.
- Add an explicit memberwise `init(...)` with all existing parameters in their current order, plus `assignees: [MemberPreviewDTO] = []` and `isAssignedToMe: Bool = false` at the end. The ~18 existing `TodoDTO(` call sites then compile unchanged.
- Keep `Encodable` synthesized, so the offline cache writes the new fields.

`TodoRequest`:
- Add `let assigneeIds: [MemberID]?` after `tagFriendIds`.
- Add an init parameter `assigneeIds: [MemberID]? = nil` after `tagFriendIds`.

### 7.3 Repository: `TodoRepository.swift`

Protocol:
```swift
func assign(id: TodoID, memberID: MemberID) async throws -> TodoDTO
func unassign(id: TodoID, memberID: MemberID) async throws -> TodoDTO
```

`TodoAPIRepository` uses the `client.request` overload without a body (APIClient.swift, the overload before the body variant):
```swift
func assign(id: TodoID, memberID: MemberID) async throws -> TodoDTO {
    try await client.request("todos/\(id.uuidString)/assignees/\(memberID)", method: .put)
}
func unassign(id: TodoID, memberID: MemberID) async throws -> TodoDTO {
    try await client.request("todos/\(id.uuidString)/assignees/\(memberID)", method: .delete)
}
```

### 7.4 View model: `TodoViewModel.swift`

`TodoDraft`:
- Add `var assigneeIDs: Set<MemberID> = []`.
- `init(todo:)`:
  ```swift
  taggedFriendIDs = Set(todo.tags.compactMap(\.id))
  assigneeIDs = Set(todo.assignees.compactMap(\.id))
  ```
- `taggedFriendIDs` has a `didSet` that removes from `assigneeIDs` every id that was just untagged (D9).
- `request()`: `tagFriendIds: taggedFriendIDs.sorted(), assigneeIds: assigneeIDs.sorted()`.
- Before 2026-11-30 the draft kept assignees out of `taggedFriendIDs`; D9 replaced that.

`supportsOfflineCreate` adds `&& assigneeIds?.isEmpty != false`.

New method, next to `leaveTag`:
```swift
func setAssignment(_ todo: TodoDTO, memberID: MemberID, assigned: Bool) async -> Bool {
    guard ensureOnlineMutationAllowed() else { return false }
    return await performMutation(errorKey: "todo.error.assign", expectedTodoID: todo.uuid) {
        assigned
            ? try await repository.assign(id: todo.uuid, memberID: memberID)
            : try await repository.unassign(id: todo.uuid, memberID: memberID)
    }
}
```
- `performMutation(errorKey:expectedTodoID:operation:)` takes a non-escaping `() async throws -> TodoDTO`, so no capture list is needed.
- `performMutation` already emits `.success` after the repository returns and `.error` on failure. Add no other haptic.

### 7.5 `TodoAssigneePicker.swift` (new, `Features/Todo/`)

```swift
struct TodoAssigneeCandidate: Identifiable, Equatable { let id: MemberID; let name: String; let hasProfilePhoto: Bool; let profilePhotoVersion: Int64 }
struct TodoAssigneePicker: View {
    let candidates: [TodoAssigneeCandidate]     // caller-ordered
    let selectedIDs: Set<MemberID>
    let accountID: MemberID?                     // this id's pill reads todoLocalized("todo.field.me")
    var disabled: Bool = false
    let onToggle: (MemberID, Bool) -> Void       // (memberID, nextAssigned)
}
```
- Layout: `TodoModalFlowLayout(spacing: DPSpacing.small)` of toggle buttons. Each one is a profile avatar (as in `DPMemberTagChip` `.regular`) plus the name.
- Selected state uses the `DPMemberTagChip` `isAuthor` accent border tokens. Accessibility: `.accessibilityAddTraits(isSelected ? .isSelected : [])` and the label is the name.
- `disabled` applies `.disabled(true)`.
- **Haptics:** none inside the picker. Form selection changes get feedback in the form (§7.6). Detail toggles get `.success` or `.error` from the view model.

### 7.6 Form: `TodoView.swift` (`TodoFormSheet`)

- New stored property `preservedAssignees: [MemberPreviewDTO]` (default `[]`) in the init after `preservedTags`. `TodoCreateModal` passes nothing. The detail edit form passes `currentTodo.assignees`.
- New section immediately **before** the tags section:
  ```swift
  TodoFormSection(title: todoLocalized("todo.field.assignees")) {
      TodoAssigneePicker(candidates: assigneeCandidates, selectedIDs: draft.assigneeIDs, accountID: accountID, disabled: isBusy) { id, assigned in
          if assigned { draft.assigneeIDs.insert(id); draft.taggedFriendIDs.remove(id) } else { draft.assigneeIDs.remove(id) }
      }
  }
  .sensoryFeedback(trigger: draft.assigneeIDs) { old, new in DPFriendTagFeedback.feedback(isEnabled: !isBusy, previous: old, current: new) }
  ```
  Reuse the existing tag-selector feedback rule. Check its exact signature in `DPFriendTagSelector.swift` / `DPButtonStyles.swift`.
- Superseded on 2026-11-30 by D9. The current rule:
  - The tags section comes **before** the assignee section. It lists every friend and every preserved tag; assigning does not change `draft.taggedFriendIDs`.
  - `assigneeCandidates` is `TodoAssigneeCandidates.form(accountID:accountPhoto:taggedIDs:friends:preservedTags:preservedAssignees:)`: the account first, then the tagged members in tag order. A Set holds no order, so iOS tag order is the to-do's tags as it lists them (`preservedTags`), then newly tagged friends in friend order. `preservedAssignees` only supplies the account's photo record.
  - Under the picker, while the tag selector is shown and nothing is tagged, a caption shows `todo.field.assigneeTagHint`.
  - Haptics are unchanged: the picker's section keeps `TodoAssigneeFeedback`, which stays silent when the tags changed too (untagging an assignee), since the tag selector reports that change itself.
- Add `case assignees` to `TodoFormField` only if a scroll target is needed. It is not required.

### 7.7 Card: `TodoView.swift` (`TodoCard`)

Where `let tags = TodoMemberTagAdapter.items(of: todo)` is used:
Superseded on 2026-11-29 (see D7 and §6.8). The rule is the same as on web:
- There is no assignee row or label.
- `TodoMemberTagAdapter.cardItems` (D10): on a to-do tagged to the account, the author first (`isAuthor`, badged when assigned); then the assignees other than the account and the author; then the remaining tags without the account; each person once, with today's visible limit (2) and "+N".
- An assigned chip keeps the plain chip look and gets the same check badge as web (`DPMemberTagChip`, `DPMemberTagBadge`): a 14pt `DPColor.accent` circle, a white bold `checkmark` at 8pt, and a 2pt `DPColor.backgroundCard` ring. It is an overlay offset to the top-right (5pt above, 1pt past the trailing edge), so it does not move the chip's contents. The compact card chip is only 20pt tall, so a badged chip pads its trailing edge to `DPMemberTagBadge.nameClearance` (15pt: the badge and ring's reach into the chip) instead of 5pt, and the badge never covers the end of the name. The web chip is taller, so its name clears the badge without extra padding. The author border rule is unchanged.
- Its accessibility label is `todo.chip.accessibilityLabel` ("%1$@, %2$@") with the singular `todo.field.assignee` as the role. The author chip gets the badge when the author is an assignee.

### 7.8 Detail: `TodoModalViews.swift` (`TodoDetailModal`)

- **Fix first:** the people block in `detailBody` must read `currentTodo`, not the `todo` snapshot, so that toggles show up immediately.
- Replace the owner/tags block with:
  1. When `currentTodo.isTagged`: the existing "작성자" row (`todo.field.owner` + `TodoMemberTagAdapter.detailAuthorItems(of: currentTodo)`, which badges the author when assigned, as on web).
  2. The "담당자" row (`todo.field.assignees`), always shown: a `TodoAssigneePicker` with `participantCandidates`, `selectedIDs = Set(currentTodo.assignees.compactMap(\.id))`, `accountID`, `disabled: statusChangeIsBlocked`.
     - `onToggle` starts `Task { _ = await model.setAssignment(currentTodo, memberID: id, assigned: assigned) }`. On success, also call `await onTodoChanged()`. That matches the calendar refresh, which is a no-op on the board.
     - `participantCandidates`:
       - the owner first: for the owner viewer, `accountID` (skipped if nil); otherwise `currentTodo.taggedByMember`, skipped if its id is nil;
       - then `currentTodo.tags` in order, skipping nil ids.
  3. The "태그된 친구" row (`todo.field.tags`): `TodoMemberTagAdapter.detailTagItems(of: currentTodo)`, every tag with the assignees badged (D10; before 2026-11-30 it left the assignees out). Hide it when the list is empty.
- **Do not** put `model.emitHaptic(` anywhere between `private var secondaryActions` and `private var reportMenu`. The `TodoMemberTagTests` source check forbids it, and this plan adds nothing there.
- The edit form (`TodoFormSheet` call) passes `preservedTags: currentTodo.tags` (unchanged) and `preservedAssignees: currentTodo.assignees`.

### 7.9 Offline

- `OfflineOutboxStore.swift`:
  - `enqueueTodoCreate` and `normalizedEntry` add `assigneeIds?.isEmpty != false` to their guards.
  - `todoRequest(_:)` copies `assigneeIds`.
- `OfflineSyncCoordinator.swift`: `normalizedTodoRequest` copies `assigneeIds`.
- No schema version bump: optional fields decode as nil from old files.

### 7.10 Notifications

- `NotificationModels.swift`: `case todoAssigned`, raw value `"TODO_ASSIGNED"` in both mappings, next to `todoTagged`.
- `NotificationPresentation.swift`: `case .todoAssigned:` is a copy of `.todoTagged` using `notifications.items.todoAssigned` and `notifications.items.todoAssignedFallback`.
- Catalogs: §4.3 keys in both `Localizable.xcstrings` and `Notifications.xcstrings`.

### 7.11 Strings: `Todo.xcstrings` and `Errors.xcstrings`

| Key (table) | ko | en |
|---|---|---|
| `todo.field.assignees` (Todo) | `담당자` | `Assignees` |
| `todo.field.me` (Todo) | `나` | `Me` |
| `todo.error.assign` (Todo) | `담당자를 변경하지 못했습니다.` | `Failed to update assignees.` |
| `todo.assignee.notParticipant` (Errors) | §3.4 | §3.4 |

Mark them `extractionState` the same way their siblings are. `LocalizationCatalogTests`, `TodoLocalizationParityTests`, `APIErrorLocalizationTests` and `SharedCopyStyleTests` must pass.

### 7.12 Verification

Follow AGENTS.md: check memory pressure and booted simulators first, and run only one `xcodebuild test` at a time.

Build:
```bash
cd ios && xcodebuild -project Dutypark.xcodeproj -scheme Dutypark -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

Focused tests while iterating:
```bash
cd ios && xcodebuild -project Dutypark.xcodeproj -scheme Dutypark -destination 'platform=iOS Simulator,name=iPhone 13 mini' -derivedDataPath build CODE_SIGNING_ALLOWED=NO -only-testing:DutyparkTests/TodoViewModelTests -only-testing:DutyparkTests/TodoDraftDirtyStateTests -only-testing:DutyparkTests/TodoMemberTagTests -only-testing:DutyparkTests/TodoOfflineTests -only-testing:DutyparkTests/DomainContractDecodingTests -only-testing:DutyparkTests/OfflineOutboxStoreTests -only-testing:DutyparkTests/OfflineSyncCoordinatorTests -only-testing:DutyparkTests/NotificationFeatureTests -only-testing:DutyparkTests/LocalizationCatalogTests -only-testing:DutyparkTests/SharedCopyStyleTests -only-testing:DutyparkTests/APIErrorLocalizationTests test
```

The full `DutyparkTests` run is done **once, by the integrating (main) agent**, at the end (`-only-testing:DutyparkTests`). Never run `DutyparkUITests`.

Install the verified build on the `iPhone 13 mini` simulator (ios/README.md signed-simulator steps) and on the connected physical iPhone. Report the exact reason if either is blocked. Shut down only simulators you booted.

**Manual check on the simulator** (ko and en, light and dark), signed in to the local dev backend if the build points at it:
- the create form 담당자 section;
- the detail toggles;
- the check-badged assignee chips on the card;
- the TODO_ASSIGNED notification text.

---

## 8. Integration order and parallelism

1. WP-B, WP-W and WP-I start **in parallel** against §3–§4. No WP edits another's files.
2. WP-W and WP-I unit tests do not need the backend. Their browser and simulator checks need WP-B running on `:8080`. The backend is the user's server: if it needs a restart to pick up WP-B, ask the user.
3. Commit each WP locally once it is verified, as a separate commit:
   - `feat: Add todo assignees API and notifications`
   - `feat(web): Add todo assignees`
   - `feat(ios): Add todo assignees`

   Push and PR only on the user's explicit request.
4. The main agent then:
   - reviews the combined diff against this document;
   - runs the full `./gradlew test`, the web `npm test`, type-check and build, and the full `DutyparkTests` once;
   - installs the iOS build;
   - performs the browser check (§6.11).
5. PR (only when asked):
   - open it as a **draft** to `main`;
   - get the real PR number;
   - add exactly one release note following `frontend/src/releaseNotes/README.md`;
   - push, then mark it ready.

---

## 9. Checklists

### 9.1 Backend (WP-B)
- [ ] The migration `V2.2.62__todo_assignees.sql` (or the next free version) is created and applies on dev MySQL.
- [x] `Todo.ownerAssigned`, `TodoTag.assigned`, `isAssigned`, `assignedMembers`, `setAssigned`.
- [x] `TodoRequest.assigneeIds`, `TodoResponse.assignees` / `isAssignedToMe`. `tags` still includes assignees.
- [x] `addTodo` and `editTodo` follow the §3.1 matrix exactly. The duplicate-create shortcut is unchanged.
- [x] `addTagToTodo(notifyTagged)`, `syncTodoTags(suppressTaggedFor)`, `applyAssignees`, `ensureTagged`, `verifyParticipant`, `assign` / `unassign`.
- [x] Assignment never changes position or tag order.
- [x] `TODO_ASSIGNED`: enum, event, payload, codec, listener, APNs. Every hit of the grep in §5.6 is covered.
- [x] Audit events `todo.assigned` and `todo.unassigned`.
- [x] REST Docs fields, `todos/assign` and `todos/unassign` snippets, and the `index.adoc` sections.
- [x] All §5.1 tests exist, failed first, and now pass. `TodoReadQueryIntegrationTest` is green. Full `./gradlew test` is green.

### 9.2 Web (WP-W)
- [x] Types, API `assign` / `unassign`, notification types and payloads.
- [x] `TodoAssigneePicker.vue` (v-model and toggle modes, me label, aria-pressed, disabled).
- [x] Add modal: the assignee section before tags, disjoint lists, `assigneeIds` in the save emit, dirty check. (Superseded by D9: tags first, candidates are the owner and the tagged friends, untag removes the assignment.)
- [x] Detail modal: edit split and save `assigneeIds`; the view-mode 담당자 toggles over participants; the 태그된 친구 row excludes assignees.
- [x] Board and DutyView: `currentMemberId` passed down, toggle handlers, error via `resolveApiErrorMessage`, `mapToLocalTodo` copies the new fields.
- [x] KanbanCard assignee branch.
- [x] i18n keys from §6.9 in ko and en. Renderer and registry entries.
- [x] `npx vitest` focused, `npm run type-check`, `npm run build`, and `npm test` are all green.
- [ ] The browser check (§6.11) is done in ko/en and light/dark. Exactly what was checked is recorded.

### 9.3 iOS (WP-I)
- [x] `TodoDTO` tolerant decoding and the memberwise init with defaults. The old fixture still decodes.
- [x] `TodoRequest.assigneeIds`. The offline guards and request rebuilders updated in all four places.
- [x] Repository `assign` / `unassign` and every test double.
- [x] `TodoDraft.assigneeIDs` split and request. `setAssignment` via `performMutation`.
- [x] `TodoAssigneePicker`. The form section with feedback. Card assignees. The detail block reads `currentTodo`.
- [x] `TODO_ASSIGNED` model and presentation. The catalog keys from §4.3 and §7.11, with both notification catalogs equal.
- [x] The build is green and the focused tests are green.
- [ ] (Main agent) The full `DutyparkTests` run once and is green. Installed on `iPhone 13 mini` and on the physical iPhone, or the exact blocker is reported.

### 9.4 Completion report must state
- What changed per WP.
- Every command run and its result.
- The browser and simulator checks performed (locales and themes).
- What was not verified and why (for example, no friend on the dev account, or the backend not restarted).
- Failures that already existed before this work, kept separate from new ones.

---

## 10. Out of scope

- A "내 담당" filter (D7).
- Different permissions for assignees (D2).
- Assigning by tagged members to non-participants (D5).
- Offline assignment toggles and offline updates (P8).
- Showing assignees on calendar bubbles.
- Changes to the seed script.
- Fixing the existing gaps: unfriending does not remove tags, and `todo_tags` has no unique constraint.
