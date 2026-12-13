import type { NotificationDtoForTypeAndVersion } from '@/types'
import type { NotificationTranslate } from './types'
import { displayValue, koreanDirectionParticle, scheduleChangeMessage } from '../scheduleChangeMessage'

function messageKey(key: string): string {
  return `notifications.items.${key}.v1`
}

function resolveActorName<T extends { payload: { actor: { name: string | null } } }>(
  notification: T,
): string | null {
  const name = notification.payload.actor.name?.trim()
  return name ? name : null
}

export const notificationRenderersV1 = {
  FRIEND_REQUEST_RECEIVED: (
    notification: NotificationDtoForTypeAndVersion<'FRIEND_REQUEST_RECEIVED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('friendRequestReceived'), { actorName })
      : t(messageKey('friendRequestReceivedFallback'))
  },
  FRIEND_REQUEST_ACCEPTED: (
    notification: NotificationDtoForTypeAndVersion<'FRIEND_REQUEST_ACCEPTED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('friendRequestAccepted'), { actorName })
      : t(messageKey('friendRequestAcceptedFallback'))
  },
  FAMILY_REQUEST_RECEIVED: (
    notification: NotificationDtoForTypeAndVersion<'FAMILY_REQUEST_RECEIVED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('familyRequestReceived'), { actorName })
      : t(messageKey('familyRequestReceivedFallback'))
  },
  FAMILY_REQUEST_ACCEPTED: (
    notification: NotificationDtoForTypeAndVersion<'FAMILY_REQUEST_ACCEPTED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('familyRequestAccepted'), { actorName })
      : t(messageKey('familyRequestAcceptedFallback'))
  },
  SCHEDULE_UPDATED: (
    notification: NotificationDtoForTypeAndVersion<'SCHEDULE_UPDATED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification) ?? t('notifications.items.someone')
    if (notification.scheduleChanges) {
      const changes = scheduleChangeMessage(notification.scheduleChanges, t)
      const titleChange = notification.scheduleChanges.title
      if (titleChange || changes) {
        const scheduleTitle = notification.scheduleChanges.scheduleTitle?.replace(/\s+/gu, ' ').trim()
        const heading = titleChange
          ? t('notifications.changes.headingRenamed', {
            actorName,
            before: displayValue(titleChange.before, t),
            after: displayValue(titleChange.after, t),
            particle: koreanDirectionParticle(titleChange.after),
          })
          : scheduleTitle
            ? t('notifications.changes.headingWithTitle', { actorName, scheduleTitle: displayValue(scheduleTitle, t) })
            : t('notifications.changes.heading', { actorName })
        return changes ? `${heading}\n${changes}` : heading
      }
    }
    const fields = notification.payload.changedFields.map(field => t(`notifications.changes.fields.${field}`)).join(', ')
    return t(messageKey('scheduleUpdated'), { actorName, fields })
  },
  SCHEDULE_TAGGED: (
    notification: NotificationDtoForTypeAndVersion<'SCHEDULE_TAGGED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('scheduleTagged'), {
        actorName,
        scheduleTitle: notification.payload.scheduleTitle,
      })
      : t(messageKey('scheduleTaggedFallback'), {
        scheduleTitle: notification.payload.scheduleTitle,
      })
  },
  TODO_TAGGED: (
    notification: NotificationDtoForTypeAndVersion<'TODO_TAGGED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('todoTagged'), {
        actorName,
        todoTitle: notification.payload.todoTitle,
      })
      : t(messageKey('todoTaggedFallback'), {
        todoTitle: notification.payload.todoTitle,
      })
  },
  TODO_ASSIGNED: (
    notification: NotificationDtoForTypeAndVersion<'TODO_ASSIGNED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('todoAssigned'), {
        actorName,
        todoTitle: notification.payload.todoTitle,
      })
      : t(messageKey('todoAssignedFallback'), {
        todoTitle: notification.payload.todoTitle,
      })
  },
  TODO_STATUS_TODO: (
    notification: NotificationDtoForTypeAndVersion<'TODO_STATUS_TODO', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('todoStatusTodo'), {
        actorName,
        todoTitle: notification.payload.todoTitle,
      })
      : t(messageKey('todoStatusTodoFallback'), {
        todoTitle: notification.payload.todoTitle,
      })
  },
  TODO_STATUS_IN_PROGRESS: (
    notification: NotificationDtoForTypeAndVersion<'TODO_STATUS_IN_PROGRESS', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('todoStatusInProgress'), {
        actorName,
        todoTitle: notification.payload.todoTitle,
      })
      : t(messageKey('todoStatusInProgressFallback'), {
        todoTitle: notification.payload.todoTitle,
      })
  },
  TODO_STATUS_DONE: (
    notification: NotificationDtoForTypeAndVersion<'TODO_STATUS_DONE', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    return actorName
      ? t(messageKey('todoStatusDone'), {
        actorName,
        todoTitle: notification.payload.todoTitle,
      })
      : t(messageKey('todoStatusDoneFallback'), {
        todoTitle: notification.payload.todoTitle,
      })
  },
  INQUIRY_ANSWERED: (
    notification: NotificationDtoForTypeAndVersion<'INQUIRY_ANSWERED', 1>,
    t: NotificationTranslate,
  ) => {
    const subject = notification.payload.subject?.trim()
    return subject
      ? t(messageKey('inquiryAnswered'), { subject })
      : t(messageKey('inquiryAnsweredFallback'))
  },
  REPORT_REVIEWED: (
    notification: NotificationDtoForTypeAndVersion<'REPORT_REVIEWED', 1>,
    t: NotificationTranslate,
  ) => {
    const outcome = notification.payload.outcome
    if (outcome === 'RESOLVED') return t(messageKey('reportReviewedResolved'))
    if (outcome === 'DISMISSED') return t(messageKey('reportReviewedDismissed'))
    return t(messageKey('reportReviewedFallback'))
  },
  PROFILE_NAME_RESET: (
    _notification: NotificationDtoForTypeAndVersion<'PROFILE_NAME_RESET', 1>,
    t: NotificationTranslate,
  ) => t(messageKey('profileNameReset')),
  TEAM_INVITE_RECEIVED: (
    notification: NotificationDtoForTypeAndVersion<'TEAM_INVITE_RECEIVED', 1>,
    t: NotificationTranslate,
  ) => {
    const actorName = resolveActorName(notification)
    const teamName = notification.payload.teamName
    return actorName
      ? t(messageKey('teamInviteReceived'), { actorName, teamName })
      : t(messageKey('teamInviteReceivedFallback'), { teamName })
  },
} as const
