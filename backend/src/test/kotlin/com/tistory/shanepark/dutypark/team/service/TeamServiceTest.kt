package com.tistory.shanepark.dutypark.team.service

import com.tistory.shanepark.dutypark.common.exceptions.ForbiddenException

import com.tistory.shanepark.dutypark.duty.domain.entity.DutyType
import com.tistory.shanepark.dutypark.duty.repository.DutyRepository
import com.tistory.shanepark.dutypark.duty.repository.DutyTypeRepository
import com.tistory.shanepark.dutypark.duty.service.DutyPatternService
import com.tistory.shanepark.dutypark.duty.service.DutyResolver
import com.tistory.shanepark.dutypark.duty.service.ResolvedDuty
import com.tistory.shanepark.dutypark.duty.domain.dto.DutySource
import com.tistory.shanepark.dutypark.common.exceptions.BadRequestException
import com.tistory.shanepark.dutypark.member.domain.entity.Member
import com.tistory.shanepark.dutypark.member.repository.MemberRepository
import com.tistory.shanepark.dutypark.publiccontent.service.PublicContentService
import com.tistory.shanepark.dutypark.security.domain.dto.LoginMember
import com.tistory.shanepark.dutypark.team.domain.dto.TeamCreateDto
import com.tistory.shanepark.dutypark.team.domain.entity.Team
import com.tistory.shanepark.dutypark.team.repository.TeamRepository
import ch.qos.logback.classic.Logger as LogbackLogger
import ch.qos.logback.core.read.ListAppender
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.assertThrows
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.extension.ExtendWith
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import com.tistory.shanepark.dutypark.member.block.service.BlockService
import com.tistory.shanepark.dutypark.notification.domain.repository.NotificationRepository
import com.tistory.shanepark.dutypark.notification.service.NotificationService
import com.tistory.shanepark.dutypark.security.config.DutyparkProperties
import org.mockito.InjectMocks
import org.mockito.Mock
import org.mockito.Mockito.`when`
import org.mockito.kotlin.doThrow
import org.mockito.kotlin.doNothing
import org.mockito.kotlin.any
import org.mockito.kotlin.verify
import org.mockito.kotlin.never
import org.mockito.kotlin.spy
import org.mockito.kotlin.whenever
import org.mockito.junit.jupiter.MockitoExtension
import org.slf4j.LoggerFactory
import org.springframework.context.ApplicationEventPublisher
import org.springframework.dao.DataIntegrityViolationException
import org.springframework.test.util.ReflectionTestUtils
import java.time.LocalDate
import java.util.*

@ExtendWith(MockitoExtension::class)
class TeamServiceTest {

    @InjectMocks
    lateinit var service: TeamService

    @Mock
    lateinit var teamRepository: TeamRepository

    @Mock
    lateinit var dutyTypeRepository: DutyTypeRepository

    @Mock
    lateinit var dutyRepository: DutyRepository

    @Mock
    lateinit var memberRepository: MemberRepository

    @Mock
    lateinit var dutyPatternService: DutyPatternService

    @Mock
    lateinit var dutyResolver: DutyResolver

    @Mock
    lateinit var publicContentService: PublicContentService

    @Mock
    lateinit var blockService: BlockService

    @Mock
    lateinit var notificationService: NotificationService

    @Mock
    lateinit var notificationRepository: NotificationRepository

    @Mock
    lateinit var dutyparkProperties: DutyparkProperties

    @Mock
    lateinit var eventPublisher: ApplicationEventPublisher

    @Test
    fun `checkCanManage returns code-first auth exception for non-manager`() {
        val team = Team("Test Team")
        ReflectionTestUtils.setField(team, "id", 1L)
        `when`(teamRepository.findById(1L)).thenReturn(Optional.of(team))

        val exception = assertThrows<ForbiddenException> {
            service.checkCanManage(LoginMember(id = 10L, name = "viewer"), 1L)
        }

        assertThat(exception.message).isEqualTo("team.manage.forbidden")
    }

