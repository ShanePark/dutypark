import { AppWindow, Globe, Monitor, MonitorSmartphone, Smartphone, Tablet } from '@lucide/vue'
import type { RefreshTokenDto } from '@/types'

/**
 * Sessions may arrive from a backend that does not send `clientType` yet, so the
 * client type is read loosely and anything other than a known app value renders
 * as a browser session.
 */
type SessionClientSource = Pick<RefreshTokenDto, 'userAgent'> & { clientType?: string }

export function isAppSession(token: SessionClientSource): boolean {
  return token.clientType === 'IOS_APP'
}

export function sessionClientIcon(token: SessionClientSource) {
  return isAppSession(token) ? AppWindow : Globe
}

export function sessionClientLabelKey(token: SessionClientSource): string {
  return isAppSession(token) ? 'member.sessions.appLabel' : 'member.sessions.browserLabel'
}

export function sessionClientName(token: SessionClientSource, t: (key: string) => string): string {
  if (isAppSession(token)) return t('member.sessions.iosApp')
  return token.userAgent?.browser || '-'
}

const DESKTOP_OS = /^(mac ?os|windows|linux|ubuntu|fedora|debian|chrome ?os)/i
const DESKTOP_DEVICE = /^(apple macintosh|desktop|linux desktop|chromebook)$/i

/**
 * The backend's parser (YAUAA) names Macs "Apple Macintosh" and Windows PCs "Desktop", so the device field
 * alone cannot tell a desktop from a phone; the OS decides, and the device name only separates tablets.
 */
export function sessionDeviceIcon(token: Pick<RefreshTokenDto, 'userAgent'>) {
  const os = token.userAgent?.os ?? ''
  const device = token.userAgent?.device ?? ''
  if (/ipad|tablet/i.test(device) || /^ipados/i.test(os)) return Tablet
  if (/^(ios|android)/i.test(os)) return Smartphone
  if (DESKTOP_OS.test(os) || DESKTOP_DEVICE.test(device)) return Monitor
  return MonitorSmartphone
}

function expandIpv6(address: string): string[] | null {
  const halves = address.split('::')
  if (halves.length > 2) return null
  const parse = (part: string) => (part ? part.split(':') : [])
  const head = parse(halves[0] ?? '')
  const tail = parse(halves[1] ?? '')
  // An embedded IPv4 tail (::ffff:127.0.0.1) occupies the last two groups.
  const last = tail.length ? tail[tail.length - 1] : head[head.length - 1]
  const ipv4Groups = last?.includes('.') ? 2 : 0
  const groupCount = head.length + tail.length + ipv4Groups - (ipv4Groups ? 1 : 0)
  if (halves.length === 1) return groupCount === 8 ? [...head] : null
  if (groupCount > 7) return null
  return [...head, ...Array(8 - groupCount).fill('0'), ...tail]
}

function isLoopback(address: string, groups: string[] | null): boolean {
  if (/^127\./.test(address)) return true
  if (!groups) return false
  const last = groups[groups.length - 1] ?? ''
  if (last.includes('.')) {
    const prefix = groups.slice(0, -1).map(group => parseInt(group, 16))
    return prefix.slice(0, 5).every(value => value === 0) && prefix[5] === 0xffff && /^127\./.test(last)
  }
  return groups.slice(0, 7).every(group => parseInt(group, 16) === 0) && parseInt(last, 16) === 1
}

function compressIpv6(groups: string[]): string {
  const hextets = groups.map(group => (group.includes('.') ? group : parseInt(group, 16).toString(16)))
  // RFC 5952: collapse the first longest run of two or more zero groups.
  let bestStart = -1
  let bestLength = 1
  for (let start = 0; start < hextets.length; start++) {
    let length = 0
    while (hextets[start + length] === '0') length++
    if (length > bestLength) {
      bestStart = start
      bestLength = length
    }
  }
  if (bestStart < 0) return hextets.join(':')
  const head = hextets.slice(0, bestStart).join(':')
  const tail = hextets.slice(bestStart + bestLength).join(':')
  return `${head}::${tail}`
}

/** Session IPs read like iOS: loopback becomes "local" and IPv6 is shown compressed. */
export function formatSessionIp(address: string | null | undefined, t: (key: string) => string): string {
  const value = address?.trim()
  if (!value) return '-'
  const groups = value.includes(':') ? expandIpv6(value.toLowerCase()) : null
  if (isLoopback(value, groups)) return t('common.network.local')
  return groups ? compressIpv6(groups) : value
}
