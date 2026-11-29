import { describe, expect, it } from 'vitest'
import friendsView from './FriendsView.vue?raw'
import memberView from './MemberView.vue?raw'
import friendRequestList from '@/components/member/FriendRequestList.vue?raw'
import friendSearchModal from '@/components/common/FriendSearchModal.vue?raw'
import notificationListView from '@/views/notification/NotificationListView.vue?raw'
import useLogoutSource from '@/composables/useLogout.ts?raw'
import dashboardView from '@/views/dashboard/DashboardView.vue?raw'
import myReportList from '@/views/support/MyReportList.vue?raw'
import dutyPatternCard from '@/components/member/DutyPatternCard.vue?raw'
import profilePhotoUploader from '@/components/common/ProfilePhotoUploader.vue?raw'
import impersonationBanner from '@/components/common/ImpersonationBanner.vue?raw'
import settingsView from '@/views/settings/SettingsView.vue?raw'
import aiScheduleConsentCard from '@/components/member/AiScheduleConsentCard.vue?raw'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'

/**
 * A3: every confirmation in Stream C asks a question in its title, keeps the
 * body for what the title does not say, and names its action with a short verb.
 */

function functionBody(source: string, name: string): string {
  const start = source.indexOf(`function ${name}(`)
  expect(start, `missing function ${name}`).toBeGreaterThan(-1)
  const ends = ['\nasync function ', '\nfunction ', '\nconst ', '\n</script>']
    .map(marker => source.indexOf(marker, start + 1))
    .filter(index => index > -1)
  return source.slice(start, Math.min(...ends))
}

function confirmCall(body: string): string {
  const start = body.indexOf('confirmAction({')
  expect(start, 'missing confirmAction').toBeGreaterThan(-1)
  return body.slice(start, body.indexOf('})', start) + 2)
}

