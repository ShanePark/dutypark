package com.tistory.shanepark.dutypark.todo.controller

import com.tistory.shanepark.dutypark.RestDocsTest
import com.tistory.shanepark.dutypark.todo.domain.entity.Todo
import com.tistory.shanepark.dutypark.todo.domain.entity.TodoStatus
import com.tistory.shanepark.dutypark.todo.repository.TodoRepository
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.http.MediaType
import org.springframework.restdocs.mockmvc.MockMvcRestDocumentation.document
import org.springframework.restdocs.mockmvc.RestDocumentationRequestBuilders
import org.springframework.restdocs.payload.FieldDescriptor
import org.springframework.restdocs.payload.JsonFieldType
import org.springframework.restdocs.payload.PayloadDocumentation.*
import org.springframework.restdocs.request.RequestDocumentation.parameterWithName
import org.springframework.restdocs.request.RequestDocumentation.pathParameters
import org.springframework.restdocs.request.RequestDocumentation.queryParameters
import org.springframework.test.web.servlet.result.MockMvcResultHandlers
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath
import org.springframework.test.web.servlet.result.MockMvcResultMatchers.status
import java.time.LocalDate

class TodoControllerTest : RestDocsTest() {

    @Autowired
    lateinit var todoRepository: TodoRepository

    private val fixedDate = LocalDate.of(2025, 1, 15)

    @Test
    fun `todoList test`() {
        todoRepository.saveAll(
            listOf(
                Todo(
                    member = TestData.member,
                    title = "Todo 1",
                    content = "Content 1",
                    position = 1
                ),
                Todo(
                    member = TestData.member,
                    title = "Todo 2",
                    content = "Content 2",
                    position = 2
                )
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$[0].title").value("Todo 1"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-list",
                    responseFields(*todoResponseFields("[]."))
                )
            )
    }