    @Test
    fun `checkCanAdmin returns code-first auth exception for non-admin`() {
        val team = Team("Test Team")
        val admin = Member(name = "Admin")
        ReflectionTestUtils.setField(team, "id", 1L)
        ReflectionTestUtils.setField(admin, "id", 1L)
        team.changeAdmin(admin)
        `when`(teamRepository.findById(1L)).thenReturn(Optional.of(team))

        val exception = assertThrows<ForbiddenException> {
            service.checkCanAdmin(LoginMember(id = 2L, name = "manager"), 1L)
        }

        assertThat(exception.message).isEqualTo("team.admin.required")
    }

    @Test
    fun `stale manager and admin rows for a member outside the team grant no team rights`() {
        val team = Team("Test Team")
        val staleAdmin = Member(name = "Former Admin")
        val staleManager = Member(name = "Former Manager")
        ReflectionTestUtils.setField(team, "id", 1L)
        ReflectionTestUtils.setField(staleAdmin, "id", 2L)
        ReflectionTestUtils.setField(staleManager, "id", 3L)
        staleManager.team = team
        team.addManager(staleManager)
        team.changeAdmin(staleAdmin)
        staleManager.team = null
        whenever(teamRepository.findById(1L)).thenReturn(Optional.of(team))

        assertThat(team.isManager(staleManager.id)).isFalse
        assertThat(team.isManager(staleAdmin.id)).isFalse
        assertThat(team.isAdmin(staleAdmin.id)).isFalse
        assertThrows<ForbiddenException> {
            service.checkCanManage(LoginMember(id = 3L, name = "Former Manager"), 1L)
        }
        assertThrows<ForbiddenException> {
            service.checkCanManage(LoginMember(id = 2L, name = "Former Admin"), 1L)
        }
        assertThrows<ForbiddenException> {
            service.checkCanAdmin(LoginMember(id = 2L, name = "Former Admin"), 1L)
        }
    }

    @Test
    fun `checkCanRead returns code-first auth exception for outsider`() {
        val team = Team("Test Team")
        val outsider = Member(name = "outsider")
        ReflectionTestUtils.setField(team, "id", 1L)
        ReflectionTestUtils.setField(outsider, "id", 3L)
        `when`(teamRepository.findById(1L)).thenReturn(Optional.of(team))
        `when`(memberRepository.findById(3L)).thenReturn(Optional.of(outsider))

        val exception = assertThrows<ForbiddenException> {
            service.checkCanRead(LoginMember(id = 3L, name = "outsider"), 1L)
        }

        assertThat(exception.message).isEqualTo("team.member.required")
    }

    @Test
    fun `change team admin rejects member outside team`() {
        val team = Team("Test Team")
        val outsider = Member(name = "outsider")
        ReflectionTestUtils.setField(team, "id", 1L)
        ReflectionTestUtils.setField(outsider, "id", 3L)
        whenever(teamRepository.findById(1L)).thenReturn(Optional.of(team))
        whenever(memberRepository.findById(3L)).thenReturn(Optional.of(outsider))

        val exception = assertThrows<BadRequestException> {
            service.changeTeamAdmin(teamId = 1L, memberId = 3L)
        }

        assertThat(exception.message).isEqualTo("team.member.notInTeam")
        assertThat(team.admin).isNull()
    }

