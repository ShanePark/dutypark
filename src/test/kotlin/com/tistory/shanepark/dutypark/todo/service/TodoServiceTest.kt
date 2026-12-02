package com.tistory.shanepark.dutypark.todo.service

import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException

import com.tistory.shanepark.dutypark.attachment.domain.entity.Attachment
import com.tistory.shanepark.dutypark.attachment.domain.enums.AttachmentContextType
import com.tistory.shanepark.dutypark.attachment.repository.AttachmentRepository
import com.tistory.shanepark.dutypark.common.logging.toAuditActor
import com.tistory.shanepark.dutypark.attachment.service.AttachmentService
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.member.service.FriendService
import com.tistory.shanepark.dutypark.notification.event.TodoAssignedEvent
import com.tistory.shanepark.dutypark.notification.event.TodoStatusChangedEvent
import com.tistory.shanepark.dutypark.notification.event.TodoTaggedEvent
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoTag
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoStatus
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.mockito.ArgumentCaptor
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.eq
import org.mockito.Mockito.*
import org.springframework.context.ApplicationEventPublisher
import org.springframework.test.util.ReflectionTestUtils
import java.time.LocalDate
import java.time.LocalDateTime
import java.util.*

class TodoServiceTest {

    private lateinit var todoService: TodoService
    private lateinit var memberRepository: MemberRepository
    private lateinit var todoRepository: TodoRepository
    private lateinit var attachmentRepository: AttachmentRepository
    private lateinit var attachmentService: AttachmentService
    private lateinit var friendService: FriendService
    private lateinit var eventPublisher: ApplicationEventPublisher

    private val loginMember = LoginMember(id = 1, email = "", name = "", team = "", isAdmin = false)
    private val member = Member(name = "", password = "")
    private val fixedDate = LocalDate.of(2025, 1, 15)

    @BeforeEach
    fun setUp() {
        memberRepository = mock(MemberRepository::class.java)
        todoRepository = mock(TodoRepository::class.java)
        attachmentRepository = mock(AttachmentRepository::class.java)
        attachmentService = mock(AttachmentService::class.java)
        friendService = mock(FriendService::class.java)
        eventPublisher = mock(ApplicationEventPublisher::class.java)
        ReflectionTestUtils.setField(member, "id", loginMember.id)
        todoService = TodoService(
            memberRepository,
            todoRepository,
            attachmentRepository,
            attachmentService,
            friendService,
            eventPublisher,
        )
        `when`(memberRepository.findMemberWithTeamForUpdate(loginMember.id)).thenReturn(Optional.of(member))
        // Mockito returns 0 (not null) by default for a nullable Int repository method;
        // mirror the real "no tagged rows" result so top-position math stays correct.
        `when`(todoRepository.findMinTagOrderByMemberAndStatus(anyArg(), anyArg()))
            .thenReturn(null)
        // Status mutation methods use the pessimistic lookup. Keep the older findById stubs
        // usable for the existing behavior tests while individual lock-focused tests override it.
        doAnswer { invocation ->
            todoRepository.findById(invocation.getArgument<UUID>(0))
        }.`when`(todoRepository).findByIdForUpdate(anyArg())
    }

    @Suppress("UNCHECKED_CAST")
    private fun <T> anyArg(): T {
        any<T>()
        return null as T
    }

    @Test
    fun `addTodo should save and return TodoResponse`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findMemberWithTeamForUpdate(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)

        val todo = Todo(member, "title", "content", 1)
        `when`(todoRepository.save(any(Todo::class.java))).thenReturn(todo)

        val response = todoService.addTodo(loginMember, "title", "content")

