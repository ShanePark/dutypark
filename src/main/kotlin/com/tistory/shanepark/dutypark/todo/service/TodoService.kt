package com.tistory.shanepark.dutypark.todo.service

import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.attachment.service.AttachmentService
import com.tistory.shanepark.dutypark.common.config.logger
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException
import com.tistory.shanepark.dutypark.common.logging.AuditActor
import com.tistory.shanepark.dutypark.common.logging.auditEventAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditChangeAfterCommit
import com.tistory.shanepark.dutypark.common.logging.auditContext
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.member.service.FriendService
import com.tistory.shanepark.dutypark.notification.event.TodoAssignedEvent
import com.tistory.shanepark.dutypark.notification.event.TodoStatusChangedEvent
import com.tistory.shanepark.dutypark.notification.event.TodoTaggedEvent
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.todo.domain.dto.TodoBoardResponse
import com.tistory.shanepark.dutypark.todo.domain.dto.TodoBulkDeleteResponse
import com.tistory.shanepark.dutypark.todo.domain.dto.TodoCountsResponse
import com.tistory.shanepark.dutypark.todo.domain.dto.TodoResponse
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoStatus
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.springframework.context.ApplicationEventPublisher
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.YearMonth
import java.util.*

@Service
@Transactional
class TodoService(
    private val memberRepository: MemberRepository,
    private val todoRepository: TodoRepository,
    private val attachmentRepository: AttachmentRepository,
    private val attachmentService: AttachmentService,
    private val friendService: FriendService,
    private val eventPublisher: ApplicationEventPublisher,
) {
    private val log = logger()

    @Transactional(readOnly = true)
    fun todoList(loginMember: LoginMember): List<TodoResponse> {
        val member = findMember(loginMember)
        return todoRepository.findAccessibleTodosByStatus(member, TodoStatus.TODO)
            .sortedWith(boardOrderComparator(member))
            .let { toResponses(it, member) }
    }

    @Transactional(readOnly = true)
    fun completedTodoList(loginMember: LoginMember): List<TodoResponse> {
        val member = findMember(loginMember)
        return todoRepository.findAccessibleTodosByStatus(member, TodoStatus.DONE)
            .sortedWith(completedOrderComparator(member))
            .let { toResponses(it, member) }
    }

    @Transactional(readOnly = true)
    fun getBoard(loginMember: LoginMember): TodoBoardResponse {
        val member = findMember(loginMember)
        val allTodos = todoRepository.findAccessibleTodos(member)

        val todoList = mutableListOf<TodoResponse>()
        val inProgressList = mutableListOf<TodoResponse>()
        val doneList = mutableListOf<TodoResponse>()

        allTodos
            .sortedWith(compareBy<Todo>({ it.status.ordinal }).then(boardOrderComparator(member)))
            .let { toResponses(it, member) }
            .forEach { response ->
                when (response.status) {
                    TodoStatus.TODO -> todoList.add(response)
                    TodoStatus.IN_PROGRESS -> inProgressList.add(response)
                    TodoStatus.DONE -> doneList.add(response)
                }
            }

        return TodoBoardResponse(
            todo = todoList,
            inProgress = inProgressList,
            done = doneList,
            counts = TodoCountsResponse(
                todo = todoList.size,
                inProgress = inProgressList.size,
                done = doneList.size,
                total = allTodos.size
            )
        )
    }

    @Transactional(readOnly = true)
    fun getByStatus(loginMember: LoginMember, status: TodoStatus): List<TodoResponse> {
        val member = findMember(loginMember)
        return todoRepository.findAccessibleTodosByStatus(member, status)
            .sortedWith(boardOrderComparator(member))
            .let { toResponses(it, member) }
    }

    fun addTodo(
        loginMember: LoginMember,
        title: String,
        content: String,
        status: TodoStatus? = null,
        dueDate: LocalDate? = null,
        tagFriendIds: List<Long> = emptyList(),
        assigneeIds: List<Long> = emptyList(),
        attachmentSessionId: UUID? = null,
        orderedAttachmentIds: List<UUID> = emptyList(),
    ): TodoResponse {
        val member = findMember(loginMember)
        val targetStatus = status ?: TodoStatus.TODO
        // Keep duplicate detection and creation under the same owner lock so
        // concurrent retries cannot both observe an empty result.
        val lockedMember = memberRepository
            .findMemberWithTeamForUpdate(member.id!!)
            .orElseThrow { IllegalStateException("Member not found") }
        todoRepository
            .findFirstByMemberIdAndStatusAndTitleAndContentOrderByCreatedDateAscIdAsc(
                memberId = lockedMember.id!!,
                status = targetStatus,
                title = title,
                content = content,
            )
            .orElse(null)
            ?.let { existingTodo -> return toResponse(existingTodo, member) }

        val todoLastPosition = todoRepository.findMinPositionByMemberAndStatus(lockedMember, targetStatus)

        val todo = Todo(
            member = lockedMember,
            title = title,
            content = content,
            position = todoLastPosition - 1,
            status = targetStatus,
            completedDate = if (targetStatus == TodoStatus.DONE) java.time.LocalDateTime.now() else null,
            dueDate = dueDate
        )
        todoRepository.save(todo)
        val auditActor = loginMember.toAuditActor()
        val assigneeSet = assigneeIds.toSet()
        val nonOwnerAssignees = assigneeSet - member.id!!
        syncTodoTags(todo, (tagFriendIds + nonOwnerAssignees).distinct(), auditActor, suppressTaggedFor = nonOwnerAssignees)
        applyAssignees(todo, assigneeSet, member, auditActor)
        log.auditEventAfterCommit("todo.created", loginMember.toAuditActor(),
            todoTarget(todo), mapOf("status" to todo.status, "dueDate" to dueDate))

        attachmentService.synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.TODO,
            contextId = todo.id.toString(),
            attachmentSessionId = attachmentSessionId,
            orderedAttachmentIds = orderedAttachmentIds
        )

        return toResponse(todo, member)
    }

    fun editTodo(
        loginMember: LoginMember,
        id: UUID,
        title: String,
        content: String,
        status: TodoStatus? = null,
        dueDate: LocalDate? = null,
        tagFriendIds: List<Long>? = null,
        assigneeIds: List<Long>? = null,
        attachmentSessionId: UUID? = null,
        orderedAttachmentIds: List<UUID> = emptyList()
    ): TodoResponse {
        val member = findMember(loginMember)

        val todo = if (tagFriendIds != null || assigneeIds != null) {
            findTodoForTagUpdate(id)
        } else {
            todoRepository.findById(id)
                .orElseThrow { IllegalArgumentException("Todo not found") }
        }

        verifyOwnership(todo, member, loginMember, "edit")

        val before = mapOf("dueDate" to todo.dueDate, "titleChanged" to false, "contentChanged" to false)
        val titleChanged = todo.title != title
        val contentChanged = todo.content != content
        todo.update(title, content)
        todo.dueDate = dueDate

        val changedStatus = status?.takeIf { it != todo.status }
        if (changedStatus != null) {
            bumpTodoToTopOfStatus(todo, changedStatus, loginMember.toAuditActor())
        }
        val auditActor = loginMember.toAuditActor()
        val assigneeSet = assigneeIds?.toSet()
        val nonOwnerAssignees = assigneeSet?.minus(todo.member.id!!) ?: emptySet()
        if (tagFriendIds != null) {
            syncTodoTags(todo, (tagFriendIds + nonOwnerAssignees).distinct(), auditActor, suppressTaggedFor = nonOwnerAssignees)
        } else if (nonOwnerAssignees.isNotEmpty()) {
            ensureTagged(todo, nonOwnerAssignees, auditActor)
        }
        assigneeSet?.let { applyAssignees(todo, it, member, auditActor) }
        log.auditChangeAfterCommit("todo.updated", loginMember.toAuditActor(), todoTarget(todo), before,
            mapOf("dueDate" to todo.dueDate, "titleChanged" to titleChanged, "contentChanged" to contentChanged))
        if (changedStatus != null) {
            publishTodoStatusChangedEvents(todo, member, changedStatus)
        }

        attachmentService.synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.TODO,
            contextId = todo.id.toString(),
            attachmentSessionId = attachmentSessionId,
            orderedAttachmentIds = orderedAttachmentIds
        )

        return toResponse(todo, member)
    }

    fun updatePosition(loginMember: LoginMember, ids: List<UUID>) {
        val member = findMember(loginMember)

        val indexMap = ids.mapIndexed { index, id -> id to index }.toMap()
        val todos = todoRepository.findAllById(ids).sortedBy { indexMap.getValue(it.id) }

        todos.forEachIndexed { index, todo ->
            verifyOwnership(todo, member, loginMember, "reorder")
            if (todo.status != TodoStatus.TODO) {
                throw IllegalArgumentException("Cannot reorder non-TODO status todo")
            }
            val before = todo.position
            todo.position = index
            log.auditChangeAfterCommit("todo.reordered", loginMember.toAuditActor(), todoTarget(todo),
                mapOf("position" to before), mapOf("position" to todo.position))
        }
    }

    fun updatePositionsByStatus(
        loginMember: LoginMember,
        status: TodoStatus,
        orderedIds: List<UUID>
    ) {
        val member = findMember(loginMember)
        applyViewerOrder(member, status, orderedIds, loginMember.toAuditActor())
    }

    fun deleteTodo(loginMember: LoginMember, id: UUID) {
        val member = findMember(loginMember)
        val todo = todoRepository.findById(id).orElseThrow { IllegalArgumentException("Todo not found") }
        verifyOwnership(todo, member, loginMember, "delete")

        deleteTodoInternal(todo, loginMember.toAuditActor())
    }

    /**
     * Clears completed todos selected from the viewer's board.
     *
     * Owned todos are deleted together with their attachments. For a todo owned by another
     * member, only the viewer's tag is removed. The repository query repeats the DONE and
     * ownership/tag checks so stale, missing, or reopened ids are ignored safely.
     */
    fun deleteCompletedTodos(loginMember: LoginMember, ids: Collection<UUID>): TodoBulkDeleteResponse {
        val member = findMember(loginMember)
        val distinctIds = ids.distinct()
        if (distinctIds.isEmpty()) return TodoBulkDeleteResponse(deletedCount = 0, untaggedCount = 0)

        val completedTodos = todoRepository.findAllByIdAndStatusAndAccessibleByMemberForUpdate(
            ids = distinctIds,
            member = member,
            status = TodoStatus.DONE,
        )

        var deletedCount = 0
        var untaggedCount = 0
        completedTodos.forEach { todo ->
            // Keep these guards even though the query filters by status and accessibility. They
            // protect the mutation if a mocked repository or stale persistence state returns an
            // id that changed before this transaction reached it.
            if (todo.status != TodoStatus.DONE) return@forEach

            if (todo.member.id == member.id) {
                deleteTodoInternal(todo, loginMember.toAuditActor())
                deletedCount++
            } else if (todo.tags.any { it.member.id == member.id }) {
                todo.removeTag(member)
                log.auditEventAfterCommit("todo.untagged", loginMember.toAuditActor(), todoTarget(todo),
                    mapOf("taggedMemberId" to member.id, "reason" to "completed_board_clear"))
                untaggedCount++
            }
        }
        if (deletedCount + untaggedCount > 0) {
            log.auditEventAfterCommit("todo.completed_cleared", loginMember.toAuditActor(),
                target = mapOf("memberId" to member.id),
                details = mapOf("requestedCount" to distinctIds.size, "deletedCount" to deletedCount, "untaggedCount" to untaggedCount))
        }
        return TodoBulkDeleteResponse(deletedCount = deletedCount, untaggedCount = untaggedCount)
    }

    /**
     * Deletes a todo with its attachments, without any ownership check. Callers are responsible
     * for authorization (admin moderation calls this directly). Unlike schedules, the todo context
     * directory is intentionally left untouched, preserving the existing behaviour.
     */
    internal fun deleteTodoInternal(todo: Todo, actor: AuditActor? = null) {
        val attachments =
            attachmentRepository.findAllByContextTypeAndContextId(AttachmentContextType.TODO, todo.id.toString())
        attachments.forEach { attachment ->
            attachmentService.deleteAttachment(attachment, actor = actor, reason = "todo_deleted")
        }

        todoRepository.delete(todo)
        log.auditEventAfterCommit("todo.deleted", actor, todoTarget(todo),
            mapOf("attachmentCount" to attachments.size))
    }

    fun completeTodo(loginMember: LoginMember, id: UUID): TodoResponse {
        val member = findMember(loginMember)

        val todo = todoRepository.findByIdForUpdate(id)
            .orElseThrow { IllegalArgumentException("Todo not found") }

        verifyStatusChangePermission(todo, member, loginMember, TodoStatus.DONE, "complete")

        if (todo.status == TodoStatus.TODO || todo.status == TodoStatus.IN_PROGRESS) {
            bumpTodoToTopOfStatus(todo, TodoStatus.DONE, loginMember.toAuditActor())
            publishTodoStatusChangedEvents(todo, member, TodoStatus.DONE)
        }

        return toResponse(todo, member)
    }

    fun reopenTodo(loginMember: LoginMember, id: UUID): TodoResponse {
        val member = findMember(loginMember)

        val todo = todoRepository.findByIdForUpdate(id)
            .orElseThrow { IllegalArgumentException("Todo not found") }

        verifyStatusChangePermission(todo, member, loginMember, TodoStatus.TODO, "reopen")

        if (todo.status == TodoStatus.DONE) {
            bumpTodoToTopOfStatus(todo, TodoStatus.TODO, loginMember.toAuditActor())
            publishTodoStatusChangedEvents(todo, member, TodoStatus.TODO)
        }

        return toResponse(todo, member)
    }

    fun changeStatus(
        loginMember: LoginMember,
        id: UUID,
        newStatus: TodoStatus,
        orderedIds: List<UUID>
    ): TodoResponse {
        val member = findMember(loginMember)
        val todo = todoRepository.findByIdForUpdate(id)
            .orElseThrow { IllegalArgumentException("Todo not found") }

        verifyStatusChangePermission(todo, member, loginMember, newStatus, "change_status")
        val statusChanged = todo.status != newStatus

        // Change status first, bumping every stakeholder (owner + tagged members)
        // to the top of their own target column so the moved card surfaces on top.
        if (statusChanged) {
            bumpTodoToTopOfStatus(todo, newStatus, loginMember.toAuditActor())
            publishTodoStatusChangedEvents(todo, member, newStatus)
        }

        // Persist the exact order of the actor's target column, if provided.
        if (orderedIds.isNotEmpty()) {
            applyViewerOrder(member, newStatus, orderedIds, loginMember.toAuditActor())
        } else if (!statusChanged) {
            throw IllegalArgumentException("todo.reorder.orderedIds.required")
        }

        return toResponse(todo, member)
    }

    @Transactional(readOnly = true)
    fun getTodosByMonth(loginMember: LoginMember, year: Int, month: Int): List<TodoResponse> {
        val member = findMember(loginMember)
        val yearMonth = YearMonth.of(year, month)
        val startDate = yearMonth.atDay(1)
        val endDate = yearMonth.atEndOfMonth()

        return todoRepository.findAccessibleTodosByDueDateBetween(member, startDate, endDate)
            .sortedWith(dueDateOrderComparator(member))
            .let { toResponses(it, member) }
    }

    @Transactional(readOnly = true)
    fun getTodosByDate(loginMember: LoginMember, date: LocalDate): List<TodoResponse> {
        val member = findMember(loginMember)

        return todoRepository.findAccessibleTodosByDueDate(member, date)
            .sortedWith(boardOrderComparator(member))
            .let { toResponses(it, member) }
    }

    @Transactional(readOnly = true)
    fun getOverdueTodos(loginMember: LoginMember): List<TodoResponse> {
        val member = findMember(loginMember)
        val today = LocalDate.now()

        return todoRepository.findAccessibleOverdueTodos(member, today, TodoStatus.DONE)
            .sortedWith(dueDateOrderComparator(member))
            .let { toResponses(it, member) }
    }

    fun tagFriend(loginMember: LoginMember, todoId: UUID, friendId: Long) {
        val todo = findTodoForTagUpdate(todoId)
        val member = findMember(loginMember)
        val friend = memberRepository.findById(friendId).orElseThrow { IllegalArgumentException("Member not found") }

        verifyOwnership(todo, member, loginMember, "tag_friend")
        addTagToTodo(todo, friend, loginMember.toAuditActor())
    }

    fun untagFriend(loginMember: LoginMember, todoId: UUID, friendId: Long) {
        val todo = findTodoForTagUpdate(todoId)
        val member = findMember(loginMember)
        val friend = memberRepository.findById(friendId).orElseThrow { IllegalArgumentException("Member not found") }

        verifyOwnership(todo, member, loginMember, "untag_friend")
        todo.removeTag(friend)
        log.auditEventAfterCommit("todo.untagged", loginMember.toAuditActor(), todoTarget(todo),
            mapOf("taggedMemberId" to friend.id))
    }

    fun untagSelf(loginMember: LoginMember, todoId: UUID) {
        val todo = findTodoForTagUpdate(todoId)
        val member = findMember(loginMember)
        todo.removeTag(member)
        log.auditEventAfterCommit("todo.untagged", loginMember.toAuditActor(), todoTarget(todo),
            mapOf("taggedMemberId" to member.id, "reason" to "self_removed"))
    }

    /**
     * Sets the assignees of [todoId] to exactly [assigneeIds]. Any participant may do this, and every
     * id must already be a participant; tags are never added or removed.
     */
    fun replaceAssignees(loginMember: LoginMember, todoId: UUID, assigneeIds: List<Long>): TodoResponse {
        val member = findMember(loginMember)
        val todo = findTodoForTagUpdate(todoId)
        verifyAssignmentPermission(todo, member, loginMember)

        val assigneeSet = assigneeIds.toSet()
        val participantIds = todo.tags.mapNotNullTo(mutableSetOf(todo.member.id!!)) { it.member.id }
        // Validate everything before changing anything so a bad id leaves the todo untouched.
        if (!participantIds.containsAll(assigneeSet)) {
            throw BadRequestException("todo.assignee.notParticipant")
        }
        applyAssignees(todo, assigneeSet, member, loginMember.toAuditActor())
        return toResponse(todo, member)
    }

    private fun verifyOwnership(todoEntity: Todo, member: Member, loginMember: LoginMember, operation: String) {
        if (todoEntity.member.id != member.id) {
            log.warn(
                "Todo ownership check denied {}",
                auditContext(
                    mapOf(
                        "actor" to loginMember.toAuditActor(),
                        "todoId" to todoEntity.id,
                        "ownerId" to todoEntity.member.id,
                        "operation" to operation,
                    )
                ),
            )
            throw IllegalArgumentException("Todo is not yours")
        }
    }

    private fun verifyStatusChangePermission(
        todoEntity: Todo,
        member: Member,
        loginMember: LoginMember,
        requestedStatus: TodoStatus,
        operation: String,
    ) {
        if (isOwner(todoEntity, member) || isTaggedMember(todoEntity, member)) {
            return
        }
        log.warn(
            "Todo status change denied {}",
            auditContext(
                mapOf(
                    "actor" to loginMember.toAuditActor(),
                    "todoId" to todoEntity.id,
                    "ownerId" to todoEntity.member.id,
                    "currentStatus" to todoEntity.status,
                    "requestedStatus" to requestedStatus,
                    "operation" to operation,
                )
            ),
        )
        throw IllegalArgumentException("Todo status change is not allowed")
    }

    private fun verifyAssignmentPermission(todoEntity: Todo, member: Member, loginMember: LoginMember) {
        if (isOwner(todoEntity, member) || isTaggedMember(todoEntity, member)) {
            return
        }
        log.warn(
            "Todo assignment denied {}",
            auditContext(
                mapOf(
                    "actor" to loginMember.toAuditActor(),
                    "todoId" to todoEntity.id,
                    "ownerId" to todoEntity.member.id,
                    "operation" to "replace_assignees",
                )
            ),
        )
        throw IllegalArgumentException("Todo assignment is not allowed")
    }

    private fun isOwner(todoEntity: Todo, member: Member): Boolean {
        return todoEntity.member.id == member.id
    }

    private fun isTaggedMember(todoEntity: Todo, member: Member): Boolean {
        return todoEntity.tags.any { it.member.id == member.id }
    }

    /**
     * The order value to place a todo on top of [viewer]'s [status] column. Considers
     * both the viewer's own todos (Todo.position) and the todos the viewer is tagged in
     * (TodoTag.tagOrder), which share a single ordering space on the viewer's board.
     */
    private fun topPositionForViewer(viewer: Member, status: TodoStatus): Int {
        val ownedMin = todoRepository.findMinPositionByMemberAndStatus(viewer, status)
        val taggedMin = todoRepository.findMinTagOrderByMemberAndStatus(viewer, status)
        return minOf(ownedMin, taggedMin ?: ownedMin) - 1
    }

    /**
     * Move [todo] to [newStatus] and place it on top of every stakeholder's target column:
     * the owner via Todo.position and each tagged member via their TodoTag.tagOrder.
     * Tops are captured before the status change so the todo itself is not counted.
     */
    private fun bumpTodoToTopOfStatus(todo: Todo, newStatus: TodoStatus, actor: AuditActor) {
        val previousStatus = todo.status
        val ownerTop = topPositionForViewer(todo.member, newStatus)
        val tagTops = todo.tags.associate { tag ->
            tag.member.id to topPositionForViewer(tag.member, newStatus)
        }
        todo.changeStatus(newStatus, ownerTop)
        log.auditChangeAfterCommit("todo.status_changed", actor, todoTarget(todo),
            mapOf("status" to previousStatus), mapOf("status" to todo.status))
        todo.tags.forEach { tag ->
            tagTops[tag.member.id]?.let { tag.tagOrder = it }
        }
    }

    /**
     * Persist the exact order of [viewer]'s [status] column from [orderedIds]. Each todo
     * must be in [status] and accessible to the viewer; owned todos update Todo.position,
     * tagged todos update the viewer's TodoTag.tagOrder.
     */
    private fun applyViewerOrder(viewer: Member, status: TodoStatus, orderedIds: List<UUID>, actor: AuditActor) {
        val indexMap = orderedIds.mapIndexed { index, id -> id to index }.toMap()
        val todos = todoRepository.findAllById(orderedIds)

        todos.forEach { todo ->
            if (todo.status != status) {
                throw IllegalArgumentException("Todo ${todo.id} is not in $status status")
            }
            setViewerOrder(todo, viewer, indexMap.getValue(todo.id), actor)
        }
    }

    private fun setViewerOrder(todo: Todo, viewer: Member, order: Int, actor: AuditActor) {
        if (todo.member.id == viewer.id) {
            val previousOrder = todo.position
            todo.position = order
            log.auditChangeAfterCommit("todo.reordered", actor, todoTarget(todo),
                mapOf("position" to previousOrder), mapOf("position" to order))
            return
        }
        val tag = todo.tags.find { it.member.id == viewer.id }
            ?: throw IllegalArgumentException("Todo is not yours")
        val previousOrder = tag.tagOrder
        tag.tagOrder = order
        log.auditChangeAfterCommit("todo.reordered", actor,
            todoTarget(todo) + ("viewerId" to viewer.id),
            mapOf("tagOrder" to previousOrder), mapOf("tagOrder" to order))
    }

    private fun ownerScopedSortKey(todo: Todo, viewer: Member): Long {
        return if (todo.member.id == viewer.id) Long.MIN_VALUE else todo.member.id ?: Long.MAX_VALUE
    }

    private fun effectiveOrder(todo: Todo, viewer: Member): Int {
        return if (todo.member.id == viewer.id) {
            todo.position ?: Int.MAX_VALUE
        } else {
            todo.tags.find { it.member.id == viewer.id }?.tagOrder ?: Int.MAX_VALUE
        }
    }

    private fun findMember(loginMember: LoginMember): Member =
        memberRepository.findById(loginMember.id)
            .orElseThrow { IllegalArgumentException("Member not found") }

    private fun findTodoForTagUpdate(id: UUID): Todo =
        todoRepository.findByIdForUpdate(id)
            .orElseThrow { IllegalArgumentException("Todo not found") }

    private fun toResponse(todo: Todo, viewer: Member): TodoResponse {
        val hasAttachments = attachmentService.hasAttachments(
            AttachmentContextType.TODO,
            todo.id.toString()
        )
        return TodoResponse.from(todo, viewer, hasAttachments)
    }

    private fun toResponses(todos: List<Todo>, viewer: Member): List<TodoResponse> {
        if (todos.isEmpty()) return emptyList()
        val contextIdsWithAttachments = attachmentRepository.findContextIdsWithAttachments(
            AttachmentContextType.TODO,
            todos.map { it.id.toString() },
        ).toHashSet()
        return todos.map { todo ->
            TodoResponse.from(todo, viewer, todo.id.toString() in contextIdsWithAttachments)
        }
    }

    private fun syncTodoTags(
        todo: Todo,
        tagFriendIds: List<Long>,
        actor: AuditActor,
        suppressTaggedFor: Set<Long> = emptySet(),
    ) {
        val desiredTagIds = tagFriendIds.distinct()
        val desiredTagSet = desiredTagIds.toSet()

        todo.tags
            .mapNotNull { it.member.id }
            .filterNot(desiredTagSet::contains)
            .forEach { memberId ->
                val member = memberRepository.findById(memberId).orElseThrow { IllegalArgumentException("Member not found") }
                todo.removeTag(member)
                log.auditEventAfterCommit("todo.untagged", actor, todoTarget(todo), mapOf("taggedMemberId" to memberId))
            }

        val existingTagIds = todo.tags.mapNotNull { it.member.id }.toSet()
        desiredTagIds
            .filterNot(existingTagIds::contains)
            .forEach { friendId ->
                val friend = memberRepository.findById(friendId).orElseThrow { IllegalArgumentException("Member not found") }
                addTagToTodo(todo, friend, actor, notifyTagged = friendId !in suppressTaggedFor)
            }
    }

    /** Tags each member without removing anyone; assignees get TODO_ASSIGNED instead of TODO_TAGGED. */
    private fun ensureTagged(todo: Todo, memberIds: Collection<Long>, auditActor: AuditActor) {
        memberIds.forEach { id ->
            val friend = memberRepository.findById(id).orElseThrow { IllegalArgumentException("Member not found") }
            addTagToTodo(todo, friend, auditActor, notifyTagged = false)
        }
    }

    /**
     * Sets the assignees of [todo] to exactly [assigneeIds]. Every non-owner id must already be
     * tagged. Members newly assigned by someone else are notified, the owner included.
     */
    private fun applyAssignees(todo: Todo, assigneeIds: Set<Long>, actor: Member, auditActor: AuditActor) {
        val owner = todo.member
        if (todo.setAssigned(owner, owner.id in assigneeIds)) {
            auditAssignment(todo, owner, todo.ownerAssigned, auditActor)
            if (todo.ownerAssigned && owner.id != actor.id) publishTodoAssignedEvent(todo, actor, owner)
        }
        todo.tags.toList().forEach { tag ->
            val target = tag.member
            val wasAssigned = tag.assigned
            if (todo.setAssigned(target, target.id in assigneeIds)) {
                auditAssignment(todo, target, tag.assigned, auditActor)
                if (!wasAssigned && tag.assigned && target.id != actor.id) publishTodoAssignedEvent(todo, actor, target)
            }
        }
    }

    private fun auditAssignment(todo: Todo, target: Member, assigned: Boolean, actor: AuditActor) {
        log.auditEventAfterCommit(if (assigned) "todo.assigned" else "todo.unassigned", actor, todoTarget(todo),
            mapOf("assigneeMemberId" to target.id))
    }

    private fun addTagToTodo(todo: Todo, friend: Member, actor: AuditActor, notifyTagged: Boolean = true) {
        if (todo.hasTag(friend)) {
            return
        }
        if (!friendService.isFriend(todo.member, friend)) {
            throw ForbiddenException("todo.tag.notFriend")
        }
        // Compute the top of the friend's target column before adding the tag so the
        // freshly-tagged todo lands on top of the friend's board.
        val tagOrder = topPositionForViewer(friend, todo.status)
        todo.addTag(friend)
        todo.tags.find { it.member.id == friend.id }?.tagOrder = tagOrder
        if (notifyTagged) publishTodoTaggedEvent(todo, friend)
        log.auditEventAfterCommit("todo.tagged", actor, todoTarget(todo), mapOf("taggedMemberId" to friend.id))
    }

    private fun publishTodoTaggedEvent(todo: Todo, friend: Member) {
        eventPublisher.publishEvent(
            TodoTaggedEvent(
                todoId = todo.id,
                ownerId = todo.member.id!!,
                taggedMemberId = friend.id!!,
                todoTitle = todo.title
            )
        )
    }

    private fun publishTodoAssignedEvent(todo: Todo, actor: Member, target: Member) {
        eventPublisher.publishEvent(
            TodoAssignedEvent(
                todoId = todo.id,
                actorId = actor.id!!,
                assignedMemberId = target.id!!,
                todoTitle = todo.title
            )
        )
    }

    private fun publishTodoStatusChangedEvents(todo: Todo, actor: Member, newStatus: TodoStatus) {
        val actorId = actor.id ?: return
        val recipientIds = buildSet {
            todo.member.id?.let(::add)
            todo.tags.mapNotNullTo(this) { it.member.id }
        }
            .filterNot { it == actorId }

        recipientIds.forEach { recipientId ->
            eventPublisher.publishEvent(
                TodoStatusChangedEvent(
                    todoId = todo.id,
                    actorId = actorId,
                    recipientMemberId = recipientId,
                    todoTitle = todo.title,
                    newStatus = newStatus
                )
            )
        }
    }

    private fun boardOrderComparator(viewer: Member): Comparator<Todo> {
        // Owned todos (Todo.position) and tagged todos (TodoTag.tagOrder) share one
        // ordering space per column, so both interleave freely by drag-and-drop.
        return compareBy<Todo>({ effectiveOrder(it, viewer) })
            .thenBy { it.createdDate }
            .thenBy { it.id.toString() }
    }

    private fun completedOrderComparator(viewer: Member): Comparator<Todo> {
        return compareBy<Todo>({ it.member.id != viewer.id })
            .thenByDescending { it.completedDate ?: LocalDateTime.MIN }
            .thenBy { it.createdDate }
    }

    private fun dueDateOrderComparator(viewer: Member): Comparator<Todo> {
        return compareBy<Todo>({ it.dueDate ?: LocalDate.MAX })
            .thenBy { it.member.id != viewer.id }
            .thenBy { ownerScopedSortKey(it, viewer) }
            .thenBy { it.position ?: Int.MAX_VALUE }
            .thenBy { it.createdDate }
    }

    private fun todoTarget(todo: Todo): Map<String, Any?> =
        mapOf("type" to "Todo", "id" to todo.id, "ownerId" to todo.member.id)

}