    @Test
    fun `change team admin logs the previous and new admin identities`() {
        val team = Team("Test Team")
        val previousAdmin = spy(Member(name = "Previous Admin"))
        val newAdmin = spy(Member(name = "New Admin"))
        ReflectionTestUtils.setField(team, "id", 1L)
        ReflectionTestUtils.setField(previousAdmin, "id", 2L)
        ReflectionTestUtils.setField(newAdmin, "id", 3L)
        team.changeAdmin(previousAdmin)
        newAdmin.team = team
        whenever(teamRepository.findById(1L)).thenReturn(Optional.of(team))
        whenever(memberRepository.findById(3L)).thenReturn(Optional.of(newAdmin))

        val logger = LoggerFactory.getLogger(TeamService::class.java) as LogbackLogger
        val appender = ListAppender<ch.qos.logback.classic.spi.ILoggingEvent>().apply {
            context = logger.loggerContext
            start()
        }
        logger.addAppender(appender)
        val actor = LoginMember(id = 11L, name = "Acting Admin", isImpersonating = true, originalMemberId = 12L)
        try {
            service.changeTeamAdmin(teamId = 1L, memberId = 3L, actor = actor)
        } finally {
            logger.detachAppender(appender)
            appender.stop()
        }

        assertThat(appender.list).hasSize(1)
        assertThat(appender.list.single().formattedMessage)
            .contains("Test Team", "2", "3", "Acting Admin", "\"originalMemberId\":12")
            .doesNotContain("Previous Admin", "New Admin", "adminName")
        verify(previousAdmin, never()).name
        verify(newAdmin, never()).name
    }

    @Test
    fun `adding and removing team manager logs identities once for actual changes`() {
        val team = Team("Test Team")
        val manager = Member(name = "Team Manager")
        ReflectionTestUtils.setField(team, "id", 1L)
        ReflectionTestUtils.setField(manager, "id", 2L)
        manager.team = team
        whenever(teamRepository.findById(1L)).thenReturn(Optional.of(team))
        whenever(memberRepository.findById(2L)).thenReturn(Optional.of(manager))
        val actor = LoginMember(id = 11L, name = "Acting Admin", isImpersonating = true, originalMemberId = 12L)

        val logger = LoggerFactory.getLogger(TeamService::class.java) as LogbackLogger
        val appender = ListAppender<ch.qos.logback.classic.spi.ILoggingEvent>().apply {
            context = logger.loggerContext
            start()
        }
        logger.addAppender(appender)
        try {
            service.addTeamManager(teamId = 1L, memberId = 2L, actor = actor)
            service.addTeamManager(teamId = 1L, memberId = 2L, actor = actor)
            service.removeTeamManager(teamId = 1L, memberId = 2L, actor = actor)
            service.removeTeamManager(teamId = 1L, memberId = 2L, actor = actor)
        } finally {
            logger.detachAppender(appender)
            appender.stop()
        }

        assertThat(appender.list).hasSize(2)
        assertThat(appender.list.map { it.formattedMessage })
            .anySatisfy { assertThat(it).contains("team.manager_added", "Test Team", "Team Manager", "Acting Admin") }
            .anySatisfy { assertThat(it).contains("team.manager_removed", "Test Team", "Team Manager", "Acting Admin") }
    }