        assertEquals("title", response.title)
        assertEquals("content", response.content)
        verify(todoRepository, times(1)).save(any(Todo::class.java))
    }

    @Test
    fun `same status title and content returns the existing todo without creating another`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findMemberWithTeamForUpdate(loginMember.id)).thenReturn(Optional.of(member))
        val existing = Todo(
            member = member,
            title = "title",
            content = "content",
            position = 1,
            status = TodoStatus.TODO,
            dueDate = LocalDate.of(2030, 1, 1),
        )
        `when`(
            todoRepository.findFirstByMemberIdAndStatusAndTitleAndContentOrderByCreatedDateAscIdAsc(
                loginMember.id,
                TodoStatus.TODO,
                "title",
                "content",
            )
        ).thenReturn(Optional.of(existing))

        val response = todoService.addTodo(
            loginMember = loginMember,
            title = "title",
            content = "content",
            status = null,
            dueDate = LocalDate.of(2040, 1, 1),
        )

        assertEquals(existing.id.toString(), response.id)
        verify(todoRepository, never()).save(any(Todo::class.java))
    }

    @Test
    fun `editTodo should update and return TodoResponse`() {
        val todoId = UUID.randomUUID()
        val todo = Todo(member, "old title", "old content", 1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val updatedResponse = todoService.editTodo(loginMember, todoId, "new title", "new content")

        assertEquals("new title", updatedResponse.title)
        assertEquals("new content", updatedResponse.content)
        verify(todoRepository, times(1)).findById(todoId)
    }

    @Test
    fun `editTodo should throw exception if not owner`() {
        val todoId = UUID.randomUUID()
        val otherMember = spy(otherMember())
        val todo = Todo(otherMember, "old title", "old content", 1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.editTodo(loginMember, todoId, "new title", "new content")
        }
        assertEquals("Todo is not yours", exception.message)
        verify(otherMember, never()).name
    }

    @Test
    fun `deleteTodoById should delete the todo if owner`() {
        val todoId = UUID.randomUUID()
        val todo = Todo(member, "title", "content", 1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        todoService.deleteTodo(loginMember, todoId)

        verify(todoRepository, times(1)).delete(todo)
    }

    @Test
    fun `deleteTodoById should throw exception if not owner`() {
        val todoId = UUID.randomUUID()
        val otherMember = otherMember()
        val todo = Todo(otherMember, "title", "content", 1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.deleteTodo(loginMember, todoId)
        }
        assertEquals("Todo is not yours", exception.message)
    }

    @Test
    fun `todoList should return list of TodoResponse`() {
        `when`(
            memberRepository.findById(
                loginMember
                    .id
            )
        ).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByStatus(member, TodoStatus.TODO)).thenReturn(
            listOf(
                Todo(member, "title1", "content1", 1),
                Todo(member, "title2", "content2", 2)
            )
        )

        val response = todoService.todoList(loginMember)

        assertEquals(2, response.size)
        assertEquals("title1", response[0].title)
        assertEquals("content1", response[0].content)
        assertEquals("title2", response[1].title)
        assertEquals("content2", response[1].content)
    }

    @Test
    fun `updatePosition should update positions of todos correctly`() {
        val todos = listOf(
            Todo(member, "title1", "content1", 1),
            Todo(member, "title2", "content2", 2),
            Todo(member, "title3", "content3", 3)
        )
        val todoIds = todos.map { it.id }

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(todoIds)).thenReturn(todos)

        val reverse = todoIds.reversed()
        todoService.updatePosition(loginMember, reverse)

        verify(todoRepository, times(1)).findAllById(reverse)
        verifyNoMoreInteractions(todoRepository)
    }

    @Test
    fun `completedTodoList should return completed todos`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        val completedTodo = Todo(member, "title", "content", 0, TodoStatus.DONE)
        `when`(
            todoRepository.findAccessibleTodosByStatus(member, TodoStatus.DONE)
        ).thenReturn(listOf(completedTodo))

        val response = todoService.completedTodoList(loginMember)

        assertEquals(1, response.size)
        assertEquals(TodoStatus.DONE, response.first().status)
    }

    @Test
    fun `completeTodo should mark todo as completed with position`() {
        val todoId = UUID.randomUUID()
        val todo = Todo(member, "title", "content", 1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)

        val response = todoService.completeTodo(loginMember, todoId)

        assertEquals(TodoStatus.DONE, response.status)
        assertEquals(-1, response.position)
    }

    @Test
    fun `completeTodo should notify tagged members except actor`() {
        val todoId = UUID.randomUUID()
        val taggedMember = otherMember()
        val secondTaggedMember = memberWithId(3L)
        val todo = Todo(member, "title", "content", 1)
        ReflectionTestUtils.setField(todo, "id", todoId)
        todo.addTag(taggedMember)
        todo.addTag(secondTaggedMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)

        todoService.completeTodo(loginMember, todoId)

        val eventCaptor = ArgumentCaptor.forClass(TodoStatusChangedEvent::class.java)
        verify(eventPublisher, times(2)).publishEvent(eventCaptor.capture())
        assertEquals(setOf(taggedMember.id, secondTaggedMember.id), eventCaptor.allValues.map { it.recipientMemberId }.toSet())
        assertTrue(eventCaptor.allValues.all { it.actorId == member.id })
        assertTrue(eventCaptor.allValues.all { it.todoId == todoId })
        assertTrue(eventCaptor.allValues.all { it.newStatus == TodoStatus.DONE })
    }

    @Test
    fun `reopenTodo should mark todo as active`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.DONE, 0)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)

        val response = todoService.reopenTodo(loginMember, todoId)

        assertEquals(TodoStatus.TODO, response.status)
        assertNull(response.completedDate)
    }

    @Test
    fun `addTodo should finalize attachment session when attachmentSessionId is provided`() {
        val sessionId = UUID.randomUUID()
        val orderedAttachmentIds = listOf(UUID.randomUUID(), UUID.randomUUID())
        val todoId = UUID.randomUUID()

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            ReflectionTestUtils.setField(savedTodo, "id", todoId)
            savedTodo
        }

        todoService.addTodo(
            loginMember = loginMember,
            title = "title",
            content = "content",
            status = null,
            dueDate = null,
            attachmentSessionId = sessionId,
            orderedAttachmentIds = orderedAttachmentIds
        )

        verify(attachmentService, times(1)).synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.TODO,
            contextId = todoId.toString(),
            attachmentSessionId = sessionId,
            orderedAttachmentIds = orderedAttachmentIds
        )
    }

    @Test
    fun `editTodo should reorder attachments when only ordered ids are provided`() {
        val todoId = UUID.randomUUID()
        val todo = Todo(member, "old", "content", 1)
        ReflectionTestUtils.setField(todo, "id", todoId)
        val orderedAttachmentIds = listOf(UUID.randomUUID(), UUID.randomUUID())

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        todoService.editTodo(
            loginMember = loginMember,
            id = todoId,
            title = "new title",
            content = "new content",
            status = null,
            dueDate = null,
            attachmentSessionId = null,
            orderedAttachmentIds = orderedAttachmentIds
        )

        verify(attachmentService, times(1)).synchronizeContextAttachments(
            loginMember = loginMember,
            contextType = AttachmentContextType.TODO,
            contextId = todoId.toString(),
            attachmentSessionId = null,
            orderedAttachmentIds = orderedAttachmentIds
        )
    }

    @Test
    fun `deleteTodo should remove attachments before deleting entity`() {
        val todoId = UUID.randomUUID()
        val todo = Todo(member, "title", "content", 1)
        ReflectionTestUtils.setField(todo, "id", todoId)
        val attachments = listOf(
            mock(Attachment::class.java),
            mock(Attachment::class.java)
        )

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(attachmentRepository.findAllByContextTypeAndContextId(AttachmentContextType.TODO, todoId.toString()))
            .thenReturn(attachments)

        todoService.deleteTodo(loginMember, todoId)

        attachments.forEach { attachment ->
            verify(attachmentService, times(1)).deleteAttachment(
                attachment,
                actor = loginMember.toAuditActor(),
                reason = "todo_deleted",
            )
        }
        verify(todoRepository, times(1)).delete(todo)
    }

    @Test
    fun `deleteCompletedTodos should delete only requested owned done todos and return result counts`() {
        val completedId = UUID.randomUUID()
        val todoId = UUID.randomUUID()
        val completedTodo = createTodo("completed", TodoStatus.DONE, 0).also {
            ReflectionTestUtils.setField(it, "id", completedId)
        }
        val activeTodo = createTodo("active", TodoStatus.TODO, 0).also {
            ReflectionTestUtils.setField(it, "id", todoId)
        }
        val attachment = mock(Attachment::class.java)
        val requestedIds = listOf(completedId, completedId, todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(
            todoRepository.findAllByIdAndStatusAndAccessibleByMemberForUpdate(
                requestedIds.distinct(),
                member,
                TodoStatus.DONE,
            )
        ).thenReturn(listOf(completedTodo))
        `when`(
            attachmentRepository.findAllByContextTypeAndContextId(
                AttachmentContextType.TODO,
                completedId.toString(),
            )
        ).thenReturn(listOf(attachment))

        val result = todoService.deleteCompletedTodos(loginMember, requestedIds)

        assertEquals(1, result.deletedCount)
        assertEquals(0, result.untaggedCount)
        verify(todoRepository).delete(completedTodo)
        verify(todoRepository, never()).delete(activeTodo)
        verify(attachmentService).deleteAttachment(
            attachment,
            actor = loginMember.toAuditActor(),
            reason = "todo_deleted",
        )
    }

    @Test
    fun `deleteCompletedTodos should skip a todo that is no longer done`() {
        val reopenedId = UUID.randomUUID()
        val reopenedTodo = createTodo("reopened", TodoStatus.TODO, 0).also {
            ReflectionTestUtils.setField(it, "id", reopenedId)
        }

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(
            todoRepository.findAllByIdAndStatusAndAccessibleByMemberForUpdate(
                listOf(reopenedId),
                member,
                TodoStatus.DONE,
            )
        ).thenReturn(listOf(reopenedTodo))

        val result = todoService.deleteCompletedTodos(loginMember, listOf(reopenedId))

        assertEquals(0, result.deletedCount)
        assertEquals(0, result.untaggedCount)
        verify(todoRepository, never()).delete(reopenedTodo)
        verifyNoInteractions(attachmentRepository)
    }

    @Test
    fun `deleteCompletedTodos should remove only current user's tag from requested tagged done todo`() {
        val taggedId = UUID.randomUUID()
        val otherTaggedMember = memberWithId(3L)
        val taggedTodo = Todo(otherMember(), "tagged", "content", 0, TodoStatus.DONE)
            .also {
                it.addTag(member)
                it.addTag(otherTaggedMember)
                ReflectionTestUtils.setField(it, "id", taggedId)
            }

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(
            todoRepository.findAllByIdAndStatusAndAccessibleByMemberForUpdate(
                listOf(taggedId),
                member,
                TodoStatus.DONE,
            )
        ).thenReturn(listOf(taggedTodo))

        val result = todoService.deleteCompletedTodos(loginMember, listOf(taggedId))

        assertEquals(0, result.deletedCount)
        assertEquals(1, result.untaggedCount)
        assertEquals(listOf(otherTaggedMember.id), taggedTodo.tags.map { it.member.id })
        verify(todoRepository, never()).delete(taggedTodo)
        verifyNoInteractions(attachmentRepository)
    }

    @Test
    fun `deleteCompletedTodos should return zero without loading requested todos when ids are empty`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))

        val result = todoService.deleteCompletedTodos(loginMember, emptyList())

        assertEquals(0, result.deletedCount)
        assertEquals(0, result.untaggedCount)
        verifyNoInteractions(todoRepository, attachmentRepository)
    }

    @Test
    fun `deleteTodoInternal removes attachments and the entity without an ownership check`() {
        val todoId = UUID.randomUUID()
        val todo = Todo(otherMember(), "title", "content", 1)
        ReflectionTestUtils.setField(todo, "id", todoId)
        val attachment = mock(Attachment::class.java)

        `when`(attachmentRepository.findAllByContextTypeAndContextId(AttachmentContextType.TODO, todoId.toString()))
            .thenReturn(listOf(attachment))

        todoService.deleteTodoInternal(todo)

        verify(attachmentService, times(1)).deleteAttachment(
            attachment,
            actor = null,
            reason = "todo_deleted",
        )
        verify(todoRepository, times(1)).delete(todo)
        verifyNoInteractions(memberRepository)
    }

    @Test
    fun `editTodo should not interact with attachments when user is not owner`() {
        val todoId = UUID.randomUUID()
        val otherMember = otherMember()
        val todo = Todo(otherMember, "title", "content", 1)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        assertThrows<IllegalArgumentException> {
            todoService.editTodo(
                loginMember = loginMember,
                id = todoId,
                title = "new title",
                content = "new content",
                status = null,
                dueDate = null,
                attachmentSessionId = UUID.randomUUID(),
                orderedAttachmentIds = listOf(UUID.randomUUID())
            )
        }
        verifyNoInteractions(attachmentService)
    }

    private fun memberWithId(id: Long): Member {
        val member = Member(name = "", password = "")
        ReflectionTestUtils.setField(member, "id", id)
        return member
    }

    private fun otherMember(): Member = memberWithId(2L)

    // ========== getBoard Tests ==========

    @Test
    fun `getBoard should return empty board when no todos exist`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member)).thenReturn(emptyList())

        val board = todoService.getBoard(loginMember)

        assertEquals(0, board.todo.size)
        assertEquals(0, board.inProgress.size)
        assertEquals(0, board.done.size)
        assertEquals(0, board.counts.total)
    }

    @Test
    fun `getBoard should correctly partition todos by status`() {
        val todoItem = createTodo("todo task", TodoStatus.TODO, 0)
        val inProgressItem = createTodo("in progress task", TodoStatus.IN_PROGRESS, 0)
        val doneItem = createTodo("done task", TodoStatus.DONE, 0)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member))
            .thenReturn(listOf(todoItem, inProgressItem, doneItem))

        val board = todoService.getBoard(loginMember)

        assertEquals(1, board.todo.size)
        assertEquals(1, board.inProgress.size)
        assertEquals(1, board.done.size)
        assertEquals(3, board.counts.total)
        assertEquals("todo task", board.todo[0].title)
        assertEquals("in progress task", board.inProgress[0].title)
        assertEquals("done task", board.done[0].title)
    }

    @Test
    fun `getBoard should sort todos by position within each status`() {
        val todo1 = createTodo("second", TodoStatus.TODO, 1)
        val todo2 = createTodo("first", TodoStatus.TODO, 0)
        val todo3 = createTodo("third", TodoStatus.TODO, 2)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member))
            .thenReturn(listOf(todo1, todo2, todo3))

        val board = todoService.getBoard(loginMember)

        assertEquals(3, board.todo.size)
        assertEquals("first", board.todo[0].title)
        assertEquals("second", board.todo[1].title)
        assertEquals("third", board.todo[2].title)
    }

    @Test
    fun `getBoard should order tagged todos by their tag order`() {
        val owner = otherMember()
        ReflectionTestUtils.setField(owner, "id", 3L)

        val viewer = member
        val higher = Todo(owner, "higher", "content", 99, TodoStatus.TODO)
        higher.addTag(viewer)
        higher.tags.first().tagOrder = 0
        val lower = Todo(owner, "lower", "content", 99, TodoStatus.TODO)
        lower.addTag(viewer)
        lower.tags.first().tagOrder = 5

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member))
            .thenReturn(listOf(lower, higher))

        val board = todoService.getBoard(loginMember)

        assertEquals(listOf("higher", "lower"), board.todo.map { it.title })
    }

    @Test
    fun `getBoard should interleave tagged and owned todos by effective order`() {
        val owner = otherMember()
        ReflectionTestUtils.setField(owner, "id", 3L)

        val viewer = member
        val ownFirst = createTodo("own-0", TodoStatus.TODO, 0)
        val ownLast = createTodo("own-2", TodoStatus.TODO, 2)
        val tagged = Todo(owner, "tagged-1", "content", 99, TodoStatus.TODO)
        tagged.addTag(viewer)
        tagged.tags.first().tagOrder = 1

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member))
            .thenReturn(listOf(ownLast, tagged, ownFirst))

        val board = todoService.getBoard(loginMember)

        assertEquals(listOf("own-0", "tagged-1", "own-2"), board.todo.map { it.title })
        assertEquals(listOf(false, true, false), board.todo.map { it.isTagged })
    }

    @Test
    fun `getBoard should include hasAttachments flag`() {
        val todoItem = createTodo("task with attachment", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todoItem, "id", UUID.randomUUID())

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member)).thenReturn(listOf(todoItem))
        `when`(attachmentRepository.findContextIdsWithAttachments(AttachmentContextType.TODO, listOf(todoItem.id.toString())))
            .thenReturn(listOf(todoItem.id.toString()))

        val board = todoService.getBoard(loginMember)

        assertEquals(true, board.todo[0].hasAttachments)
    }

    // ========== getByStatus Tests ==========

    @Test
    fun `getByStatus should return only todos with specified status`() {
        val todo1 = createTodo("todo1", TodoStatus.TODO, 0)
        val todo2 = createTodo("todo2", TodoStatus.TODO, 1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByStatus(member, TodoStatus.TODO))
            .thenReturn(listOf(todo1, todo2))

        val result = todoService.getByStatus(loginMember, TodoStatus.TODO)

        assertEquals(2, result.size)
        assertEquals(TodoStatus.TODO, result[0].status)
        assertEquals(TodoStatus.TODO, result[1].status)
    }

    @Test
    fun `getByStatus should return empty list when no todos with status exist`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByStatus(member, TodoStatus.IN_PROGRESS))
            .thenReturn(emptyList())

        val result = todoService.getByStatus(loginMember, TodoStatus.IN_PROGRESS)

        assertEquals(0, result.size)
    }

    // ========== changeStatus Tests - All 6 Transitions ==========

    @Test
    fun `changeStatus TODO to IN_PROGRESS should update status and position`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, listOf(todoId))

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        assertEquals(0, result.position)
        assertNull(result.completedDate)
    }

    @Test
    fun `changeStatus TODO to DONE should set completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.DONE, listOf(todoId))

        assertEquals(TodoStatus.DONE, result.status)
        assertNotNull(result.completedDate)
    }

    @Test
    fun `changeStatus IN_PROGRESS to TODO should update status`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.IN_PROGRESS, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.TODO, listOf(todoId))

        assertEquals(TodoStatus.TODO, result.status)
        assertNull(result.completedDate)
    }

    @Test
    fun `changeStatus IN_PROGRESS to DONE should set completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.IN_PROGRESS, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.DONE, listOf(todoId))

        assertEquals(TodoStatus.DONE, result.status)
        assertNotNull(result.completedDate)
    }

    @Test
    fun `changeStatus DONE to TODO should clear completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        assertNotNull(todo.completedDate)

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.TODO, listOf(todoId))

        assertEquals(TodoStatus.TODO, result.status)
        assertNull(result.completedDate)
    }

    @Test
    fun `changeStatus DONE to IN_PROGRESS should clear completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, listOf(todoId))

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        assertNull(result.completedDate)
    }

    @Test
    fun `changeStatus with same status should reorder positions`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.TODO, listOf(todoId))

        assertEquals(TodoStatus.TODO, result.status)
        assertEquals(0, result.position)
        verify(eventPublisher, never()).publishEvent(any(TodoStatusChangedEvent::class.java))
    }

    @Test
    fun `changeStatus with multiple items should reorder all positions`() {
        val todoId1 = UUID.randomUUID()
        val todoId2 = UUID.randomUUID()
        val todoId3 = UUID.randomUUID()
        val todo1 = createTodo("task1", TodoStatus.TODO, 5)
        val todo2 = createTodo("task2", TodoStatus.IN_PROGRESS, 0)
        val todo3 = createTodo("task3", TodoStatus.TODO, 10)
        ReflectionTestUtils.setField(todo1, "id", todoId1)
        ReflectionTestUtils.setField(todo2, "id", todoId2)
        ReflectionTestUtils.setField(todo3, "id", todoId3)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId2)).thenReturn(Optional.of(todo2))
        `when`(todoRepository.findAllById(listOf(todoId1, todoId2, todoId3))).thenReturn(listOf(todo1, todo2, todo3))

        val result = todoService.changeStatus(loginMember, todoId2, TodoStatus.TODO, listOf(todoId1, todoId2, todoId3))

        assertEquals(TodoStatus.TODO, result.status)
        assertEquals(0, todo1.position)
        assertEquals(1, todo2.position)
        assertEquals(2, todo3.position)
    }

    @Test
    fun `changeStatus should throw exception if not owner`() {
        val todoId = UUID.randomUUID()
        val otherMember = spy(otherMember())
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", otherMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, listOf(todoId))
        }
        assertEquals("Todo status change is not allowed", exception.message)
        verify(otherMember, never()).name
    }

    @Test
    fun `changeStatus should allow tagged member to update status`() {
        val todoId = UUID.randomUUID()
        val owner = otherMember()
        val todo = createTodo("task", TodoStatus.TODO, 7)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", owner)
        todo.addTag(member)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.IN_PROGRESS)).thenReturn(3)

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, emptyList())

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        assertEquals(2, result.position)
        verify(todoRepository, never()).findAllById(anyList())
    }

    @Test
    fun `changeStatus should notify owner and other tagged members when tagged member updates status`() {
        val todoId = UUID.randomUUID()
        val owner = otherMember()
        val otherTaggedMember = memberWithId(3L)
        val todo = createTodo("task", TodoStatus.TODO, 7)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", owner)
        todo.addTag(member)
        todo.addTag(otherTaggedMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.IN_PROGRESS)).thenReturn(3)

        todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, emptyList())

        val eventCaptor = ArgumentCaptor.forClass(TodoStatusChangedEvent::class.java)
        verify(eventPublisher, times(2)).publishEvent(eventCaptor.capture())
        assertEquals(setOf(owner.id, otherTaggedMember.id), eventCaptor.allValues.map { it.recipientMemberId }.toSet())
        assertTrue(eventCaptor.allValues.all { it.actorId == member.id })
        assertTrue(eventCaptor.allValues.all { it.newStatus == TodoStatus.IN_PROGRESS })
    }

    @Test
    fun `changeStatus should throw exception if todo not found`() {
        val todoId = UUID.randomUUID()

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.empty())

        assertThrows<IllegalArgumentException> {
            todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, listOf(todoId))
        }
    }

    @Test
    fun `changeStatus should throw exception if orderedIds contains todo with different status`() {
        val todoId1 = UUID.randomUUID()
        val todoId2 = UUID.randomUUID()
        val todo1 = createTodo("task1", TodoStatus.IN_PROGRESS, 0)
        val todo2 = createTodo("task2", TodoStatus.TODO, 0)  // Different status
        ReflectionTestUtils.setField(todo1, "id", todoId1)
        ReflectionTestUtils.setField(todo2, "id", todoId2)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId1)).thenReturn(Optional.of(todo1))
        `when`(todoRepository.findAllById(listOf(todoId1, todoId2))).thenReturn(listOf(todo1, todo2))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.changeStatus(loginMember, todoId1, TodoStatus.IN_PROGRESS, listOf(todoId1, todoId2))
        }
        assertTrue(exception.message?.contains("is not in IN_PROGRESS status") == true)
    }

    @Test
    fun `changeStatus should throw exception if orderedIds contains other users todo`() {
        val todoId1 = UUID.randomUUID()
        val todoId2 = UUID.randomUUID()
        val otherUser = otherMember()
        val todo1 = createTodo("task1", TodoStatus.IN_PROGRESS, 0)
        val todo2 = createTodo("task2", TodoStatus.IN_PROGRESS, 1)
        ReflectionTestUtils.setField(todo1, "id", todoId1)
        ReflectionTestUtils.setField(todo2, "id", todoId2)
        ReflectionTestUtils.setField(todo2, "member", otherUser)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId1)).thenReturn(Optional.of(todo1))
        `when`(todoRepository.findAllById(listOf(todoId1, todoId2))).thenReturn(listOf(todo1, todo2))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.changeStatus(loginMember, todoId1, TodoStatus.IN_PROGRESS, listOf(todoId1, todoId2))
        }
        assertEquals("Todo is not yours", exception.message)
    }

    @Test
    fun `changeStatus should allow owner to update status without orderedIds`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(3)

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, emptyList())

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        assertEquals(2, result.position)
        verify(todoRepository, never()).findAllById(anyList())
    }

    @Test
    fun `changeStatus should require orderedIds when owner reorders within same status`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.changeStatus(loginMember, todoId, TodoStatus.TODO, emptyList())
        }

        assertEquals("todo.reorder.orderedIds.required", exception.message)
        assertEquals(TodoStatus.TODO, todo.status)
        assertEquals(5, todo.position)
        verify(todoRepository, never()).findAllById(anyList())
    }

    @Test
    fun `changeStatus should correctly insert todo in middle position`() {
        val todoId1 = UUID.randomUUID()
        val todoId2 = UUID.randomUUID()
        val todoId3 = UUID.randomUUID()
        val todo1 = createTodo("existing1", TodoStatus.TODO, 0)
        val todo2 = createTodo("moving", TodoStatus.IN_PROGRESS, 0)
        val todo3 = createTodo("existing2", TodoStatus.TODO, 1)
        ReflectionTestUtils.setField(todo1, "id", todoId1)
        ReflectionTestUtils.setField(todo2, "id", todoId2)
        ReflectionTestUtils.setField(todo3, "id", todoId3)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId2)).thenReturn(Optional.of(todo2))
        `when`(todoRepository.findAllById(listOf(todoId1, todoId2, todoId3))).thenReturn(listOf(todo1, todo2, todo3))

        // Move todo2 (IN_PROGRESS) to TODO, placing it between todo1 and todo3
        val result = todoService.changeStatus(loginMember, todoId2, TodoStatus.TODO, listOf(todoId1, todoId2, todoId3))

        assertEquals(TodoStatus.TODO, result.status)
        assertEquals(0, todo1.position)
        assertEquals(1, todo2.position)
        assertEquals(2, todo3.position)
    }

    // ========== updatePositionsByStatus Tests ==========

    @Test
    fun `updatePositionsByStatus should update positions correctly`() {
        val todo1 = createTodo("task1", TodoStatus.IN_PROGRESS, 0)
        val todo2 = createTodo("task2", TodoStatus.IN_PROGRESS, 1)
        val todo3 = createTodo("task3", TodoStatus.IN_PROGRESS, 2)
        val id1 = UUID.randomUUID()
        val id2 = UUID.randomUUID()
        val id3 = UUID.randomUUID()
        ReflectionTestUtils.setField(todo1, "id", id1)
        ReflectionTestUtils.setField(todo2, "id", id2)
        ReflectionTestUtils.setField(todo3, "id", id3)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(id3, id1, id2))).thenReturn(listOf(todo1, todo2, todo3))

        todoService.updatePositionsByStatus(loginMember, TodoStatus.IN_PROGRESS, listOf(id3, id1, id2))

        assertEquals(1, todo1.position)
        assertEquals(2, todo2.position)
        assertEquals(0, todo3.position)
    }

    @Test
    fun `updatePositionsByStatus should throw exception for wrong status`() {
        val todo = createTodo("task", TodoStatus.TODO, 0)
        val todoId = UUID.randomUUID()
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.updatePositionsByStatus(loginMember, TodoStatus.IN_PROGRESS, listOf(todoId))
        }
        assertEquals("Todo $todoId is not in IN_PROGRESS status", exception.message)
    }

    @Test
    fun `updatePositionsByStatus should throw exception if not owner`() {
        val otherMember = otherMember()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        val todoId = UUID.randomUUID()
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", otherMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.updatePositionsByStatus(loginMember, TodoStatus.TODO, listOf(todoId))
        }
        assertEquals("Todo is not yours", exception.message)
    }

    // ========== completeTodo Edge Cases ==========

    @Test
    fun `completeTodo from IN_PROGRESS should set position and completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.IN_PROGRESS, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(10)

        val result = todoService.completeTodo(loginMember, todoId)

        assertEquals(TodoStatus.DONE, result.status)
        assertEquals(9, result.position)
        assertNotNull(result.completedDate)
    }

    @Test
    fun `completeTodo loads the todo with a pessimistic write lookup`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)

        clearInvocations(todoRepository)
        todoService.completeTodo(loginMember, todoId)

        verify(todoRepository).findByIdForUpdate(todoId)
    }

    @Test
    fun `completeTodo already DONE should not change anything`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val result = todoService.completeTodo(loginMember, todoId)

        assertEquals(TodoStatus.DONE, result.status)
        assertEquals(0, result.position)
        verify(eventPublisher, never()).publishEvent(any(TodoStatusChangedEvent::class.java))
    }

    @Test
    fun `completeTodo should throw exception if not owner`() {
        val todoId = UUID.randomUUID()
        val otherMember = otherMember()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", otherMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.completeTodo(loginMember, todoId)
        }
        assertEquals("Todo status change is not allowed", exception.message)
    }

    @Test
    fun `completeTodo should allow tagged member to mark todo done`() {
        val todoId = UUID.randomUUID()
        val owner = otherMember()
        val todo = createTodo("task", TodoStatus.IN_PROGRESS, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", owner)
        todo.addTag(member)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.DONE)).thenReturn(4)

        val result = todoService.completeTodo(loginMember, todoId)

        assertEquals(TodoStatus.DONE, result.status)
        assertEquals(3, result.position)
    }

    // ========== reopenTodo Edge Cases ==========

    @Test
    fun `reopenTodo should throw exception if not owner`() {
        val todoId = UUID.randomUUID()
        val otherMember = otherMember()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", otherMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.reopenTodo(loginMember, todoId)
        }
        assertEquals("Todo status change is not allowed", exception.message)
    }

    @Test
    fun `reopenTodo loads the todo with a pessimistic write lookup`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)

        clearInvocations(todoRepository)
        todoService.reopenTodo(loginMember, todoId)

        verify(todoRepository).findByIdForUpdate(todoId)
    }

    @Test
    fun `reopenTodo should allow tagged member to reopen todo`() {
        val todoId = UUID.randomUUID()
        val owner = otherMember()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        ReflectionTestUtils.setField(todo, "member", owner)
        todo.addTag(member)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.TODO)).thenReturn(2)

        val result = todoService.reopenTodo(loginMember, todoId)

        assertEquals(TodoStatus.TODO, result.status)
        assertEquals(1, result.position)
        assertNull(result.completedDate)

        val eventCaptor = ArgumentCaptor.forClass(TodoStatusChangedEvent::class.java)
        verify(eventPublisher).publishEvent(eventCaptor.capture())
        assertEquals(owner.id, eventCaptor.value.recipientMemberId)
        assertEquals(member.id, eventCaptor.value.actorId)
        assertEquals(TodoStatus.TODO, eventCaptor.value.newStatus)
    }

    @Test
    fun `reopenTodo for non-DONE todo should not change status`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.IN_PROGRESS, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val result = todoService.reopenTodo(loginMember, todoId)

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        assertEquals(5, result.position)
    }

    @Test
    fun `changeStatus loads the todo with a pessimistic write lookup`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(0)

        clearInvocations(todoRepository)
        todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, emptyList())

        verify(todoRepository).findByIdForUpdate(todoId)
    }

    // ========== updatePosition Edge Cases ==========

    @Test
    fun `updatePosition should throw exception for non-TODO status`() {
        val todo = createTodo("task", TodoStatus.IN_PROGRESS, 0)
        val todoId = UUID.randomUUID()
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.updatePosition(loginMember, listOf(todoId))
        }
        assertEquals("Cannot reorder non-TODO status todo", exception.message)
    }

    // ========== Due Date Tests ==========

    @Test
    fun `getTodosByMonth should return todos with due dates in specified month`() {
        val todo1 = createTodo("task1", TodoStatus.TODO, 0)
        val todo2 = createTodo("task2", TodoStatus.TODO, 1)
        todo1.dueDate = LocalDate.of(2024, 6, 15)
        todo2.dueDate = LocalDate.of(2024, 6, 20)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByDueDateBetween(
            member,
            LocalDate.of(2024, 6, 1),
            LocalDate.of(2024, 6, 30)
        )).thenReturn(listOf(todo1, todo2))

        val result = todoService.getTodosByMonth(loginMember, 2024, 6)

        assertEquals(2, result.size)
    }

    @Test
    fun `getTodosByDate should return todos with specific due date`() {
        val dueDate = LocalDate.of(2024, 6, 15)
        val todo = createTodo("task", TodoStatus.TODO, 0)
        todo.dueDate = dueDate

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByDueDate(member, dueDate))
            .thenReturn(listOf(todo))

        val result = todoService.getTodosByDate(loginMember, dueDate)

        assertEquals(1, result.size)
    }

    @Test
    fun `getOverdueTodos should return only overdue non-DONE todos`() {
        val overdueTodo = createTodo("overdue task", TodoStatus.TODO, 0)
        overdueTodo.dueDate = fixedDate.minusDays(1)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        doReturn(listOf(overdueTodo)).`when`(todoRepository).findAccessibleOverdueTodos(
            any(Member::class.java) ?: member,
            any(LocalDate::class.java) ?: fixedDate,
            any(TodoStatus::class.java) ?: TodoStatus.DONE
        )

        val result = todoService.getOverdueTodos(loginMember)

        assertEquals(1, result.size)
        assertEquals("overdue task", result[0].title)
    }

    // ========== Empty List Edge Cases ==========

    @Test
    fun `todoList should return empty list when no todos exist`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByStatus(member, TodoStatus.TODO))
            .thenReturn(emptyList())

        val result = todoService.todoList(loginMember)

        assertEquals(0, result.size)
    }

    @Test
    fun `completedTodoList should return empty list when no completed todos exist`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByStatus(member, TodoStatus.DONE))
            .thenReturn(emptyList())

        val result = todoService.completedTodoList(loginMember)

        assertEquals(0, result.size)
    }

    @Test
    fun `getTodosByMonth should return empty list when no todos in month`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByDueDateBetween(
            member,
            LocalDate.of(2024, 6, 1),
            LocalDate.of(2024, 6, 30)
        )).thenReturn(emptyList())

        val result = todoService.getTodosByMonth(loginMember, 2024, 6)

        assertEquals(0, result.size)
    }

    @Test
    fun `getTodosByDate should return empty list when no todos on date`() {
        val date = LocalDate.of(2024, 6, 15)
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByDueDate(member, date))
            .thenReturn(emptyList())

        val result = todoService.getTodosByDate(loginMember, date)

        assertEquals(0, result.size)
    }

    @Test
    fun `getOverdueTodos should return empty list when no overdue todos`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        doReturn(emptyList<Todo>()).`when`(todoRepository).findAccessibleOverdueTodos(
            any(Member::class.java) ?: member,
            any(LocalDate::class.java) ?: fixedDate,
            any(TodoStatus::class.java) ?: TodoStatus.DONE
        )

        val result = todoService.getOverdueTodos(loginMember)

        assertEquals(0, result.size)
    }

    // ========== Not Found Edge Cases ==========

    @Test
    fun `editTodo should throw exception when todo not found`() {
        val todoId = UUID.randomUUID()

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.empty())

        val exception = assertThrows<IllegalArgumentException> {
            todoService.editTodo(loginMember, todoId, "new title", "new content")
        }
        assertEquals("Todo not found", exception.message)
    }

    @Test
    fun `deleteTodo should throw exception when todo not found`() {
        val todoId = UUID.randomUUID()

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.empty())

        val exception = assertThrows<IllegalArgumentException> {
            todoService.deleteTodo(loginMember, todoId)
        }
        assertEquals("Todo not found", exception.message)
    }

    @Test
    fun `reopenTodo should throw exception when todo not found`() {
        val todoId = UUID.randomUUID()

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.empty())

        assertThrows<IllegalArgumentException> {
            todoService.reopenTodo(loginMember, todoId)
        }
    }

    @Test
    fun `completeTodo should throw exception when todo not found`() {
        val todoId = UUID.randomUUID()

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.empty())

        assertThrows<IllegalArgumentException> {
            todoService.completeTodo(loginMember, todoId)
        }
    }

    // ========== Member Not Found Edge Cases ==========

    @Test
    fun `addTodo should throw exception when member not found`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.empty())

        assertThrows<IllegalArgumentException> {
            todoService.addTodo(loginMember, "title", "content")
        }
    }

    @Test
    fun `getBoard should throw exception when member not found`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.empty())

        assertThrows<IllegalArgumentException> {
            todoService.getBoard(loginMember)
        }
    }

    // ========== updatePosition Edge Cases ==========

    @Test
    fun `updatePosition with empty list should not throw exception`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(emptyList())).thenReturn(emptyList())

        todoService.updatePosition(loginMember, emptyList())

        verify(todoRepository).findAllById(emptyList())
    }

    @Test
    fun `updatePosition should throw exception if any todo not owned by member`() {
        val otherMember = otherMember()
        val todo1 = createTodo("task1", TodoStatus.TODO, 0)
        val todo2 = Todo(otherMember, "task2", "content", 1, TodoStatus.TODO)
        val id1 = UUID.randomUUID()
        val id2 = UUID.randomUUID()
        ReflectionTestUtils.setField(todo1, "id", id1)
        ReflectionTestUtils.setField(todo2, "id", id2)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(id1, id2))).thenReturn(listOf(todo1, todo2))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.updatePosition(loginMember, listOf(id1, id2))
        }
        assertEquals("Todo is not yours", exception.message)
    }

    // ========== updatePositionsByStatus Edge Cases ==========

    @Test
    fun `updatePositionsByStatus with empty list should not throw exception`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(emptyList())).thenReturn(emptyList())

        todoService.updatePositionsByStatus(loginMember, TodoStatus.TODO, emptyList())

        verify(todoRepository).findAllById(emptyList())
    }

    @Test
    fun `updatePositionsByStatus should validate all todos match status`() {
        val todo1 = createTodo("task1", TodoStatus.IN_PROGRESS, 0)
        val todo2 = createTodo("task2", TodoStatus.TODO, 1)
        val id1 = UUID.randomUUID()
        val id2 = UUID.randomUUID()
        ReflectionTestUtils.setField(todo1, "id", id1)
        ReflectionTestUtils.setField(todo2, "id", id2)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(id1, id2))).thenReturn(listOf(todo1, todo2))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.updatePositionsByStatus(loginMember, TodoStatus.IN_PROGRESS, listOf(id1, id2))
        }
        assertEquals("Todo $id2 is not in IN_PROGRESS status", exception.message)
    }

    // ========== addTodo Position Calculation ==========

    @Test
    fun `addTodo should calculate position as minPosition minus 1`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(5)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(4, savedTodo.position)
            savedTodo
        }

        todoService.addTodo(loginMember, "new task", "content")

        verify(todoRepository).save(any(Todo::class.java))
    }

    @Test
    fun `addTodo should handle negative min position`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(-5)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(-6, savedTodo.position)
            savedTodo
        }

        todoService.addTodo(loginMember, "new task", "content")

        verify(todoRepository).save(any(Todo::class.java))
    }

    // ========== addTodo with DueDate ==========

    @Test
    fun `addTodo should set dueDate when provided`() {
        val dueDate = LocalDate.of(2025, 12, 31)
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(dueDate, savedTodo.dueDate)
            savedTodo
        }

        todoService.addTodo(
            loginMember = loginMember,
            title = "task with due date",
            content = "content",
            dueDate = dueDate
        )

        verify(todoRepository).save(any(Todo::class.java))
    }

    @Test
    fun `addTodo should allow null dueDate`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertNull(savedTodo.dueDate)
            savedTodo
        }

        todoService.addTodo(
            loginMember = loginMember,
            title = "task without due date",
            content = "content",
            dueDate = null
        )

        verify(todoRepository).save(any(Todo::class.java))
    }

    // ========== editTodo Edge Cases ==========

    @Test
    fun `editTodo should update dueDate`() {
        val todoId = UUID.randomUUID()
        val newDueDate = LocalDate.of(2025, 12, 31)
        val todo = createTodo("old title", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        todoService.editTodo(
            loginMember = loginMember,
            id = todoId,
            title = "new title",
            content = "new content",
            dueDate = newDueDate
        )

        assertEquals(newDueDate, todo.dueDate)
    }

    @Test
    fun `editTodo should clear dueDate when null provided`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.TODO, 0)
        todo.dueDate = LocalDate.of(2025, 6, 15)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        todoService.editTodo(
            loginMember = loginMember,
            id = todoId,
            title = "title",
            content = "content",
            dueDate = null
        )

        assertNull(todo.dueDate)
    }

    // ========== Board Counts Verification ==========

    @Test
    fun `getBoard counts should be accurate`() {
        val todos = listOf(
            createTodo("todo1", TodoStatus.TODO, 0),
            createTodo("todo2", TodoStatus.TODO, 1),
            createTodo("inProgress", TodoStatus.IN_PROGRESS, 0),
            createTodo("done1", TodoStatus.DONE, 0),
            createTodo("done2", TodoStatus.DONE, 1),
            createTodo("done3", TodoStatus.DONE, 2)
        )

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member)).thenReturn(todos)

        val board = todoService.getBoard(loginMember)

        assertEquals(2, board.counts.todo)
        assertEquals(1, board.counts.inProgress)
        assertEquals(3, board.counts.done)
        assertEquals(6, board.counts.total)
    }

    // ========== Status Transition with completedDate ==========

    @Test
    fun `completeTodo should verify completedDate is set`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        assertNull(todo.completedDate)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)

        todoService.completeTodo(loginMember, todoId)

        assertNotNull(todo.completedDate)
    }

    @Test
    fun `reopenTodo should clear completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        assertNotNull(todo.completedDate)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)

        todoService.reopenTodo(loginMember, todoId)

        assertNull(todo.completedDate)
    }

    // ========== addTodo with Status Tests ==========

    @Test
    fun `addTodo with IN_PROGRESS status should create todo in IN_PROGRESS`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(TodoStatus.IN_PROGRESS, savedTodo.status)
            assertNull(savedTodo.completedDate)
            savedTodo
        }

        val response = todoService.addTodo(loginMember, "task", "content", TodoStatus.IN_PROGRESS)

        assertEquals(TodoStatus.IN_PROGRESS, response.status)
        verify(todoRepository).save(any(Todo::class.java))
    }

    @Test
    fun `addTodo with DONE status should create todo with completedDate set`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(TodoStatus.DONE, savedTodo.status)
            assertNotNull(savedTodo.completedDate)
            savedTodo
        }

        val response = todoService.addTodo(loginMember, "task", "content", TodoStatus.DONE)

        assertEquals(TodoStatus.DONE, response.status)
        assertNotNull(response.completedDate)
        verify(todoRepository).save(any(Todo::class.java))
    }

    @Test
    fun `addTodo with null status should default to TODO`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(TodoStatus.TODO, savedTodo.status)
            assertNull(savedTodo.completedDate)
            savedTodo
        }

        val response = todoService.addTodo(loginMember, "task", "content", null)

        assertEquals(TodoStatus.TODO, response.status)
        verify(todoRepository).save(any(Todo::class.java))
    }

    @Test
    fun `addTodo should include tagged friends in response`() {
        val friend = otherMember()
        ReflectionTestUtils.setField(friend, "name", "친구")

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findById(friend.id!!)).thenReturn(Optional.of(friend))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            invocation.getArgument<Todo>(0)
        }
        `when`(friendService.isFriend(member, friend)).thenReturn(true)

        val response = todoService.addTodo(
            loginMember = loginMember,
            title = "task",
            content = "content",
            tagFriendIds = listOf(friend.id!!)
        )

        assertEquals(1, response.tags.size)
        assertEquals(friend.id, response.tags.first().id)
        assertEquals("친구", response.tags.first().name)
        verify(eventPublisher).publishEvent(any(TodoTaggedEvent::class.java))
    }

    @Test
    fun `addTodo with status should use correct position query`() {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(5)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            val savedTodo = invocation.getArgument<Todo>(0)
            assertEquals(4, savedTodo.position)
            savedTodo
        }

        todoService.addTodo(loginMember, "task", "content", TodoStatus.IN_PROGRESS)

        verify(todoRepository).findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)
    }

    // ========== editTodo with Status Change Tests ==========

    @Test
    fun `editTodo with status change from TODO to IN_PROGRESS should update status and position`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("old title", TodoStatus.TODO, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(10)

        val response = todoService.editTodo(loginMember, todoId, "new title", "new content", TodoStatus.IN_PROGRESS)

        assertEquals(TodoStatus.IN_PROGRESS, response.status)
        assertEquals(9, response.position)
        assertNull(response.completedDate)
    }

    @Test
    fun `editTodo with status change should notify tagged members`() {
        val todoId = UUID.randomUUID()
        val taggedMember = otherMember()
        val todo = createTodo("old title", TodoStatus.TODO, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)
        todo.addTag(taggedMember)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(10)

        todoService.editTodo(loginMember, todoId, "new title", "new content", TodoStatus.IN_PROGRESS)

        val eventCaptor = ArgumentCaptor.forClass(TodoStatusChangedEvent::class.java)
        verify(eventPublisher).publishEvent(eventCaptor.capture())
        assertEquals(taggedMember.id, eventCaptor.value.recipientMemberId)
        assertEquals(member.id, eventCaptor.value.actorId)
        assertEquals("new title", eventCaptor.value.todoTitle)
        assertEquals(TodoStatus.IN_PROGRESS, eventCaptor.value.newStatus)
    }

    @Test
    fun `editTodo with status change to DONE should set completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        assertNull(todo.completedDate)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)

        val response = todoService.editTodo(loginMember, todoId, "title", "content", TodoStatus.DONE)

        assertEquals(TodoStatus.DONE, response.status)
        assertNotNull(response.completedDate)
    }

    @Test
    fun `editTodo with status change from DONE to TODO should clear completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        assertNotNull(todo.completedDate)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)

        val response = todoService.editTodo(loginMember, todoId, "title", "content", TodoStatus.TODO)

        assertEquals(TodoStatus.TODO, response.status)
        assertNull(response.completedDate)
    }

    @Test
    fun `editTodo with status change from DONE to IN_PROGRESS should clear completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.DONE, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        assertNotNull(todo.completedDate)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(0)

        val response = todoService.editTodo(loginMember, todoId, "title", "content", TodoStatus.IN_PROGRESS)

        assertEquals(TodoStatus.IN_PROGRESS, response.status)
        assertNull(response.completedDate)
    }

    @Test
    fun `editTodo with same status should not change position`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.IN_PROGRESS, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val response = todoService.editTodo(loginMember, todoId, "updated title", "updated content", TodoStatus.IN_PROGRESS)

        assertEquals(TodoStatus.IN_PROGRESS, response.status)
        assertEquals(5, response.position)
    }

    @Test
    fun `editTodo with null status should not change status`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.IN_PROGRESS, 5)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))

        val response = todoService.editTodo(loginMember, todoId, "updated title", "updated content", null)

        assertEquals(TodoStatus.IN_PROGRESS, response.status)
        assertEquals(5, response.position)
    }

    @Test
    fun `editTodo with status change from IN_PROGRESS to DONE should set completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.IN_PROGRESS, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)

        val response = todoService.editTodo(loginMember, todoId, "title", "content", TodoStatus.DONE)

        assertEquals(TodoStatus.DONE, response.status)
        assertNotNull(response.completedDate)
    }

    @Test
    fun `editTodo with status change from IN_PROGRESS to TODO should not affect completedDate`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("title", TodoStatus.IN_PROGRESS, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        assertNull(todo.completedDate)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)

        val response = todoService.editTodo(loginMember, todoId, "title", "content", TodoStatus.TODO)

        assertEquals(TodoStatus.TODO, response.status)
        assertNull(response.completedDate)
    }

    @Test
    fun `todoList orders tagged and own todos by their order value`() {
        val friend = otherMember()
        ReflectionTestUtils.setField(friend, "name", "owner")
        val ownTodo = createTodo("own", TodoStatus.TODO, 0)
        val taggedTodo = Todo(friend, "tagged", "content", 0, TodoStatus.TODO)
        taggedTodo.addTag(member)
        taggedTodo.tags.first().tagOrder = -1

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodosByStatus(member, TodoStatus.TODO))
            .thenReturn(listOf(ownTodo, taggedTodo))

        val response = todoService.todoList(loginMember)

        assertEquals(listOf("tagged", "own"), response.map { it.title })
        assertEquals(true, response[0].isTagged)
        assertEquals(friend.name, response[0].owner)
        assertEquals(false, response[1].isTagged)
    }

    @Test
    fun `untagSelf should remove current member tag`() {
        val todoId = UUID.randomUUID()
        val friend = otherMember()
        val todo = Todo(friend, "tagged", "content", 0, TodoStatus.TODO)
        todo.addTag(member)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))

        todoService.untagSelf(loginMember, todoId)

        assertEquals(emptyList<Long>(), todo.tags.mapNotNull { it.member.id })
    }

    @Test
    fun `tagFriend should be idempotent for already tagged friend`() {
        val todoId = UUID.randomUUID()
        val friend = otherMember()
        val todo = Todo(member, "task", "content", 0, TodoStatus.TODO)
        todo.addTag(friend)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findById(friend.id!!)).thenReturn(Optional.of(friend))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))

        todoService.tagFriend(loginMember, todoId, friend.id!!)

        assertEquals(listOf(friend.id), todo.tags.mapNotNull { it.member.id })
        verifyNoInteractions(friendService)
        verify(eventPublisher, never()).publishEvent(any(TodoTaggedEvent::class.java))
    }

    @Test
    fun `tagFriend should reject non-friend with code-first auth exception`() {
        val todoId = UUID.randomUUID()
        val friend = otherMember()
        val todo = Todo(member, "task", "content", 0, TodoStatus.TODO)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findById(friend.id!!)).thenReturn(Optional.of(friend))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))
        `when`(friendService.isFriend(member, friend)).thenReturn(false)

        val exception = assertThrows<ForbiddenException> {
            todoService.tagFriend(loginMember, todoId, friend.id!!)
        }

        assertEquals("todo.tag.notFriend", exception.message)
    }

    @Test
    fun `untagSelf should remove duplicated tags at once`() {
        val todoId = UUID.randomUUID()
        val friend = otherMember()
        val todo = Todo(friend, "tagged", "content", 0, TodoStatus.TODO)
        todo.tags.add(TodoTag(todo, member))
        todo.tags.add(TodoTag(todo, member))
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))

        todoService.untagSelf(loginMember, todoId)

        assertTrue(todo.tags.none { it.member.id == member.id })
    }

    // ========== Tagged Todo Ordering Tests ==========

    @Test
    fun `updatePositionsByStatus should reorder tagged todos by tag order for tagged viewer`() {
        val owner = otherMember()
        val viewer = member
        val tagged1 = Todo(owner, "tagged1", "content", 100, TodoStatus.TODO)
        tagged1.addTag(viewer)
        tagged1.tags.first().tagOrder = 5
        val tagged2 = Todo(owner, "tagged2", "content", 200, TodoStatus.TODO)
        tagged2.addTag(viewer)
        tagged2.tags.first().tagOrder = 9
        val id1 = UUID.randomUUID()
        val id2 = UUID.randomUUID()
        ReflectionTestUtils.setField(tagged1, "id", id1)
        ReflectionTestUtils.setField(tagged2, "id", id2)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(id2, id1))).thenReturn(listOf(tagged1, tagged2))

        todoService.updatePositionsByStatus(loginMember, TodoStatus.TODO, listOf(id2, id1))

        // Viewer is tagged (not owner): their TodoTag.tagOrder is set to the index.
        assertEquals(0, tagged2.tags.first().tagOrder)
        assertEquals(1, tagged1.tags.first().tagOrder)
        // The owner's Todo.position must stay untouched.
        assertEquals(100, tagged1.position)
        assertEquals(200, tagged2.position)
    }

    @Test
    fun `updatePositionsByStatus should update owned position and tagged tag order in mixed column`() {
        val owner = otherMember()
        val viewer = member
        val ownTodo = createTodo("own", TodoStatus.TODO, 3)
        val taggedTodo = Todo(owner, "tagged", "content", 100, TodoStatus.TODO)
        taggedTodo.addTag(viewer)
        taggedTodo.tags.first().tagOrder = 7
        val ownId = UUID.randomUUID()
        val taggedId = UUID.randomUUID()
        ReflectionTestUtils.setField(ownTodo, "id", ownId)
        ReflectionTestUtils.setField(taggedTodo, "id", taggedId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(ownId, taggedId))).thenReturn(listOf(ownTodo, taggedTodo))

        todoService.updatePositionsByStatus(loginMember, TodoStatus.TODO, listOf(ownId, taggedId))

        // Owned todo updates Todo.position; tagged todo updates the viewer's tagOrder.
        assertEquals(0, ownTodo.position)
        assertEquals(1, taggedTodo.tags.first().tagOrder)
        assertEquals(100, taggedTodo.position)
    }

    @Test
    fun `updatePositionsByStatus should throw when todo is tagged to another member not viewer`() {
        val owner = otherMember()
        val stranger = memberWithId(3L)
        val todo = Todo(owner, "task", "content", 0, TodoStatus.TODO)
        todo.addTag(stranger)
        val todoId = UUID.randomUUID()
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAllById(listOf(todoId))).thenReturn(listOf(todo))

        val exception = assertThrows<IllegalArgumentException> {
            todoService.updatePositionsByStatus(loginMember, TodoStatus.TODO, listOf(todoId))
        }
        assertEquals("Todo is not yours", exception.message)
    }

    @Test
    fun `changeStatus by tagged actor with orderedIds persists tag order and bumps owner`() {
        val owner = otherMember()
        val viewer = member
        val movingId = UUID.randomUUID()
        val existingId = UUID.randomUUID()
        val moving = Todo(owner, "moving", "content", 0, TodoStatus.TODO)
        moving.addTag(viewer)
        val existing = Todo(owner, "existing", "content", 0, TodoStatus.IN_PROGRESS)
        existing.addTag(viewer)
        existing.tags.first().tagOrder = 0
        ReflectionTestUtils.setField(moving, "id", movingId)
        ReflectionTestUtils.setField(existing, "id", existingId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(movingId)).thenReturn(Optional.of(moving))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.IN_PROGRESS)).thenReturn(4)
        `when`(todoRepository.findAllById(listOf(existingId, movingId))).thenReturn(listOf(existing, moving))

        val result = todoService.changeStatus(loginMember, movingId, TodoStatus.IN_PROGRESS, listOf(existingId, movingId))

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        // Owner is bumped to the top of the owner's IN_PROGRESS column (min 4 - 1).
        assertEquals(3, moving.position)
        // The tagged actor's exact column order is persisted by index.
        assertEquals(1, moving.tags.first().tagOrder)
        assertEquals(0, existing.tags.first().tagOrder)
    }

    @Test
    fun `changeStatus by owner bumps every tagged member to top of their own column`() {
        val memberA = otherMember()
        val memberB = memberWithId(3L)
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)
        todo.addTag(memberA)
        todo.addTag(memberB)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.IN_PROGRESS)).thenReturn(0)
        `when`(todoRepository.findMinPositionByMemberAndStatus(memberA, TodoStatus.IN_PROGRESS)).thenReturn(10)
        `when`(todoRepository.findMinPositionByMemberAndStatus(memberB, TodoStatus.IN_PROGRESS)).thenReturn(20)

        val result = todoService.changeStatus(loginMember, todoId, TodoStatus.IN_PROGRESS, emptyList())

        assertEquals(TodoStatus.IN_PROGRESS, result.status)
        // Owner top: 0 - 1
        assertEquals(-1, todo.position)
        val tagA = todo.tags.first { it.member.id == memberA.id }
        val tagB = todo.tags.first { it.member.id == memberB.id }
        // Each tagged member is bumped to the top of THEIR own target column.
        assertEquals(9, tagA.tagOrder)
        assertEquals(19, tagB.tagOrder)
        verify(todoRepository, never()).findAllById(anyList())
    }

    @Test
    fun `getBoard sorts todo with no matching viewer tag last`() {
        val owner = otherMember()
        val stranger = memberWithId(3L)
        val ownTodo = createTodo("own", TodoStatus.TODO, 0)
        val foreign = Todo(owner, "foreign", "content", 0, TodoStatus.TODO)
        foreign.addTag(stranger)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findAccessibleTodos(member)).thenReturn(listOf(foreign, ownTodo))

        val board = todoService.getBoard(loginMember)

        // A todo the viewer neither owns nor is tagged in sorts last (Int.MAX effective order).
        assertEquals(listOf("own", "foreign"), board.todo.map { it.title })
    }

    @Test
    fun `tagFriend should set new tag order to top of friend's column`() {
        val todoId = UUID.randomUUID()
        val friend = otherMember()
        val todo = Todo(member, "task", "content", 0, TodoStatus.TODO)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findById(friend.id!!)).thenReturn(Optional.of(friend))
        `when`(todoRepository.findByIdForUpdate(todoId)).thenReturn(Optional.of(todo))
        `when`(friendService.isFriend(member, friend)).thenReturn(true)
        `when`(todoRepository.findMinPositionByMemberAndStatus(friend, TodoStatus.TODO)).thenReturn(4)

        todoService.tagFriend(loginMember, todoId, friend.id!!)

        val tag = todo.tags.first { it.member.id == friend.id }
        // Top of the friend's TODO column: 4 - 1
        assertEquals(3, tag.tagOrder)
    }

    @Test
    fun `addTodo should set tagged friend order to top of friend's column`() {
        val friend = otherMember()
        var savedTodo: Todo? = null

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findById(friend.id!!)).thenReturn(Optional.of(friend))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(0)
        `when`(todoRepository.findMinPositionByMemberAndStatus(friend, TodoStatus.TODO)).thenReturn(8)
        `when`(friendService.isFriend(member, friend)).thenReturn(true)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            savedTodo = invocation.getArgument<Todo>(0)
            savedTodo
        }

        todoService.addTodo(loginMember, "task", "content", tagFriendIds = listOf(friend.id!!))

        val tag = savedTodo!!.tags.first { it.member.id == friend.id }
        // Top of the friend's TODO column: 8 - 1
        assertEquals(7, tag.tagOrder)
    }

    @Test
    fun `completeTodo top position considers viewer's tagged minimum`() {
        val todoId = UUID.randomUUID()
        val todo = createTodo("task", TodoStatus.TODO, 0)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(0)
        `when`(todoRepository.findMinTagOrderByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(-5)

        val result = todoService.completeTodo(loginMember, todoId)

        assertEquals(TodoStatus.DONE, result.status)
        // top = minOf(ownedMin 0, taggedMin -5) - 1
        assertEquals(-6, result.position)
    }

    @Test
    fun `completeTodo by tagged member bumps that member's tag order`() {
        val todoId = UUID.randomUUID()
        val owner = otherMember()
        val todo = Todo(owner, "task", "content", 5, TodoStatus.IN_PROGRESS)
        todo.addTag(member)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.DONE)).thenReturn(4)
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.DONE)).thenReturn(10)

        val result = todoService.completeTodo(loginMember, todoId)

        assertEquals(TodoStatus.DONE, result.status)
        // Owner is bumped to top of the owner's DONE column (4 - 1).
        assertEquals(3, result.position)
        // The tagged member is bumped to top of THEIR own DONE column (10 - 1).
        assertEquals(9, todo.tags.first().tagOrder)
    }

    @Test
    fun `reopenTodo by tagged member bumps that member's tag order`() {
        val todoId = UUID.randomUUID()
        val owner = otherMember()
        val todo = Todo(
            owner,
            "task",
            "content",
            0,
            TodoStatus.DONE,
            completedDate = LocalDateTime.now(),
        )
        todo.addTag(member)
        ReflectionTestUtils.setField(todo, "id", todoId)

        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todoId)).thenReturn(Optional.of(todo))
        `when`(todoRepository.findMinPositionByMemberAndStatus(owner, TodoStatus.TODO)).thenReturn(2)
        `when`(todoRepository.findMinPositionByMemberAndStatus(member, TodoStatus.TODO)).thenReturn(6)

        val result = todoService.reopenTodo(loginMember, todoId)

        assertEquals(TodoStatus.TODO, result.status)
        // Owner is bumped to top of the owner's TODO column (2 - 1).
        assertEquals(1, result.position)
        // The tagged member is bumped to top of THEIR own TODO column (6 - 1).
        assertEquals(5, todo.tags.first().tagOrder)
    }

    // ========== Assignee Tests ==========

    @Test
    fun `addTodo with assigneeIds tags non owner assignees and marks them assigned`() {
        val friend = memberWithId(2L)
        val saved = stubCreate(friends = listOf(friend))

        val response = todoService.addTodo(loginMember, "task", "content", assigneeIds = listOf(friend.id!!))

        val todo = saved()
        assertEquals(listOf(2L), todo.tags.mapNotNull { it.member.id })
        assertTrue(todo.tags.single().assigned)
        assertFalse(todo.ownerAssigned)
        assertEquals(listOf(2L), response.assignees.map { it.id })
        assertEquals(listOf(2L), response.tags.map { it.id })
        assertFalse(response.isAssignedToMe)
    }

    @Test
    fun `addTodo with own id in assigneeIds sets ownerAssigned`() {
        val saved = stubCreate(friends = emptyList())

        val response = todoService.addTodo(loginMember, "task", "content", assigneeIds = listOf(member.id!!, member.id!!))

        val todo = saved()
        assertTrue(todo.ownerAssigned)
        assertTrue(todo.tags.isEmpty())
        assertTrue(response.isAssignedToMe)
        assertEquals(listOf(member.id), response.assignees.map { it.id })
        assertTrue(response.tags.isEmpty())
        verifyNoInteractions(friendService)
        assertTrue(publishedEvents().none { it is TodoAssignedEvent || it is TodoTaggedEvent })
    }

    @Test
    fun `addTodo publishes TodoAssignedEvent and no TodoTaggedEvent for assignees`() {
        val friend = memberWithId(2L)
        val saved = stubCreate(friends = listOf(friend))

        todoService.addTodo(loginMember, "task", "content", assigneeIds = listOf(member.id!!, friend.id!!))

        val todo = saved()
        assertEquals(
            listOf(TodoAssignedEvent(todo.id, member.id!!, friend.id!!, "task")),
            publishedEvents().filterIsInstance<TodoAssignedEvent>()
        )
        assertTrue(publishedEvents().none { it is TodoTaggedEvent })
    }

    @Test
    fun `addTodo publishes TodoTaggedEvent only for non assignee tags`() {
        val assignee = memberWithId(2L)
        val tagged = memberWithId(3L)
        val saved = stubCreate(friends = listOf(assignee, tagged))

        todoService.addTodo(
            loginMember, "task", "content",
            tagFriendIds = listOf(tagged.id!!, assignee.id!!),
            assigneeIds = listOf(assignee.id!!),
        )

        val todo = saved()
        assertEquals(setOf(2L, 3L), todo.tags.mapNotNull { it.member.id }.toSet())
        assertEquals(listOf(3L), publishedEvents().filterIsInstance<TodoTaggedEvent>().map { it.taggedMemberId })
        assertEquals(listOf(2L), publishedEvents().filterIsInstance<TodoAssignedEvent>().map { it.assignedMemberId })
        assertEquals(listOf(2L), todo.assignedMembers().map { it.id })
    }

    @Test
    fun `addTodo rejects non friend assignee with todo tag notFriend`() {
        val stranger = memberWithId(2L)
        stubCreate(friends = emptyList(), others = listOf(stranger))

        val exception = assertThrows<ForbiddenException> {
            todoService.addTodo(loginMember, "task", "content", assigneeIds = listOf(stranger.id!!))
        }

        assertEquals("todo.tag.notFriend", exception.message)
    }

    @Test
    fun `editTodo with tags only keeps assigned flag on retained tags`() {
        val assignee = memberWithId(2L)
        val tagged = memberWithId(3L)
        val todo = ownedTodoWithTags(assigned = listOf(assignee), plain = listOf(tagged))
        todo.ownerAssigned = true
        stubEdit(todo, friends = listOf(assignee, tagged))

        val response = todoService.editTodo(
            loginMember, todo.id, "task", "content",
            tagFriendIds = listOf(assignee.id!!, tagged.id!!),
        )

        assertTrue(todo.isAssigned(assignee))
        assertFalse(todo.isAssigned(tagged))
        assertTrue(todo.ownerAssigned)
        assertEquals(listOf(member.id, 2L), response.assignees.map { it.id })
        assertTrue(publishedEvents().none { it is TodoAssignedEvent })
    }

    @Test
    fun `editTodo with tags only drops assignment of removed tag`() {
        val assignee = memberWithId(2L)
        val tagged = memberWithId(3L)
        val todo = ownedTodoWithTags(assigned = listOf(assignee), plain = listOf(tagged))
        stubEdit(todo, friends = listOf(assignee, tagged))

        val response = todoService.editTodo(
            loginMember, todo.id, "task", "content",
            tagFriendIds = listOf(tagged.id!!),
        )

        assertEquals(listOf(3L), todo.tags.mapNotNull { it.member.id })
        assertTrue(todo.assignedMembers().isEmpty())
        assertTrue(response.assignees.isEmpty())
    }

    @Test
    fun `editTodo with assignees only adds missing tags and sets assignees exactly`() {
        val previouslyAssigned = memberWithId(2L)
        val tagged = memberWithId(3L)
        val newcomer = memberWithId(4L)
        val todo = ownedTodoWithTags(assigned = listOf(previouslyAssigned), plain = listOf(tagged))
        stubEdit(todo, friends = listOf(previouslyAssigned, tagged, newcomer))

        val response = todoService.editTodo(
            loginMember, todo.id, "task", "content",
            assigneeIds = listOf(member.id!!, tagged.id!!, newcomer.id!!),
        )

        assertEquals(listOf(2L, 3L, 4L), todo.tags.mapNotNull { it.member.id })
        assertTrue(todo.ownerAssigned)
        assertFalse(todo.isAssigned(previouslyAssigned))
        assertTrue(todo.isAssigned(tagged))
        assertTrue(todo.isAssigned(newcomer))
        assertEquals(listOf(member.id, 3L, 4L), response.assignees.map { it.id })
        assertTrue(response.isAssignedToMe)
        assertEquals(
            listOf(3L, 4L),
            publishedEvents().filterIsInstance<TodoAssignedEvent>().map { it.assignedMemberId }
        )
        assertTrue(publishedEvents().none { it is TodoTaggedEvent })
    }

    @Test
    fun `editTodo with both syncs union and sets assignees exactly`() {
        val previouslyAssigned = memberWithId(2L)
        val tagged = memberWithId(3L)
        val newcomer = memberWithId(4L)
        val todo = ownedTodoWithTags(assigned = listOf(previouslyAssigned), plain = listOf(tagged))
        todo.ownerAssigned = true
        stubEdit(todo, friends = listOf(previouslyAssigned, tagged, newcomer))

        val response = todoService.editTodo(
            loginMember, todo.id, "task", "content",
            tagFriendIds = listOf(tagged.id!!),
            assigneeIds = listOf(newcomer.id!!),
        )

        assertEquals(setOf(3L, 4L), todo.tags.mapNotNull { it.member.id }.toSet())
        assertFalse(todo.ownerAssigned)
        assertFalse(todo.isAssigned(tagged))
        assertTrue(todo.isAssigned(newcomer))
        assertEquals(listOf(4L), response.assignees.map { it.id })
        assertEquals(listOf(4L), publishedEvents().filterIsInstance<TodoAssignedEvent>().map { it.assignedMemberId })
        assertTrue(publishedEvents().none { it is TodoTaggedEvent })
    }

    @Test
    fun `editTodo promoting existing tag to assignee publishes TodoAssignedEvent`() {
        val tagged = memberWithId(2L)
        val todo = ownedTodoWithTags(plain = listOf(tagged))
        stubEdit(todo, friends = listOf(tagged))

        todoService.editTodo(
            loginMember, todo.id, "task", "content",
            tagFriendIds = listOf(tagged.id!!),
            assigneeIds = listOf(tagged.id!!),
        )

        assertEquals(
            listOf(TodoAssignedEvent(todo.id, member.id!!, tagged.id!!, "task")),
            publishedEvents().filterIsInstance<TodoAssignedEvent>()
        )
        assertTrue(publishedEvents().none { it is TodoTaggedEvent })
    }

    @Test
    fun `editTodo with null assigneeIds leaves ownerAssigned unchanged`() {
        val tagged = memberWithId(2L)
        val todo = ownedTodoWithTags(plain = listOf(tagged))
        todo.ownerAssigned = true
        stubEdit(todo, friends = listOf(tagged))

        todoService.editTodo(loginMember, todo.id, "task", "content")
        assertTrue(todo.ownerAssigned)

        todoService.editTodo(loginMember, todo.id, "task", "content", tagFriendIds = listOf(tagged.id!!))
        assertTrue(todo.ownerAssigned)
        assertFalse(todo.isAssigned(tagged))
    }

    @Test
    fun `untagSelf removes assignment with tag`() {
        val owner = memberWithId(2L)
        val todo = Todo(owner, "task", "content", 0)
        todo.addTag(member)
        todo.setAssigned(member, true)
        stubAssignment(todo, member)

        todoService.untagSelf(loginMember, todo.id)

        assertTrue(todo.tags.isEmpty())
        assertFalse(todo.isAssigned(member))
        assertTrue(todo.assignedMembers().isEmpty())
    }

    // ========== Replace Assignees Tests ==========

    @Test
    fun `replaceAssignees loads the todo with a pessimistic write lookup`() {
        val tagged = memberWithId(2L)
        val todo = ownedTodoWithTags(plain = listOf(tagged))
        stubReplace(todo)

        clearInvocations(todoRepository)
        todoService.replaceAssignees(loginMember, todo.id, listOf(tagged.id!!))

        verify(todoRepository).findByIdForUpdate(todo.id)
    }

    @Test
    fun `owner replaces assignees with a tagged member and themself`() {
        val tagged = memberWithId(2L)
        val other = memberWithId(3L)
        val todo = ownedTodoWithTags(plain = listOf(tagged, other))
        stubReplace(todo)

        val response = todoService.replaceAssignees(
            loginMember, todo.id, listOf(tagged.id!!, member.id!!, tagged.id!!)
        )

        assertTrue(todo.ownerAssigned)
        assertTrue(todo.isAssigned(tagged))
        assertFalse(todo.isAssigned(other))
        assertEquals(listOf(member.id, 2L), response.assignees.map { it.id })
        assertTrue(response.isAssignedToMe)
        assertEquals(
            listOf(TodoAssignedEvent(todo.id, member.id!!, tagged.id!!, "task")),
            publishedEvents().filterIsInstance<TodoAssignedEvent>()
        )
        assertTrue(publishedEvents().none { it is TodoTaggedEvent })
    }

    @Test
    fun `tagged member assigns another tagged member and the owner and both are notified`() {
        val owner = memberWithId(2L)
        val other = memberWithId(3L)
        val todo = taggedTodo(owner, member, other)
        stubReplace(todo)

        val response = todoService.replaceAssignees(loginMember, todo.id, listOf(other.id!!, owner.id!!))

        assertTrue(todo.ownerAssigned)
        assertTrue(todo.isAssigned(other))
        assertFalse(todo.isAssigned(member))
        assertEquals(listOf(2L, 3L), response.assignees.map { it.id })
        assertFalse(response.isAssignedToMe)
        assertEquals(
            listOf(
                TodoAssignedEvent(todo.id, member.id!!, owner.id!!, "task"),
                TodoAssignedEvent(todo.id, member.id!!, other.id!!, "task"),
            ),
            publishedEvents().filterIsInstance<TodoAssignedEvent>()
        )
    }

    @Test
    fun `tagged member assigning themself publishes no event`() {
        val owner = memberWithId(2L)
        val todo = taggedTodo(owner, member)
        stubReplace(todo)

        val response = todoService.replaceAssignees(loginMember, todo.id, listOf(member.id!!))

        assertTrue(todo.isAssigned(member))
        assertFalse(todo.ownerAssigned)
        assertTrue(response.isAssignedToMe)
        assertEquals(listOf(member.id), response.assignees.map { it.id })
        assertTrue(publishedEvents().none { it is TodoAssignedEvent })
    }

    @Test
    fun `replaceAssignees with an empty list clears every assignment without events`() {
        val owner = memberWithId(2L)
        val other = memberWithId(3L)
        val todo = taggedTodo(owner, member, other)
        todo.ownerAssigned = true
        todo.setAssigned(member, true)
        todo.setAssigned(other, true)
        stubReplace(todo)

        val response = todoService.replaceAssignees(loginMember, todo.id, emptyList())

        assertFalse(todo.ownerAssigned)
        assertTrue(todo.tags.none { it.assigned })
        assertTrue(response.assignees.isEmpty())
        assertFalse(response.isAssignedToMe)
        assertTrue(publishedEvents().isEmpty())
    }

    @Test
    fun `replaceAssignees does not renotify members who stay assigned`() {
        val owner = memberWithId(2L)
        val kept = memberWithId(3L)
        val added = memberWithId(4L)
        val todo = taggedTodo(owner, member, kept, added)
        todo.ownerAssigned = true
        todo.setAssigned(kept, true)
        stubReplace(todo)

        todoService.replaceAssignees(loginMember, todo.id, listOf(owner.id!!, kept.id!!, added.id!!))

        assertEquals(
            listOf(4L),
            publishedEvents().filterIsInstance<TodoAssignedEvent>().map { it.assignedMemberId }
        )
    }

    @Test
    fun `replaceAssignees rejects a non participant id and changes nothing`() {
        val tagged = memberWithId(2L)
        val assigned = memberWithId(3L)
        val todo = ownedTodoWithTags(assigned = listOf(assigned), plain = listOf(tagged))
        stubReplace(todo)

        val exception = assertThrows<BadRequestException> {
            todoService.replaceAssignees(loginMember, todo.id, listOf(member.id!!, tagged.id!!, 99L))
        }

        assertEquals("todo.assignee.notParticipant", exception.message)
        assertFalse(todo.ownerAssigned)
        assertFalse(todo.isAssigned(tagged))
        assertTrue(todo.isAssigned(assigned))
        assertTrue(publishedEvents().isEmpty())
    }

    @Test
    fun `replaceAssignees by a non participant is rejected and changes nothing`() {
        val owner = memberWithId(2L)
        val tagged = memberWithId(3L)
        val todo = Todo(owner, "task", "content", 0)
        todo.addTag(tagged)
        stubReplace(todo)

        val exception = assertThrows<IllegalArgumentException> {
            todoService.replaceAssignees(loginMember, todo.id, listOf(owner.id!!, tagged.id!!))
        }

        assertEquals("Todo assignment is not allowed", exception.message)
        assertFalse(todo.ownerAssigned)
        assertFalse(todo.isAssigned(tagged))
        assertTrue(publishedEvents().isEmpty())
    }

    @Test
    fun `replaceAssignees keeps tags tag order and position unchanged`() {
        val owner = memberWithId(2L)
        val first = memberWithId(3L)
        val second = memberWithId(4L)
        val todo = taggedTodo(owner, second, member, first)
        todo.tags.forEachIndexed { index, tag -> tag.tagOrder = 10 + index }
        todo.position = 7
        stubReplace(todo)

        todoService.replaceAssignees(loginMember, todo.id, listOf(first.id!!, second.id!!))

        assertEquals(listOf(4L, 1L, 3L), todo.tags.map { it.member.id })
        assertEquals(listOf(10, 11, 12), todo.tags.map { it.tagOrder })
        assertEquals(7, todo.position)
        verifyNoInteractions(friendService)
    }

    private fun publishedEvents(): List<Any?> =
        mockingDetails(eventPublisher).invocations
            .filter { it.method.name == "publishEvent" }
            .map { it.arguments[0] }

    /** Stubs a fresh create for [loginMember]; returns an accessor for the saved todo. */
    private fun stubCreate(friends: List<Member>, others: List<Member> = emptyList()): () -> Todo {
        var savedTodo: Todo? = null
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        (friends + others).forEach { `when`(memberRepository.findById(it.id!!)).thenReturn(Optional.of(it)) }
        friends.forEach { `when`(friendService.isFriend(member, it)).thenReturn(true) }
        others.forEach { `when`(friendService.isFriend(member, it)).thenReturn(false) }
        `when`(todoRepository.findMinPositionByMemberAndStatus(anyArg(), anyArg())).thenReturn(0)
        `when`(todoRepository.save(any(Todo::class.java))).thenAnswer { invocation ->
            invocation.getArgument<Todo>(0).also { savedTodo = it }
        }
        return { savedTodo!! }
    }

    private fun ownedTodoWithTags(assigned: List<Member> = emptyList(), plain: List<Member> = emptyList()): Todo {
        val todo = Todo(member, "task", "content", 0)
        (assigned + plain).sortedBy { it.id }.forEach(todo::addTag)
        assigned.forEach { todo.setAssigned(it, true) }
        return todo
    }

    private fun stubEdit(todo: Todo, friends: List<Member>) {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findById(todo.id)).thenReturn(Optional.of(todo))
        friends.forEach {
            `when`(memberRepository.findById(it.id!!)).thenReturn(Optional.of(it))
            `when`(friendService.isFriend(member, it)).thenReturn(true)
        }
    }

    /** A todo owned by [owner] with [tagged] tagged in the given order. */
    private fun taggedTodo(owner: Member, vararg tagged: Member): Todo {
        val todo = Todo(owner, "task", "content", 0)
        tagged.forEach(todo::addTag)
        return todo
    }

    private fun stubReplace(todo: Todo) {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(todoRepository.findByIdForUpdate(todo.id)).thenReturn(Optional.of(todo))
    }

    private fun stubAssignment(todo: Todo, target: Member) {
        `when`(memberRepository.findById(loginMember.id)).thenReturn(Optional.of(member))
        `when`(memberRepository.findById(target.id!!)).thenReturn(Optional.of(target))
        `when`(todoRepository.findById(todo.id)).thenReturn(Optional.of(todo))
    }

    // ========== Helper Methods ==========

    private fun createTodo(title: String, status: TodoStatus, position: Int): Todo {
        return Todo(
            member,
            title,
            "content",
            position,
            status,
            completedDate = if (status == TodoStatus.DONE) LocalDateTime.now() else null,
        )
    }

}