    @Test
    fun `addTodo test`() {
        val json = """
            {
                "title": "New Todo",
                "content": "New Content",
                "dueDate": "2025-12-31",
                "attachmentSessionId": null,
                "orderedAttachmentIds": []
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.title").value("New Todo"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/create",
                    requestFields(*todoRequestFields()),
                    responseFields(*todoResponseFields())
                )
            )
    }

    @Test
    fun `creating the same todo status title and content ignores due date and returns the existing row`() {
        val firstJson = """
            {
                "title": "duplicate-policy-todo",
                "content": "same content",
                "status": "TODO",
                "dueDate": "2025-12-31",
                "attachmentSessionId": null,
                "orderedAttachmentIds": []
            }
        """.trimIndent()
        val secondJson = firstJson.replace("2025-12-31", "2026-12-31")
        val differentStatusJson = secondJson.replace("\"status\": \"TODO\"", "\"status\": \"IN_PROGRESS\"")

        val first = mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(firstJson)
                .withAuth(TestData.member)
        ).andExpect(status().isOk).andReturn()
        val second = mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(secondJson)
                .withAuth(TestData.member)
        ).andExpect(status().isOk).andReturn()
        val third = mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(differentStatusJson)
                .withAuth(TestData.member)
        ).andExpect(status().isOk).andReturn()

        assertThat(objectMapper.readTree(first.response.contentAsString).get("id").stringValue())
            .isEqualTo(objectMapper.readTree(second.response.contentAsString).get("id").stringValue())
        assertThat(objectMapper.readTree(third.response.contentAsString).get("id").stringValue())
            .isNotEqualTo(objectMapper.readTree(first.response.contentAsString).get("id").stringValue())
        assertThat(todoRepository.countByMemberId(TestData.member.id!!)).isEqualTo(2)
    }

    @Test
    fun `editTodo test`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        val json = """
            {
                "title": "Updated Todo",
                "content": "Updated Content",
                "dueDate": "2025-12-31",
                "attachmentSessionId": null,
                "orderedAttachmentIds": []
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.title").value("Updated Todo"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/update",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    ),
                    requestFields(*todoRequestFields()),
                    responseFields(*todoResponseFields())
                )
            )
    }

    @Test
    fun `deleteTodo test`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/delete",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    )
                )
            )
    }

    @Test
    fun `delete completed todos deletes owned items and removes own tags from tagged items`() {
        val completed = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Completed Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )
        val completedByOtherMember = Todo(
            member = TestData.member2,
            title = "Other Completed Todo",
            content = "Content",
            position = 0,
            status = TodoStatus.DONE,
            completedDate = java.time.LocalDateTime.now(),
        ).also { it.addTag(TestData.member) }
        todoRepository.save(completedByOtherMember)
        val completedByOtherMemberWithoutTag = todoRepository.save(
            Todo(
                member = TestData.member2,
                title = "Other Untagged Completed Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )
        val active = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Active Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO,
            )
        )

        val json = """
            {
                "todoIds": [
                    "${completed.id}",
                    "${completed.id}",
                    "${completedByOtherMember.id}",
                    "${completedByOtherMemberWithoutTag.id}",
                    "${active.id}"
                ]
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/completed")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.deletedCount").value(1))
            .andExpect(jsonPath("$.untaggedCount").value(1))
            .andExpect(jsonPath("$.count").value(1))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/delete-completed",
                    requestFields(
                        fieldWithPath("todoIds").description("UUIDs selected from the completed column")
                    ),
                    responseFields(
                        fieldWithPath("deletedCount").description("Number of owned completed todos deleted"),
                        fieldWithPath("untaggedCount").description("Number of current user's tags removed from completed todos"),
                        fieldWithPath("count").description("Legacy alias for deletedCount")
                    )
                )
            )

        em.flush()
        em.clear()
        assertThat(todoRepository.findById(completed.id)).isEmpty
        assertThat(todoRepository.findById(completedByOtherMember.id)).isPresent
        assertThat(todoRepository.findById(completedByOtherMember.id).orElseThrow().tags).isEmpty()
        assertThat(todoRepository.findById(completedByOtherMemberWithoutTag.id)).isPresent
        assertThat(todoRepository.findById(active.id)).isPresent
    }

    @Test
    fun `updatePosition test`() {
        val saved1 = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo 1",
                content = "Content 1",
                position = 1
            )
        )

        val saved2 = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo 2",
                content = "Content 2",
                position = 2
            )
        )

        val json = """
            [
                "${saved2.id}",
                "${saved1.id}"
            ]
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/position")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/update-position",
                    requestFields(
                        fieldWithPath("[]").description("Todo ID List")
                    )
                )
            )
    }

    @Test
    fun `completedTodoList test`() {
        val completed = Todo(
            member = TestData.member,
            title = "Todo Completed",
            content = "Content Completed",
            position = 0,
            status = TodoStatus.DONE,
            completedDate = java.time.LocalDateTime.now(),
        )
        todoRepository.save(completed)

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/completed")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$[0].status").value("DONE"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-completed-list",
                    responseFields(*todoResponseFields("[]."))
                )
            )
    }

    @Test
    fun `completeTodo test`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/complete", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("DONE"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/complete",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    ),
                    responseFields(*todoResponseFields())
                )
            )
    }

    @Test
    fun `reopenTodo test`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/reopen", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("TODO"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/reopen",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    ),
                    responseFields(*todoResponseFields())
                )
            )
    }

    @Test
    fun `tag and untag friend endpoints`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)

        val todo = todoRepository.save(
            Todo(
                member = owner,
                title = "Tagged Todo",
                content = "Content",
                position = 0
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos/{id}/tags/{friendId}", todo.id, friend.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(owner)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "todos/tag-friend",
                    pathParameters(
                        parameterWithName("id").description("Todo ID"),
                        parameterWithName("friendId").description("Friend member ID to tag")
                    )
                )
            )

        em.flush()
        em.clear()
        val taggedTodo = todoRepository.findById(todo.id).orElseThrow()
        org.assertj.core.api.Assertions.assertThat(taggedTodo.tags).hasSize(1)

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/{id}/tags/{friendId}", todo.id, friend.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(owner)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "todos/untag-friend",
                    pathParameters(
                        parameterWithName("id").description("Todo ID"),
                        parameterWithName("friendId").description("Friend member ID to untag")
                    )
                )
            )

        em.flush()
        em.clear()
        val untaggedTodo = todoRepository.findById(todo.id).orElseThrow()
        org.assertj.core.api.Assertions.assertThat(untaggedTodo.tags).isEmpty()
    }

    @Test
    fun `untagSelf removes own tag`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)

        val todo = todoRepository.save(
            Todo(
                member = owner,
                title = "Tagged Todo",
                content = "Content",
                position = 0
            ).apply { addTag(friend) }
        )
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/{id}/tags", todo.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(friend)
        )
            .andExpect(status().isOk)
            .andDo(
                document(
                    "todos/untag-self",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    )
                )
            )

        em.flush()
        em.clear()
        val refreshed = todoRepository.findById(todo.id).orElseThrow()
        org.assertj.core.api.Assertions.assertThat(refreshed.tags).isEmpty()
    }

    @Test
    fun `tag friend returns code-first unauthorized when target is not friend`() {
        val owner = TestData.member
        val stranger = TestData.member2

        val todo = todoRepository.save(
            Todo(
                member = owner,
                title = "Tagged Todo",
                content = "Content",
                position = 0
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos/{id}/tags/{friendId}", todo.id, stranger.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(owner)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.tag.notFriend"))
    }

    // Assignees change through the owner's form or the replace-all endpoint, never per member.
    @Test
    fun `inline assignee endpoints are gone and leave the assignment unchanged`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)

        val todo = todoRepository.save(
            Todo(
                member = owner,
                title = "Assigned Todo",
                content = "Content",
                position = 0
            ).apply {
                addTag(friend)
                ownerAssigned = true
            }
        )
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}/assignees/{memberId}", todo.id, friend.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(owner)
        )
            .andExpect(status().isNotFound)
            .andExpect(jsonPath("$.code").value("common.notFound"))

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/{id}/assignees/{memberId}", todo.id, owner.id!!)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(friend)
        )
            .andExpect(status().isNotFound)
            .andExpect(jsonPath("$.code").value("common.notFound"))

        em.flush()
        em.clear()
        val refreshed = todoRepository.findById(todo.id).orElseThrow()
        assertThat(refreshed.tags.single().assigned).isFalse()
        assertThat(refreshed.ownerAssigned).isTrue()
    }

    @Test
    fun `tagged member replaces assignees`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)

        val todo = todoRepository.save(
            Todo(
                member = owner,
                title = "Assigned Todo",
                content = "Content",
                position = 0
            ).apply { addTag(friend) }
        )
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}/assignees", todo.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content("""{ "assigneeIds": [${owner.id}, ${friend.id}] }""")
                .withAuth(friend)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.id").value(todo.id.toString()))
            .andExpect(jsonPath("$.assignees.length()").value(2))
            .andExpect(jsonPath("$.assignees[0].id").value(owner.id!!))
            .andExpect(jsonPath("$.assignees[1].id").value(friend.id!!))
            .andExpect(jsonPath("$.isAssignedToMe").value(true))
            .andExpect(jsonPath("$.isTagged").value(true))
            .andDo(
                document(
                    "todos/assignees",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    ),
                    requestFields(
                        fieldWithPath("assigneeIds").type(JsonFieldType.ARRAY)
                            .description("담당자 회원 ID 전체 목록 (작성자 또는 태그된 참여자만 가능, 빈 배열이면 모두 해제, 중복 무시)")
                    ),
                    responseFields(*todoResponseFields())
                )
            )

        em.flush()
        em.clear()
        val refreshed = todoRepository.findById(todo.id).orElseThrow()
        assertThat(refreshed.ownerAssigned).isTrue()
        assertThat(refreshed.tags.single().assigned).isTrue()
    }

    @Test
    fun `replace assignees rejects a non participant caller or id and changes nothing`() {
        val owner = TestData.member
        val friend = TestData.member2
        val stranger = TestData.admin
        makeThemFriend(owner, friend)

        val todo = todoRepository.save(
            Todo(
                member = owner,
                title = "Assigned Todo",
                content = "Content",
                position = 0
            ).apply { addTag(friend) }
        )
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}/assignees", todo.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content("""{ "assigneeIds": [${owner.id}] }""")
                .withAuth(stranger)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}/assignees", todo.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content("""{ "assigneeIds": [${owner.id}, ${friend.id}, ${stranger.id}] }""")
                .withAuth(owner)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("todo.assignee.notParticipant"))

        em.flush()
        em.clear()
        val refreshed = todoRepository.findById(todo.id).orElseThrow()
        assertThat(refreshed.ownerAssigned).isFalse()
        assertThat(refreshed.tags.single().assigned).isFalse()
    }

    @Test
    fun `create with assigneeIds returns assignees and tags include them`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)
        val json = """
            {
                "title": "Assigned Todo",
                "content": "Content",
                "assigneeIds": [${owner.id}, ${friend.id}]
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(owner)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.assignees.length()").value(2))
            .andExpect(jsonPath("$.assignees[0].id").value(owner.id!!))
            .andExpect(jsonPath("$.assignees[1].id").value(friend.id!!))
            .andExpect(jsonPath("$.isAssignedToMe").value(true))
            .andExpect(jsonPath("$.tags.length()").value(1))
            .andExpect(jsonPath("$.tags[0].id").value(friend.id!!))
    }

    @Test
    fun `board response includes assignees for tagged viewer`() {
        val owner = TestData.member
        val friend = TestData.member2
        makeThemFriend(owner, friend)
        todoRepository.save(
            Todo(
                member = owner,
                title = "Assigned Todo",
                content = "Content",
                position = 0
            ).apply {
                addTag(friend)
                setAssigned(friend, true)
                setAssigned(owner, true)
            }
        )
        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(friend)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo[0].assignees.length()").value(2))
            .andExpect(jsonPath("$.todo[0].assignees[0].id").value(owner.id!!))
            .andExpect(jsonPath("$.todo[0].assignees[1].id").value(friend.id!!))
            .andExpect(jsonPath("$.todo[0].isAssignedToMe").value(true))
            .andExpect(jsonPath("$.todo[0].tags.length()").value(1))
    }

    // ========== Kanban Board Endpoints ==========

    @Test
    fun `getBoard test`() {
        todoRepository.saveAll(
            listOf(
                Todo(
                    member = TestData.member,
                    title = "Todo Task",
                    content = "Todo Content",
                    position = 0,
                    status = TodoStatus.TODO
                ),
                Todo(
                    member = TestData.member,
                    title = "In Progress Task",
                    content = "In Progress Content",
                    position = 0,
                    status = TodoStatus.IN_PROGRESS
                ),
                Todo(
                    member = TestData.member,
                    title = "Done Task",
                    content = "Done Content",
                    position = 0,
                    status = TodoStatus.DONE
                )
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo").isArray)
            .andExpect(jsonPath("$.inProgress").isArray)
            .andExpect(jsonPath("$.done").isArray)
            .andExpect(jsonPath("$.counts.total").value(3))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-board",
                    responseFields(*todoBoardResponseFields())
                )
            )
    }

    @Test
    fun `getByStatus test`() {
        todoRepository.saveAll(
            listOf(
                Todo(
                    member = TestData.member,
                    title = "In Progress 1",
                    content = "Content 1",
                    position = 0,
                    status = TodoStatus.IN_PROGRESS
                ),
                Todo(
                    member = TestData.member,
                    title = "In Progress 2",
                    content = "Content 2",
                    position = 1,
                    status = TodoStatus.IN_PROGRESS
                )
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/status/{status}", "IN_PROGRESS")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andExpect(jsonPath("$[0].status").value("IN_PROGRESS"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-by-status",
                    pathParameters(
                        parameterWithName("status").description("Todo status (TODO, IN_PROGRESS, DONE)")
                    ),
                    responseFields(*todoResponseFields("[]."))
                )
            )
    }

    @Test
    fun `changeStatus test`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """
            {
                "status": "IN_PROGRESS",
                "orderedIds": ["${saved.id}"]
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/change-status",
                    pathParameters(
                        parameterWithName("id").description("Todo ID")
                    ),
                    requestFields(
                        fieldWithPath("status").description("New status (TODO, IN_PROGRESS, DONE)"),
                        fieldWithPath("orderedIds").description("Ordered list of todo IDs in the target column after the move").optional()
                    ),
                    responseFields(*todoResponseFields())
                )
            )
    }

    @Test
    fun `updatePositionsByStatus test`() {
        val saved1 = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "In Progress 1",
                content = "Content 1",
                position = 0,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val saved2 = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "In Progress 2",
                content = "Content 2",
                position = 1,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """
            {
                "status": "IN_PROGRESS",
                "orderedIds": ["${saved2.id}", "${saved1.id}"]
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/positions")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/update-positions-by-status",
                    requestFields(
                        fieldWithPath("status").description("Status of todos being reordered (TODO, IN_PROGRESS, DONE)"),
                        fieldWithPath("orderedIds").description("Ordered list of todo IDs representing new positions")
                    )
                )
            )
    }

    // ========== Due Date Endpoints ==========

    @Test
    fun `getTodosByCalendar test`() {
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Task with due date",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply { dueDate = java.time.LocalDate.of(2025, 6, 15) }
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/calendar")
                .param("year", "2025")
                .param("month", "6")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-calendar",
                    queryParameters(
                        parameterWithName("year").description("Year to query"),
                        parameterWithName("month").description("Month to query (1-12)")
                    ),
                    responseFields(*todoResponseFields("[]."))
                )
            )
    }

    @Test
    fun `getTodosByDue test`() {
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Task due today",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply { dueDate = java.time.LocalDate.of(2025, 6, 15) }
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/due")
                .param("date", "2025-06-15")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-due",
                    queryParameters(
                        parameterWithName("date").description("Date to query (YYYY-MM-DD format)")
                    ),
                    responseFields(*todoResponseFields("[]."))
                )
            )
    }

    @Test
    fun `getOverdueTodos test`() {
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Overdue Task",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply { dueDate = fixedDate.minusDays(1) }
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/overdue")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andDo(MockMvcResultHandlers.print())
            .andDo(
                document(
                    "todos/get-overdue",
                    responseFields(*todoResponseFields("[]."))
                )
            )
    }

    // ========== 401 Unauthorized Tests ==========

    @Test
    fun `todoList without auth returns 401`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
        )
            .andExpect(status().isUnauthorized)
    }

    @Test
    fun `addTodo without auth returns 401`() {
        val json = """{"title": "Test", "content": "Content"}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
        )
            .andExpect(status().isUnauthorized)
    }

    @Test
    fun `getBoard without auth returns 401`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
        )
            .andExpect(status().isUnauthorized)
    }

    // ========== 404 Not Found Tests ==========

    @Test
    fun `editTodo with non-existent id returns 400`() {
        val nonExistentId = java.util.UUID.randomUUID()
        val json = """{"title": "Updated", "content": "Content"}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", nonExistentId)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `deleteTodo with non-existent id returns 400`() {
        val nonExistentId = java.util.UUID.randomUUID()

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/{id}", nonExistentId)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `completeTodo with non-existent id returns 400`() {
        val nonExistentId = java.util.UUID.randomUUID()

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/complete", nonExistentId)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `reopenTodo with non-existent id returns 400`() {
        val nonExistentId = java.util.UUID.randomUUID()

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/reopen", nonExistentId)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `changeStatus with non-existent id returns 400`() {
        val nonExistentId = java.util.UUID.randomUUID()
        val json = """{"status": "IN_PROGRESS", "position": 0}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", nonExistentId)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    // ========== 403/400 Ownership Violation Tests ==========

    @Test
    fun `editTodo by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        val json = """{"title": "Hacked", "content": "Hacked Content"}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
    }

    @Test
    fun `deleteTodo by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.delete("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
        assertThat(todoRepository.findById(saved.id)).isPresent
    }

    @Test
    fun `completeTodo by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/complete", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
    }

    @Test
    fun `reopenTodo by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/reopen", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
    }

    @Test
    fun `changeStatus by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """{"status": "DONE", "position": 0}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
    }

    @Test
    fun `updatePosition by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        val json = """["${saved.id}"]"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/position")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
    }

    @Test
    fun `updatePositionsByStatus by different member returns 403`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """{"status": "IN_PROGRESS", "orderedIds": ["${saved.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/positions")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isForbidden)
            .andExpect(jsonPath("$.code").value("todo.forbidden"))
    }

    // ========== 400 Bad Request - Validation Tests ==========

    @Test
    fun `updatePosition with non-TODO status returns 400`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "In Progress Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """["${saved.id}"]"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/position")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `updatePositionsByStatus with status mismatch returns 400`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """{"status": "IN_PROGRESS", "orderedIds": ["${saved.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/positions")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `getByStatus with invalid status returns 400`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/status/{status}", "INVALID_STATUS")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    @Test
    fun `changeStatus with invalid status returns 400`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """{"status": "INVALID_STATUS", "position": 0}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
    }

    // ========== Edge Case Tests ==========

    @Test
    fun `todoList returns empty array when no todos`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andExpect(jsonPath("$.length()").value(0))
    }

    @Test
    fun `completedTodoList returns empty array when no completed todos`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/completed")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andExpect(jsonPath("$.length()").value(0))
    }

    @Test
    fun `getBoard returns empty lists when no todos`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo").isArray)
            .andExpect(jsonPath("$.todo.length()").value(0))
            .andExpect(jsonPath("$.inProgress").isArray)
            .andExpect(jsonPath("$.inProgress.length()").value(0))
            .andExpect(jsonPath("$.done").isArray)
            .andExpect(jsonPath("$.done.length()").value(0))
            .andExpect(jsonPath("$.counts.total").value(0))
    }

    @Test
    fun `getOverdueTodos returns empty array when no overdue todos`() {
        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/overdue")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$").isArray)
            .andExpect(jsonPath("$.length()").value(0))
    }

    @Test
    fun `member can only see own todos in list`() {
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Member1 Todo",
                content = "Content",
                position = 0
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.length()").value(0))
    }

    @Test
    fun `tagged member sees tagged and own todos ordered by their order value in list`() {
        val taggedTodo = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged Todo",
                content = "Content",
                position = 999
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = -20
            }
        )
        val ownTodo = todoRepository.save(
            Todo(
                member = TestData.member2,
                title = "Own Todo",
                content = "Content",
                position = -10
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$[0].id").value(taggedTodo.id.toString()))
            .andExpect(jsonPath("$[0].isTagged").value(true))
            .andExpect(jsonPath("$[1].id").value(ownTodo.id.toString()))
            .andExpect(jsonPath("$[1].isTagged").value(false))
    }

    @Test
    fun `member can only see own todos in board`() {
        todoRepository.saveAll(
            listOf(
                Todo(member = TestData.member, title = "Member1 Todo", content = "", position = 0, status = TodoStatus.TODO),
                Todo(member = TestData.member, title = "Member1 In Progress", content = "", position = 0, status = TodoStatus.IN_PROGRESS),
                Todo(member = TestData.member, title = "Member1 Done", content = "", position = 0, status = TodoStatus.DONE)
            )
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.counts.total").value(0))
    }

    @Test
    fun `tagged member can see tagged todo in board`() {
        val todo = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply { addTag(TestData.member2) }
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.counts.total").value(1))
            .andExpect(jsonPath("$.todo[0].id").value(todo.id.toString()))
            .andExpect(jsonPath("$.todo[0].isTagged").value(true))
            .andExpect(jsonPath("$.todo[0].owner").value(TestData.member.name))
    }

    @Test
    fun `tagged and own todos interleave by order in board`() {
        todoRepository.save(
            Todo(
                member = TestData.member2,
                title = "Own First",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )
        todoRepository.save(
            Todo(
                member = TestData.member2,
                title = "Own Last",
                content = "Content",
                position = 2,
                status = TodoStatus.TODO
            )
        )
        val taggedTodo = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged Middle",
                content = "Content",
                position = 99,
                status = TodoStatus.TODO
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = 1
            }
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo[0].title").value("Own First"))
            .andExpect(jsonPath("$.todo[0].isTagged").value(false))
            .andExpect(jsonPath("$.todo[1].id").value(taggedTodo.id.toString()))
            .andExpect(jsonPath("$.todo[1].isTagged").value(true))
            .andExpect(jsonPath("$.todo[2].title").value("Own Last"))
            .andExpect(jsonPath("$.todo[2].isTagged").value(false))
    }

    @Test
    fun `tagged todos are sorted by tag order in board`() {
        todoRepository.save(
            Todo(
                member = TestData.member2,
                title = "Own Todo",
                content = "Content",
                position = -10,
                status = TodoStatus.TODO
            )
        )
        val firstTagged = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "First Tagged Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = -30
            }
        )
        val secondTagged = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Second Tagged Todo",
                content = "Content",
                position = 99,
                status = TodoStatus.TODO
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = -20
            }
        )

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo[0].id").value(firstTagged.id.toString()))
            .andExpect(jsonPath("$.todo[0].title").value("First Tagged Todo"))
            .andExpect(jsonPath("$.todo[1].id").value(secondTagged.id.toString()))
            .andExpect(jsonPath("$.todo[1].title").value("Second Tagged Todo"))
            .andExpect(jsonPath("$.todo[2].title").value("Own Todo"))
    }

    @Test
    fun `changeStatus from TODO to DONE sets completedDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """{"status": "DONE", "orderedIds": ["${saved.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("DONE"))
            .andExpect(jsonPath("$.completedDate").isNotEmpty)
    }

    @Test
    fun `tagged member can change status without orderedIds`() {
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Existing In Progress",
                content = "Content",
                position = 1,
                status = TodoStatus.IN_PROGRESS
            )
        )
        val taggedTodo = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply { addTag(TestData.member2) }
        )

        val json = """{"status": "IN_PROGRESS"}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", taggedTodo.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.position").value(0))
            .andExpect(jsonPath("$.isTagged").value(true))
    }

    @Test
    fun `owner can change status without orderedIds`() {
        todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Existing In Progress",
                content = "Content",
                position = 1,
                status = TodoStatus.IN_PROGRESS
            )
        )
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """{"status": "IN_PROGRESS"}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.position").value(0))
            .andExpect(jsonPath("$.isTagged").value(false))
    }

    @Test
    fun `owner cannot reorder within same status without orderedIds`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """{"status": "TODO"}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isBadRequest)
            .andExpect(jsonPath("$.code").value("todo.reorder.orderedIds.required"))
    }

    @Test
    fun `changeStatus from DONE to TODO clears completedDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )

        val json = """{"status": "TODO", "orderedIds": ["${saved.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("TODO"))
            .andExpect(jsonPath("$.completedDate").isEmpty)
    }

    @Test
    fun `changeStatus to same status reorders positions`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 5,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """{"status": "IN_PROGRESS", "orderedIds": ["${saved.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.position").value(0))
    }

    @Test
    fun `addTodo with dueDate sets dueDate correctly`() {
        val json = """
            {
                "title": "Todo with due date",
                "content": "Content",
                "dueDate": "2025-06-15"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.dueDate").value("2025-06-15"))
    }

    @Test
    fun `editTodo can update dueDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            )
        )

        val json = """
            {
                "title": "Updated Todo",
                "content": "Updated Content",
                "dueDate": "2025-12-25"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.dueDate").value("2025-12-25"))
    }

    @Test
    fun `editTodo can clear dueDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 1
            ).apply { dueDate = java.time.LocalDate.of(2025, 6, 15) }
        )

        val json = """
            {
                "title": "Updated Todo",
                "content": "Updated Content",
                "dueDate": null
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.dueDate").isEmpty)
    }

    // ========== addTodo with Status Tests ==========

    @Test
    fun `addTodo with IN_PROGRESS status creates todo in IN_PROGRESS`() {
        val json = """
            {
                "title": "In Progress Todo",
                "content": "Content",
                "status": "IN_PROGRESS"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.title").value("In Progress Todo"))
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.completedDate").isEmpty)
    }

    @Test
    fun `addTodo with DONE status creates todo with completedDate`() {
        val json = """
            {
                "title": "Completed Todo",
                "content": "Content",
                "status": "DONE"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.title").value("Completed Todo"))
            .andExpect(jsonPath("$.status").value("DONE"))
            .andExpect(jsonPath("$.completedDate").isNotEmpty)
    }

    @Test
    fun `addTodo without status defaults to TODO`() {
        val json = """
            {
                "title": "Default Status Todo",
                "content": "Content"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("TODO"))
    }

    @Test
    fun `addTodo with status and dueDate`() {
        val json = """
            {
                "title": "Scheduled In Progress",
                "content": "Content",
                "status": "IN_PROGRESS",
                "dueDate": "2025-12-31"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.post("/api/todos")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.dueDate").value("2025-12-31"))
    }

    // ========== editTodo with Status Change Tests ==========

    @Test
    fun `editTodo with status change from TODO to IN_PROGRESS`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """
            {
                "title": "Updated Todo",
                "content": "Updated Content",
                "status": "IN_PROGRESS"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.completedDate").isEmpty)
    }

    @Test
    fun `editTodo with status change from TODO to DONE sets completedDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """
            {
                "title": "Completed Todo",
                "content": "Content",
                "status": "DONE"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("DONE"))
            .andExpect(jsonPath("$.completedDate").isNotEmpty)
    }

    @Test
    fun `editTodo with status change from DONE to TODO clears completedDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Completed Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )

        val json = """
            {
                "title": "Reopened Todo",
                "content": "Content",
                "status": "TODO"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("TODO"))
            .andExpect(jsonPath("$.completedDate").isEmpty)
    }

    @Test
    fun `editTodo with status change from DONE to IN_PROGRESS clears completedDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Completed Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.DONE,
                completedDate = java.time.LocalDateTime.now(),
            )
        )

        val json = """
            {
                "title": "In Progress Todo",
                "content": "Content",
                "status": "IN_PROGRESS"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.completedDate").isEmpty)
    }

    @Test
    fun `editTodo with status change from IN_PROGRESS to DONE sets completedDate`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "In Progress Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """
            {
                "title": "Completed Todo",
                "content": "Content",
                "status": "DONE"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("DONE"))
            .andExpect(jsonPath("$.completedDate").isNotEmpty)
    }

    @Test
    fun `editTodo without status does not change existing status`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "In Progress Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """
            {
                "title": "Updated Title",
                "content": "Updated Content"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.title").value("Updated Title"))
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
    }

    @Test
    fun `editTodo with same status does not change position`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "In Progress Todo",
                content = "Content",
                position = 5,
                status = TodoStatus.IN_PROGRESS
            )
        )

        val json = """
            {
                "title": "Updated Title",
                "content": "Updated Content",
                "status": "IN_PROGRESS"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.position").value(5))
    }

    @Test
    fun `editTodo with status and dueDate together`() {
        val saved = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Todo",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )

        val json = """
            {
                "title": "Updated Todo",
                "content": "Updated Content",
                "status": "IN_PROGRESS",
                "dueDate": "2025-12-31"
            }
        """.trimIndent()

        mockMvc.perform(
            RestDocumentationRequestBuilders.put("/api/todos/{id}", saved.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.dueDate").value("2025-12-31"))
    }

    // ========== Tagged Todo Ordering Endpoints ==========

    @Test
    fun `tagged member reorders tagged cards via positions endpoint`() {
        val first = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged A",
                content = "Content",
                position = 100,
                status = TodoStatus.TODO
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = 0
            }
        )
        val second = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged B",
                content = "Content",
                position = 200,
                status = TodoStatus.TODO
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = 1
            }
        )

        val json = """{"status": "TODO", "orderedIds": ["${second.id}", "${first.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/positions")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)

        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo[0].id").value(second.id.toString()))
            .andExpect(jsonPath("$.todo[0].isTagged").value(true))
            .andExpect(jsonPath("$.todo[1].id").value(first.id.toString()))
            .andExpect(jsonPath("$.todo[1].isTagged").value(true))
    }

    @Test
    fun `owner reorders mixed own and tagged column and order persists`() {
        val own = todoRepository.save(
            Todo(
                member = TestData.member2,
                title = "Own Card",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            )
        )
        val tagged = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Tagged Card",
                content = "Content",
                position = 99,
                status = TodoStatus.TODO
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = 1
            }
        )

        val json = """{"status": "TODO", "orderedIds": ["${tagged.id}", "${own.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/positions")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)

        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo[0].id").value(tagged.id.toString()))
            .andExpect(jsonPath("$.todo[0].isTagged").value(true))
            .andExpect(jsonPath("$.todo[1].id").value(own.id.toString()))
            .andExpect(jsonPath("$.todo[1].isTagged").value(false))
    }

    @Test
    fun `tagged member drags tagged card across columns with orderedIds`() {
        val existing = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Existing In Progress",
                content = "Content",
                position = 0,
                status = TodoStatus.IN_PROGRESS
            ).apply {
                addTag(TestData.member2)
                tags.first().tagOrder = 0
            }
        )
        val moving = todoRepository.save(
            Todo(
                member = TestData.member,
                title = "Moving Card",
                content = "Content",
                position = 0,
                status = TodoStatus.TODO
            ).apply { addTag(TestData.member2) }
        )

        val json = """{"status": "IN_PROGRESS", "orderedIds": ["${existing.id}", "${moving.id}"]}"""

        mockMvc.perform(
            RestDocumentationRequestBuilders.patch("/api/todos/{id}/status", moving.id)
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .content(json)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.status").value("IN_PROGRESS"))
            .andExpect(jsonPath("$.isTagged").value(true))

        em.flush()
        em.clear()

        mockMvc.perform(
            RestDocumentationRequestBuilders.get("/api/todos/board")
                .accept(MediaType.APPLICATION_JSON)
                .contentType(MediaType.APPLICATION_JSON)
                .withAuth(TestData.member2)
        )
            .andExpect(status().isOk)
            .andExpect(jsonPath("$.todo.length()").value(0))
            .andExpect(jsonPath("$.inProgress[0].id").value(existing.id.toString()))
            .andExpect(jsonPath("$.inProgress[1].id").value(moving.id.toString()))
    }

    private fun todoRequestFields(): Array<FieldDescriptor> = arrayOf(
        fieldWithPath("title").description("Todo Title"),
        fieldWithPath("content").description("Todo Content"),
        fieldWithPath("status").type("String").optional().description("Todo status (TODO, IN_PROGRESS, DONE)"),
        fieldWithPath("dueDate").type("String").optional().description("Due date for the todo (YYYY-MM-DD)"),
        fieldWithPath("tagFriendIds").type("Array").optional().description("Friend member IDs to tag with the todo"),
        fieldWithPath("assigneeIds").type(JsonFieldType.ARRAY).optional().description("담당자 회원 ID 목록 (본인 포함 가능, null이면 변경 없음)"),
        fieldWithPath("attachmentSessionId").type("UUID").optional().description("첨부 업로드 세션 ID"),
        fieldWithPath("orderedAttachmentIds").type("Array").optional().description("저장 순서를 유지할 첨부 ID 배열")
    )

    private fun todoResponseFields(prefix: String = ""): Array<FieldDescriptor> = arrayOf(
        fieldWithPath("${prefix}id").description("Todo ID"),
        fieldWithPath("${prefix}title").description("Todo Title"),
        fieldWithPath("${prefix}content").description("Todo Content"),
        fieldWithPath("${prefix}position").description("Todo Position"),
        fieldWithPath("${prefix}status").description("Todo Status"),
        fieldWithPath("${prefix}createdDate").description("Created date"),
        fieldWithPath("${prefix}completedDate").description("Completed date"),
        fieldWithPath("${prefix}dueDate").description("Due date"),
        fieldWithPath("${prefix}isOverdue").description("Whether overdue"),
        fieldWithPath("${prefix}isTagged").description("Whether the todo is tagged from another member's board"),
        fieldWithPath("${prefix}owner").description("Owner name of the todo"),
        subsectionWithPath("${prefix}taggedByMember").description("태그된 TODO일 때 소유자 요약 정보").optional(),
        subsectionWithPath("${prefix}tags").description("태그된 멤버 요약 정보 목록").optional(),
        subsectionWithPath("${prefix}assignees").description("담당자 목록 (작성자 우선)"),
        fieldWithPath("${prefix}isAssignedToMe").description("조회자가 담당자인지 여부"),
        fieldWithPath("${prefix}hasAttachments").description("Has attachments")
    )

    private fun todoBoardResponseFields(): Array<FieldDescriptor> = arrayOf(
        fieldWithPath("todo").description("List of TODO status todos"),
        *todoResponseFields("todo[]."),
        fieldWithPath("inProgress").description("List of IN_PROGRESS status todos"),
        *todoResponseFields("inProgress[]."),
        fieldWithPath("done").description("List of DONE status todos"),
        *todoResponseFields("done[]."),
        fieldWithPath("counts").description("Todo counts by status"),
        fieldWithPath("counts.todo").description("Count of TODO status todos"),
        fieldWithPath("counts.inProgress").description("Count of IN_PROGRESS status todos"),
        fieldWithPath("counts.done").description("Count of DONE status todos"),
        fieldWithPath("counts.total").description("Total count of all todos")
    )

}