    @Test
    fun `member can create a team and becomes its admin`() {
        val member = Member(name = "new member")
        ReflectionTestUtils.setField(member, "id", 10L)
        val login = LoginMember(id = 10L, name = member.name)

        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))
        whenever(teamRepository.findByName("new team")).thenReturn(null)
        whenever(teamRepository.saveAndFlush(any<Team>())).thenAnswer { invocation ->
            (invocation.arguments[0] as Team).also {
                ReflectionTestUtils.setField(it, "id", 20L)
            }
        }
        whenever(dutyTypeRepository.saveAndFlush(any<DutyType>())).thenAnswer { invocation ->
            (invocation.arguments[0] as DutyType).also {
                ReflectionTestUtils.setField(it, "id", 30L)
            }
        }

        val result = service.create(login, TeamCreateDto("new team", "description"))

        assertThat(result.id).isEqualTo(20L)
        assertThat(result.adminId).isEqualTo(member.id)
        assertThat(member.team?.id).isEqualTo(result.id)
        assertThat(member.team?.admin).isSameAs(member)
        assertThat(result.description).isEqualTo("description")
        assertThat(result.dutyTypes.map { it.name }).containsExactly("OFF", "WORK")
        assertThat(result.dutyTypes[1].id).isEqualTo(30L)
        assertThat(result.dutyTypes[1].position).isEqualTo(0)
        assertThat(result.dutyTypes[1].color).isEqualTo("#F6D365")
        assertThat(result.dutyTypes[1].hidden).isFalse
        verify(dutyTypeRepository).saveAndFlush(any<DutyType>())
        verify(publicContentService).validateContent("new team")
        verify(publicContentService).validateContent("description")
    }

    @Test
    fun `member cannot create a team with a banned name`() {
        val member = Member(name = "member")
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))
        doThrow(BadRequestException("contentFilter.blocked"))
            .whenever(publicContentService)
            .validateContent("blocked team")

        val exception = assertThrows<BadRequestException> {
            service.create(
                LoginMember(id = member.id!!, name = member.name),
                TeamCreateDto("  blocked team  ", "description"),
            )
        }

        assertThat(exception.message).isEqualTo("contentFilter.blocked")
        verify(publicContentService).validateContent("blocked team")
        verify(teamRepository, never()).saveAndFlush(any())
    }

    @Test
    fun `member cannot create a team with a banned description`() {
        val member = Member(name = "member")
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))
        doNothing().whenever(publicContentService).validateContent("clean team")
        doThrow(BadRequestException("contentFilter.blocked"))
            .whenever(publicContentService)
            .validateContent("blocked description")

        val exception = assertThrows<BadRequestException> {
            service.create(
                LoginMember(id = member.id!!, name = member.name),
                TeamCreateDto("clean team", "blocked description"),
            )
        }

        assertThat(exception.message).isEqualTo("contentFilter.blocked")
        verify(publicContentService).validateContent("clean team")
        verify(publicContentService).validateContent("blocked description")
        verify(teamRepository, never()).saveAndFlush(any())
    }

    @Test
    fun `member cannot create a team when already assigned to one`() {
        val currentTeam = Team("current team")
        val member = Member(name = "member").also { it.team = currentTeam }
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))

        val exception = assertThrows<BadRequestException> {
            service.create(LoginMember(id = member.id!!, name = member.name), TeamCreateDto("new team", ""))
        }

        assertThat(exception.message).isEqualTo("team.member.alreadyAssigned")
        verify(teamRepository, never()).findByName(any())
        verify(teamRepository, never()).saveAndFlush(any())
    }

    @Test
    fun `member cannot create a team with a duplicated name`() {
        val member = Member(name = "member")
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))
        whenever(teamRepository.findByName("existing team")).thenReturn(Team("existing team"))

        val exception = assertThrows<BadRequestException> {
            service.create(LoginMember(id = member.id!!, name = member.name), TeamCreateDto("existing team", ""))
        }

        assertThat(exception.message).isEqualTo("team.name.duplicated")
        verify(teamRepository, never()).saveAndFlush(any())
    }

    @Test
    fun `member team creation trims the name before checking and saving`() {
        val member = Member(name = "member")
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))
        whenever(teamRepository.findByName("trimmed team")).thenReturn(null)
        whenever(teamRepository.saveAndFlush(any<Team>())).thenAnswer { invocation ->
            (invocation.arguments[0] as Team).also {
                ReflectionTestUtils.setField(it, "id", 20L)
            }
        }

        val result = service.create(
            LoginMember(id = member.id!!, name = member.name),
            TeamCreateDto("  trimmed team  ", "description"),
        )

        assertThat(result.name).isEqualTo("trimmed team")
        verify(teamRepository).findByName("trimmed team")
    }

    @Test
    fun `member cannot create a whitespace-only team name`() {
        val member = Member(name = "member")
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))

        val exception = assertThrows<BadRequestException> {
            service.create(LoginMember(id = member.id!!, name = member.name), TeamCreateDto("  ", ""))
        }

        assertThat(exception.message).isEqualTo("team.name.length")
        verify(teamRepository, never()).findByName(any())
        verify(teamRepository, never()).saveAndFlush(any())
    }

    @Test
    fun `member team creation maps a concurrent duplicate name to a bad request`() {
        val member = Member(name = "member")
        ReflectionTestUtils.setField(member, "id", 10L)
        whenever(memberRepository.findMemberWithTeamForUpdate(member.id!!)).thenReturn(Optional.of(member))
        whenever(teamRepository.findByName("racing team")).thenReturn(null)
        whenever(teamRepository.saveAndFlush(any<Team>()))
            .thenThrow(DataIntegrityViolationException("duplicate team name"))

        val exception = assertThrows<BadRequestException> {
            service.create(LoginMember(id = member.id!!, name = member.name), TeamCreateDto("racing team", ""))
        }

        assertThat(exception.message).isEqualTo("team.name.duplicated")
        assertThat(member.team).isNull()
    }

    @Test
    fun `loadShift should return empty shift if member is not in any team`() {
        val longinMember = LoginMember(id = 1L, name = "test")
        val team = Team("Test Team")
        val teamId = 1L
        ReflectionTestUtils.setField(team, "id", teamId)

        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(Member(name = "test")))

        val shifts = service.loadShift(loginMember = longinMember, LocalDate.of(2025, 3, 12))

        assertThat(shifts).isEmpty()
    }

    @Test
    fun `updateDefaultDuty validates the new name before updating`() {
        val team = Team("Test Team")
        ReflectionTestUtils.setField(team, "id", 1L)
        `when`(teamRepository.findById(team.id!!)).thenReturn(Optional.of(team))

        service.updateDefaultDuty(team.id!!, "New default", "#F6D365")

        verify(publicContentService).validateContent("New default")
        assertThat(team.defaultDutyName).isEqualTo("New default")
        assertThat(team.defaultDutyColor).isEqualTo("#F6D365")
    }

    @ParameterizedTest
    @ValueSource(strings = ["#000000", "#ffffff", "#ff0000", "#0000ff", "#123456"])
    fun `default duty color changes accept custom hex colors outside the palette`(color: String) {
        val team = Team("Test Team").apply {
            defaultDutyName = "before"
            defaultDutyColor = "#abcdef"
            defaultDutyAbbreviation = "B"
        }
        whenever(teamRepository.findById(1L)).thenReturn(Optional.of(team))

        service.updateDefaultDuty(1L, "after", color, "A")

        assertThat(team.defaultDutyName).isEqualTo("after")
        assertThat(team.defaultDutyColor).isEqualTo(color)
        assertThat(team.defaultDutyAbbreviation).isEqualTo("A")
    }

    @Test
    fun `legacy default duty color allows name and abbreviation edits`() {
        val team = Team("Test Team").apply { defaultDutyColor = "#abcdef" }
        whenever(teamRepository.findById(1L)).thenReturn(Optional.of(team))

        service.updateDefaultDuty(1L, "after", "#abcdef", "A")

        assertThat(team.defaultDutyName).isEqualTo("after")
        assertThat(team.defaultDutyColor).isEqualTo("#abcdef")
        assertThat(team.defaultDutyAbbreviation).isEqualTo("A")
    }

    @Test
    fun `preserves mixed-case default abbreviations and rejects invalid values`() {
        val team = Team("Test Team")
        ReflectionTestUtils.setField(team, "id", 1L)
        whenever(teamRepository.findById(team.id!!)).thenReturn(Optional.of(team))

        service.updateDefaultDuty(team.id!!, null, null, " n ")

        assertThat(team.defaultDutyAbbreviation).isEqualTo("n")

        service.updateDefaultDuty(team.id!!, null, null, "nAb")

        assertThat(team.defaultDutyAbbreviation).isEqualTo("nAb")

        val exception = assertThrows<IllegalArgumentException> {
            service.updateDefaultDuty(team.id!!, null, null, "1/10")
        }
        assertThat(exception.message).isEqualTo("dutyType.abbreviation.invalid")
        assertThat(team.defaultDutyAbbreviation).isEqualTo("nAb")
    }

    @Test
    fun `updateDefaultDuty does not mutate when the new name is banned`() {
        val team = Team("Test Team")
        ReflectionTestUtils.setField(team, "id", 1L)
        team.defaultDutyName = "Before"
        team.defaultDutyColor = "#abcdef"
        `when`(teamRepository.findById(team.id!!)).thenReturn(Optional.of(team))
        doThrow(BadRequestException("contentFilter.blocked"))
            .whenever(publicContentService)
            .validateContent("blocked")

        assertThrows<BadRequestException> {
            service.updateDefaultDuty(team.id!!, "blocked", "#123456")
        }

        assertThat(team.defaultDutyName).isEqualTo("Before")
        assertThat(team.defaultDutyColor).isEqualTo("#abcdef")
        verify(publicContentService).validateContent("blocked")
    }

    @Test
    fun `loadShift should return correct shifts when members have duties`() {

        val team = Team("Test Team")
        val teamId = 1L
        ReflectionTestUtils.setField(team, "id", teamId)

        val member1 = Member(name = "Alice")
        member1.team = team
        val member2 = Member(name = "Bob")
        member2.team = team
        ReflectionTestUtils.setField(member1, "id", 1L)
        ReflectionTestUtils.setField(member2, "id", 2L)
        val loginMember = LoginMember(id = 1L, name = "test")

        val dutyType1 = DutyType("Type1", 0, team, "#ffb3ba")
        val dutyType2 = DutyType("Type2", 1, team, "#f0f8ff")
        ReflectionTestUtils.setField(dutyType1, "id", 1L)
        ReflectionTestUtils.setField(dutyType2, "id", 2L)
        val dutyTypes = listOf(
            dutyType1,
            dutyType2
        )

        val dutyDate = LocalDate.of(2025, 3, 12)
        `when`(memberRepository.findMembersByTeam(team)).thenReturn(listOf(member1, member2))
        `when`(dutyResolver.resolve(listOf(member1, member2), dutyDate)).thenReturn(
            mapOf(
                1L to ResolvedDuty(dutyDate, dutyType1, DutySource.OVERRIDE),
                2L to ResolvedDuty(dutyDate, dutyType2, DutySource.OVERRIDE),
            )
        )
        `when`(dutyTypeRepository.findAllByTeam(team)).thenReturn(dutyTypes)
        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(member1))

        val shifts = service.loadShift(loginMember, dutyDate)

        assertThat(shifts.size).isEqualTo(3)
        assertThat(shifts[0].members.size).isEqualTo(0)

        assertThat(shifts[1].members.size).isEqualTo(1)
        assertThat(shifts[1].members.first().id).isEqualTo(1L)

        assertThat(shifts[2].members.size).isEqualTo(1)
        assertThat(shifts[2].members.first().id).isEqualTo(2L)
    }

    @Test
    fun `loadShift keeps a hidden type visible when a resolved historical duty uses it`() {
        val team = Team("Test Team")
        ReflectionTestUtils.setField(team, "id", 1L)
        val member = Member(name = "Alice").also {
            it.team = team
            ReflectionTestUtils.setField(it, "id", 1L)
        }
        val hiddenType = DutyType("Legacy", 0, team, "#ffb3ba", hidden = true).also {
            ReflectionTestUtils.setField(it, "id", 10L)
        }
        val dutyDate = LocalDate.of(2025, 3, 12)
        val loginMember = LoginMember(id = 1L, name = "Alice")

        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(member))
        `when`(memberRepository.findMembersByTeam(team)).thenReturn(listOf(member))
        `when`(dutyResolver.resolve(listOf(member), dutyDate)).thenReturn(
            mapOf(1L to ResolvedDuty(dutyDate, hiddenType, DutySource.OVERRIDE))
        )
        `when`(dutyTypeRepository.findAllByTeam(team)).thenReturn(listOf(hiddenType))

        val shifts = service.loadShift(loginMember, dutyDate)

        val hiddenShift = shifts.single { it.dutyType.id == hiddenType.id }
        assertThat(hiddenShift.dutyType.hidden).isTrue()
        assertThat(hiddenShift.members.map { it.name }).containsExactly("Alice")
    }

    @Test
    fun `loadShift should include members without duty record in OFF group`() {
        val team = Team("Test Team")
        val teamId = 1L
        ReflectionTestUtils.setField(team, "id", teamId)

        val member1 = Member(name = "Alice")
        member1.team = team
        val member2 = Member(name = "Bob")
        member2.team = team
        ReflectionTestUtils.setField(member1, "id", 1L)
        ReflectionTestUtils.setField(member2, "id", 2L)
        val loginMember = LoginMember(id = 1L, name = "Alice")

        val dutyType1 = DutyType("Work", 0, team, "#ffb3ba")
        ReflectionTestUtils.setField(dutyType1, "id", 1L)
        val dutyTypes = listOf(dutyType1)

        val dutyDate = LocalDate.of(2025, 3, 12)
        `when`(memberRepository.findMembersByTeam(team)).thenReturn(listOf(member1, member2))
        `when`(dutyResolver.resolve(listOf(member1, member2), dutyDate)).thenReturn(
            mapOf(
                1L to ResolvedDuty(dutyDate, dutyType1, DutySource.OVERRIDE),
                2L to ResolvedDuty(dutyDate, null, DutySource.DEFAULT_OFF),
            )
        )
        `when`(dutyTypeRepository.findAllByTeam(team)).thenReturn(dutyTypes)
        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(member1))

        val shifts = service.loadShift(loginMember, dutyDate)

        assertThat(shifts.size).isEqualTo(2)

        val offGroup = shifts.find { it.dutyType.id == null }
        assertThat(offGroup).isNotNull
        assertThat(offGroup!!.members.size).isEqualTo(1)
        assertThat(offGroup.members.first().name).isEqualTo("Bob")

        val workGroup = shifts.find { it.dutyType.id == 1L }
        assertThat(workGroup).isNotNull
        assertThat(workGroup!!.members.size).isEqualTo(1)
        assertThat(workGroup.members.first().name).isEqualTo("Alice")
    }

    @Test
    fun `loadShift should include members with null dutyType in OFF group`() {
        val team = Team("Test Team")
        val teamId = 1L
        ReflectionTestUtils.setField(team, "id", teamId)

        val member1 = Member(name = "Alice")
        member1.team = team
        val member2 = Member(name = "Bob")
        member2.team = team
        ReflectionTestUtils.setField(member1, "id", 1L)
        ReflectionTestUtils.setField(member2, "id", 2L)
        val loginMember = LoginMember(id = 1L, name = "Alice")

        val dutyType1 = DutyType("Work", 0, team, "#ffb3ba")
        ReflectionTestUtils.setField(dutyType1, "id", 1L)
        val dutyTypes = listOf(dutyType1)

        val dutyDate = LocalDate.of(2025, 3, 12)
        `when`(memberRepository.findMembersByTeam(team)).thenReturn(listOf(member1, member2))
        `when`(dutyResolver.resolve(listOf(member1, member2), dutyDate)).thenReturn(
            mapOf(
                1L to ResolvedDuty(dutyDate, dutyType1, DutySource.OVERRIDE),
                2L to ResolvedDuty(dutyDate, null, DutySource.OVERRIDE),
            )
        )
        `when`(dutyTypeRepository.findAllByTeam(team)).thenReturn(dutyTypes)
        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(member1))

        val shifts = service.loadShift(loginMember, dutyDate)

        assertThat(shifts.size).isEqualTo(2)

        val offGroup = shifts.find { it.dutyType.id == null }
        assertThat(offGroup).isNotNull
        assertThat(offGroup!!.members.size).isEqualTo(1)
        assertThat(offGroup.members.first().name).isEqualTo("Bob")

        val workGroup = shifts.find { it.dutyType.id == 1L }
        assertThat(workGroup).isNotNull
        assertThat(workGroup!!.members.size).isEqualTo(1)
        assertThat(workGroup.members.first().name).isEqualTo("Alice")
    }

    @Test
    fun `loadShift should handle mixed scenario with work, null dutyType, and no duty record`() {
        val team = Team("Test Team")
        val teamId = 1L
        ReflectionTestUtils.setField(team, "id", teamId)

        val member1 = Member(name = "Alice")
        val member2 = Member(name = "Bob")
        val member3 = Member(name = "Charlie")
        member1.team = team
        member2.team = team
        member3.team = team
        ReflectionTestUtils.setField(member1, "id", 1L)
        ReflectionTestUtils.setField(member2, "id", 2L)
        ReflectionTestUtils.setField(member3, "id", 3L)
        val loginMember = LoginMember(id = 1L, name = "Alice")

        val dutyType1 = DutyType("Work", 0, team, "#ffb3ba")
        ReflectionTestUtils.setField(dutyType1, "id", 1L)
        val dutyTypes = listOf(dutyType1)

        val dutyDate = LocalDate.of(2025, 3, 12)
        `when`(memberRepository.findMembersByTeam(team)).thenReturn(listOf(member1, member2, member3))
        `when`(dutyResolver.resolve(listOf(member1, member2, member3), dutyDate)).thenReturn(
            mapOf(
                1L to ResolvedDuty(dutyDate, dutyType1, DutySource.OVERRIDE),
                2L to ResolvedDuty(dutyDate, null, DutySource.OVERRIDE),
                3L to ResolvedDuty(dutyDate, null, DutySource.DEFAULT_OFF),
            )
        )
        `when`(dutyTypeRepository.findAllByTeam(team)).thenReturn(dutyTypes)
        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(member1))

        val shifts = service.loadShift(loginMember, dutyDate)

        assertThat(shifts.size).isEqualTo(2)

        val offGroup = shifts.find { it.dutyType.id == null }
        assertThat(offGroup).isNotNull
        assertThat(offGroup!!.members.size).isEqualTo(2)
        assertThat(offGroup.members.map { it.name }).containsExactlyInAnyOrder("Bob", "Charlie")

        val workGroup = shifts.find { it.dutyType.id == 1L }
        assertThat(workGroup).isNotNull
        assertThat(workGroup!!.members.size).isEqualTo(1)
        assertThat(workGroup.members.first().name).isEqualTo("Alice")
    }

    @Test
    fun `loadShift should put all members in OFF group when no one has duty`() {
        val team = Team("Test Team")
        val teamId = 1L
        ReflectionTestUtils.setField(team, "id", teamId)

        val member1 = Member(name = "Alice")
        val member2 = Member(name = "Bob")
        member1.team = team
        member2.team = team
        ReflectionTestUtils.setField(member1, "id", 1L)
        ReflectionTestUtils.setField(member2, "id", 2L)
        val loginMember = LoginMember(id = 1L, name = "Alice")

        val dutyType1 = DutyType("Work", 0, team, "#ffb3ba")
        ReflectionTestUtils.setField(dutyType1, "id", 1L)
        val dutyTypes = listOf(dutyType1)

        val dutyDate = LocalDate.of(2025, 3, 12)
        `when`(memberRepository.findMembersByTeam(team)).thenReturn(listOf(member1, member2))
        `when`(dutyResolver.resolve(listOf(member1, member2), dutyDate)).thenReturn(
            mapOf(
                1L to ResolvedDuty(dutyDate, null, DutySource.DEFAULT_OFF),
                2L to ResolvedDuty(dutyDate, null, DutySource.DEFAULT_OFF),
            )
        )
        `when`(dutyTypeRepository.findAllByTeam(team)).thenReturn(dutyTypes)
        `when`(memberRepository.findById(1L)).thenReturn(Optional.of(member1))

        val shifts = service.loadShift(loginMember, dutyDate)

        assertThat(shifts.size).isEqualTo(2)

        val offGroup = shifts.find { it.dutyType.id == null }
        assertThat(offGroup).isNotNull
        assertThat(offGroup!!.members.size).isEqualTo(2)
        assertThat(offGroup.members.map { it.name }).containsExactlyInAnyOrder("Alice", "Bob")

        val workGroup = shifts.find { it.dutyType.id == 1L }
        assertThat(workGroup).isNotNull
        assertThat(workGroup!!.members).isEmpty()
    }

}
