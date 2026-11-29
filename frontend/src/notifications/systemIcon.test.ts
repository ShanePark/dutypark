import { describe, expect, it } from 'vitest'
import { MessageCircle, ShieldCheck, UserPen } from '@lucide/vue'
import type { NotificationType } from '@/types'
import { getNotificationSystemIcon } from './systemIcon'

describe('getNotificationSystemIcon', () => {
  it('gives each actorless notification type its own tinted icon', () => {
    expect(getNotificationSystemIcon('REPORT_REVIEWED')).toEqual({
      icon: ShieldCheck,
      tintClass: 'bg-dp-success-soft text-dp-success',
    })
    expect(getNotificationSystemIcon('PROFILE_NAME_RESET')).toEqual({
      icon: UserPen,
      tintClass: 'bg-dp-warning-soft text-dp-warning',
    })
    expect(getNotificationSystemIcon('INQUIRY_ANSWERED')).toEqual({
      icon: MessageCircle,
      tintClass: 'bg-dp-accent-soft text-dp-accent',
    })
  })

  it('keeps the profile avatar for notifications sent by members', () => {
    const memberTypes: NotificationType[] = [
      'FRIEND_REQUEST_RECEIVED',
      'FRIEND_REQUEST_ACCEPTED',
      'FAMILY_REQUEST_RECEIVED',
      'FAMILY_REQUEST_ACCEPTED',
      'SCHEDULE_TAGGED',
      'SCHEDULE_UPDATED',
      'TODO_TAGGED',
      'TODO_ASSIGNED',
      'TODO_STATUS_TODO',
      'TODO_STATUS_IN_PROGRESS',
      'TODO_STATUS_DONE',
    ]
    for (const type of memberTypes) {
      expect(getNotificationSystemIcon(type)).toBeNull()
    }
  })
})
