import type { Component } from 'vue'
import { MessageCircle, ShieldCheck, UserPen } from '@lucide/vue'
import type { NotificationType } from '@/types'

export interface NotificationSystemIcon {
  icon: Component
  tintClass: string
}

// Actorless notifications come from the service, not a member, so they show an
// icon instead of the default profile silhouette.
const systemIcons: Partial<Record<NotificationType, NotificationSystemIcon>> = {
  REPORT_REVIEWED: { icon: ShieldCheck, tintClass: 'bg-dp-success-soft text-dp-success' },
  PROFILE_NAME_RESET: { icon: UserPen, tintClass: 'bg-dp-warning-soft text-dp-warning' },
  INQUIRY_ANSWERED: { icon: MessageCircle, tintClass: 'bg-dp-accent-soft text-dp-accent' },
}

export function getNotificationSystemIcon(type: NotificationType): NotificationSystemIcon | null {
  return systemIcons[type] ?? null
}