describe('friends confirmations', () => {
  it.each([
    ['rejectFriendRequest', 'friends.messages.rejectTitle', 'friends.messages.rejectConfirm', 'friends.messages.rejectAction', false],
    ['cancelRequest', 'friends.messages.cancelTitle', 'friends.messages.cancelConfirm', 'friends.actions.cancelRequest', false],
    ['addFamily', 'friends.messages.familyRequestTitle', 'friends.messages.familyRequestConfirm', 'friends.messages.sendAction', false],
    ['demoteFromFamily', 'friends.messages.removeFamilyTitle', 'friends.messages.removeFamilyConfirm', 'friends.actions.removeFamily', false],
    ['unfriend', 'friends.messages.unfriendTitle', 'friends.messages.unfriendConfirm', 'friends.messages.unfriendAction', true],
    ['blockFriend', 'friends.block.confirmTitle', 'friends.block.confirmMessage', 'friends.block.confirmAction', true],
    ['unblockMember', 'friends.block.unblockConfirmTitle', 'friends.block.unblockConfirmMessage', 'friends.block.unblockAction', false],
    ['requestFriend', 'friends.messages.friendRequestTitle', 'friends.messages.friendRequestConfirm', 'friends.messages.sendAction', false],
  ])('%s uses confirmAction with its own title, body and verb', (handler, title, message, action, destructive) => {
    const call = confirmCall(functionBody(friendsView, handler))
    expect(call).toContain(`title: '${title}'`)
    expect(call).toContain(`message: '${message}'`)
    expect(call).toContain(`confirmLabel: '${action}'`)
    expect(call).toContain('params: { name: ')
    expect(call.includes('destructive: true')).toBe(destructive)
  })

  it('no longer uses the legacy confirm helpers', () => {
    expect(friendsView).not.toMatch(/\bconfirm\(|confirmDelete\(/)
  })

  it('labels the sent-request action as withdraw', () => {
    expect(friendRequestList).toContain("t('friends.actions.cancelRequest')")
    expect(ko.friends.actions.cancelRequest).toBe('요청 철회')
    expect(en.friends.actions.cancelRequest).toBe('Withdraw request')
  })

  it.each([
    ['ko', ko, {
      rejectTitle: '요청을 거절할까요?',
      rejectConfirm: '{name}님의 요청을 거절할까요?',
      rejectAction: '거절',
      cancelTitle: '요청을 철회할까요?',
      cancelConfirm: '{name}님에게 보낸 요청이 사라집니다. 나중에 다시 보낼 수 있습니다.',
      cancelFailed: '요청을 철회하지 못했습니다.',
      familyRequestTitle: '가족 요청을 보낼까요?',
      removeFamilyTitle: '가족에서 제외할까요?',
      removeFamilyConfirm: '{name}님과의 친구 관계는 유지됩니다.',
      unfriendTitle: '친구를 삭제할까요?',
      unfriendConfirm: '{name}님을 친구 목록에서 삭제할까요?',
      unfriendAction: '삭제',
      friendRequestTitle: '친구 요청을 보낼까요?',
      sendAction: '보내기',
    }],
    ['en', en, {
      rejectTitle: 'Reject this request?',
      rejectAction: 'Reject',
      cancelTitle: 'Withdraw this request?',
      cancelConfirm: 'Your request to {name} will be removed. You can send it again later.',
      cancelFailed: "Couldn't withdraw the request.",
      familyRequestTitle: 'Send a family request?',
      removeFamilyTitle: 'Remove from family?',
      removeFamilyConfirm: '{name} stays on your friends list.',
      unfriendTitle: 'Remove this friend?',
      unfriendAction: 'Remove',
      friendRequestTitle: 'Send a friend request?',
      sendAction: 'Send',
    }],
  ])('matches the iOS friend copy in %s', (_locale, messages, expected) => {
    expect(messages.friends.messages).toMatchObject(expected)
  })

  it.each([
    ['ko', ko, '이 사용자를 차단할까요?', '차단을 해제할까요?'],
    ['en', en, 'Block this user?', 'Unblock this user?'],
  ])('asks the block questions in %s without repeating them in the body', (_locale, messages, title, unblockTitle) => {
    expect(messages.friends.block.confirmTitle).toBe(title)
    expect(messages.friends.block.unblockConfirmTitle).toBe(unblockTitle)
    expect(messages.friends.block.confirmMessage).not.toMatch(/\?/)
    expect(messages.friends.block.unblockConfirmMessage).not.toMatch(/\?/)
  })

  it('makes the friend search submit the primary accent button', () => {
    const submit = friendSearchModal.slice(friendSearchModal.lastIndexOf('<button', friendSearchModal.indexOf("@click=\"emit('search')\"")))
    const classes = submit.slice(0, submit.indexOf('>'))
    // Phone only (D1): desktop keeps its dark gradient button.
    expect(classes).toContain('m-btn m-btn-primary')
    expect(classes).toContain('max-sm:bg-none')
  })
})

describe('my info confirmations', () => {
  it('ends a session with the iOS question and a formatted address', () => {
    const call = confirmCall(functionBody(memberView, 'deleteToken'))
    expect(call).toContain("title: 'member.sessions.signOutCurrentTitle'")
    expect(call).toContain("message: 'member.sessions.signOutCurrentConfirm'")
    expect(call).toContain("confirmLabel: 'member.sessions.signOutCurrentAction'")
    expect(call).toContain('formatSessionIp(token.remoteAddr, t)')
    expect(call).toContain('destructive: true')
  })

  it('signs out other devices with a destructive confirmAction', () => {
    const call = confirmCall(functionBody(memberView, 'deleteOtherTokens'))
    expect(call).toContain("title: 'member.sessions.signOutOthersTitle'")
    expect(call).toContain("confirmLabel: 'member.sessions.signOutOthersAction'")
    expect(call).toContain('destructive: true')
  })

  it.each([
    ['unAssignManager', 'member.manager.unassignTitle', 'member.manager.unassignConfirm'],
    ['handleImpersonate', 'member.manager.impersonateTitle', 'member.manager.impersonateMessage'],
  ])('%s asks with confirmAction', (handler, title, message) => {
    const call = confirmCall(functionBody(memberView, handler))
    expect(call).toContain(`title: '${title}'`)
    expect(call).toContain(`message: '${message}'`)
  })

  it('lists the current session plus five recent ones', () => {
    expect(memberView).toMatch(/<SessionTokenList[\s\S]*?:recent-limit="5"/)
  })

  it('keeps short emails whole with MiddleEllipsis', () => {
    expect(memberView).toMatch(/<MiddleEllipsis[^>]*:text="memberInfo\.email"/)
  })

  it.each([
    ['ko', ko, {
      signOutCurrentTitle: '이 세션을 종료할까요?',
      signOutCurrentConfirm: '{device} · {browser} ({ip})에서 로그아웃되며, 다시 사용하려면 로그인해야 합니다.',
      signOutCurrentAction: '종료',
      signOutOthersTitle: '다른 기기에서 모두 로그아웃할까요?',
      signOutOthersAction: '로그아웃',
      viewAll: '모두 보기 ({count})',
    }],
    ['en', en, {
      signOutCurrentTitle: 'End this session?',
      signOutCurrentConfirm: '{device} · {browser} ({ip}) will be signed out and must sign in again.',
      signOutCurrentAction: 'End',
      signOutOthersTitle: 'Sign out of all other devices?',
      signOutOthersAction: 'Sign out',
      viewAll: 'View all ({count})',
    }],
  ])('matches the iOS session copy in %s', (_locale, messages, expected) => {
    expect(messages.member.sessions).toMatchObject(expected)
  })
})

describe('logout, notifications and other confirmations', () => {
  it('logs out with confirmAction and the iOS copy', () => {
    const call = confirmCall(useLogoutSource)
    expect(call).toContain("title: 'member.logoutDialog.title'")
    expect(call).toContain("message: 'member.logoutDialog.message'")
    expect(call).toContain("confirmLabel: 'member.logoutDialog.confirmAction'")
    expect(ko.member.logoutDialog).toMatchObject({
      title: '로그아웃할까요?',
      message: '이 기기에서 로그아웃되며, 다시 사용하려면 로그인해야 합니다.',
    })
    expect(en.member.logoutDialog).toMatchObject({
      title: 'Sign out?',
      message: "You'll be signed out on this device and need to sign in again.",
    })
  })

  it.each([
    ['handleDeleteNotification', 'notifications.list.deleteConfirmTitle', 'notifications.list.deleteConfirmMessage'],
    ['handleDeleteAllRead', 'notifications.list.deleteAllReadTitle', 'notifications.list.deleteAllReadConfirm'],
  ])('%s deletes with a destructive confirmAction', (handler, title, message) => {
    const call = confirmCall(functionBody(notificationListView, handler))
    expect(call).toContain(`title: '${title}'`)
    expect(call).toContain(`message: '${message}'`)
    expect(call).toContain('destructive: true')
  })

  it('keeps the read-notification body free of the title question', () => {
    expect(ko.notifications.list.deleteAllReadTitle).toBe('읽은 알림을 삭제할까요?')
    expect(ko.notifications.list.deleteAllReadConfirm).toBe('읽지 않은 알림은 그대로 남습니다. 삭제한 알림은 되돌릴 수 없습니다.')
    expect(en.notifications.list.deleteAllReadConfirm).toBe("Unread notifications stay. Deleted notifications can't be restored.")
  })

  it.each([
    ['dashboard friend request', functionBody(dashboardView, 'requestFriend'), 'dashboard.friendRequest.title'],
    ['report withdrawal', myReportList, 'support.reports.cancel.confirmTitle'],
    ['pattern save', functionBody(dutyPatternCard, 'savePattern'), 'member.dutyPattern.messages.saveTitle'],
    ['pattern delete', functionBody(dutyPatternCard, 'removePattern'), 'member.dutyPattern.messages.deleteTitle'],
    ['photo reset', profilePhotoUploader, 'profilePhoto.deleteTitle'],
    ['impersonation restore', impersonationBanner, 'impersonation.messages.restoreConfirmTitle'],
  ])('%s uses confirmAction', (_name, source, title) => {
    expect(confirmCall(source)).toContain(`title: '${title}'`)
  })

  it('marks the photo reset as destructive (B6)', () => {
    expect(confirmCall(profilePhotoUploader)).toContain('destructive: true')
  })
})

describe('settings and my info cards (W7)', () => {
  it.each([
    ['MemberView', memberView],
    ['DutyPatternCard', dutyPatternCard],
  ])('%s cards use the 8px iOS card radius on phones only', (_name, source) => {
    const sections = source.match(/<section[^>]*rounded-xl shadow-sm[^>]*>/g) ?? []
    expect(sections.length).toBeGreaterThan(0)
    for (const section of sections) {
      expect(section).toContain('max-sm:rounded-lg')
      expect(section).toContain('max-sm:p-4')
    }
  })
})

describe('settings switches (B7)', () => {
  it.each([
    ['SettingsView', settingsView, 'isPushOn'],
    ['AiScheduleConsentCard', aiScheduleConsentCard, 'aiConsentOn'],
  ])('%s uses the shared ToggleSwitch', (_name, source, state) => {
    expect(source).toMatch(new RegExp(`<ToggleSwitch[^>]*:model-value="${state}"`))
    expect(source).not.toContain('push-switch')
    expect(source).not.toContain('role="switch"')
  })
})
