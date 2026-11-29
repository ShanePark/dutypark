package com.tistory.shanepark.dutypark.todo.domain.entity

import com.tistory.shanepark.dutypark.common.domain.entity.EntityBase
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import jakarta.persistence.*
import java.time.LocalDate
import java.time.LocalDateTime

@Entity
class Todo(
    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "member_id", nullable = false)
    val member: Member,

    @Column(name = "title", nullable = false, length = 50)
    var title: String,

    @Lob
    @Column(name = "content", nullable = false, columnDefinition = "TEXT")
    var content: String,

    @Column(name = "position")
    var position: Int?,

    @Enumerated(EnumType.STRING)
    @Column(name = "status", nullable = false, length = 20)
    var status: TodoStatus = TodoStatus.TODO,

    @Column(name = "completed_date")
    var completedDate: LocalDateTime? = null,

    @Column(name = "due_date")
    var dueDate: LocalDate? = null,

    ) : EntityBase() {

    @OneToMany(mappedBy = "todo", fetch = FetchType.LAZY, cascade = [CascadeType.ALL], orphanRemoval = true)
    val tags: MutableList<TodoTag> = mutableListOf()

    @Column(name = "owner_assigned", nullable = false)
    var ownerAssigned: Boolean = false

    fun update(title: String, content: String) {
        this.title = title
        this.content = content
    }

    fun hasTag(member: Member): Boolean {
        return tags.any { it.member.id == member.id }
    }

    fun addTag(member: Member) {
        tags.find { it.member.id == member.id }
            ?.let { throw IllegalArgumentException("$member is already tagged in todo $this") }

        val todoTag = TodoTag(this, member)
        tags.add(todoTag)
    }

    fun removeTag(member: Member) {
        val removed = tags.removeAll { it.member.id == member.id }
        if (!removed) {
            throw IllegalArgumentException("$member is not tagged in todo $this")
        }
    }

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

    fun changeStatus(newStatus: TodoStatus, newPosition: Int) {
        val previousStatus = this.status
        this.status = newStatus
        this.position = newPosition

        if (newStatus == TodoStatus.DONE && previousStatus != TodoStatus.DONE) {
            this.completedDate = LocalDateTime.now()
        }
        if (newStatus != TodoStatus.DONE && previousStatus == TodoStatus.DONE) {
            this.completedDate = null
        }
    }

}
