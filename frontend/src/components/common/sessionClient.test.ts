import { describe, expect, it } from 'vitest'
import { AppWindow, Globe, Monitor, MonitorSmartphone, Smartphone, Tablet } from '@lucide/vue'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'
import {
  formatSessionIp,
  isAppSession,
  sessionClientIcon,
  sessionClientLabelKey,
  sessionClientName,
  sessionDeviceIcon,
} from './sessionClient'

const t = (key: string) => key

const browserSession = {
  userAgent: { os: 'Mac OS X', browser: 'Chrome', device: 'Other' },
  clientType: 'BROWSER',
}

const appSession = {
  userAgent: { os: 'iOS', browser: 'Dutypark', device: 'iPhone' },
  clientType: 'IOS_APP',
}

describe('session client presentation', () => {
  it('renders browser sessions with the browser name, icon and label', () => {
    expect(isAppSession(browserSession)).toBe(false)
    expect(sessionClientIcon(browserSession)).toBe(Globe)
    expect(sessionClientLabelKey(browserSession)).toBe('member.sessions.browserLabel')
    expect(sessionClientName(browserSession, t)).toBe('Chrome')
  })

  it('renders iOS app sessions with the app label instead of a browser name', () => {
    expect(isAppSession(appSession)).toBe(true)
    expect(sessionClientIcon(appSession)).toBe(AppWindow)
    expect(sessionClientLabelKey(appSession)).toBe('member.sessions.appLabel')
    expect(sessionClientName(appSession, t)).toBe('member.sessions.iosApp')
  })

  it('falls back to browser rendering when the client type is missing or unknown', () => {
    const legacySession = { userAgent: browserSession.userAgent }
    const unknownSession = { userAgent: browserSession.userAgent, clientType: 'ANDROID_APP' }

    expect(isAppSession(legacySession)).toBe(false)
    expect(sessionClientIcon(legacySession)).toBe(Globe)
    expect(sessionClientName(legacySession, t)).toBe('Chrome')

    expect(isAppSession(unknownSession)).toBe(false)
    expect(sessionClientIcon(unknownSession)).toBe(Globe)
    expect(sessionClientName(unknownSession, t)).toBe('Chrome')
  })

  it('keeps the placeholder for browser sessions without user agent details', () => {
    expect(sessionClientName({ userAgent: null, clientType: 'BROWSER' }, t)).toBe('-')
  })

  it.each([ko, en])('translates the app client labels', (messages) => {
    expect(messages.member.sessions.appLabel).toBeTruthy()
    expect(messages.member.sessions.iosApp).toBeTruthy()
  })
})

describe('sessionDeviceIcon', () => {
  // The os/browser/device triples below are what the backend's YAUAA parser returns for real user agents,
  // except the legacy Mac, iPadOS, Android tablet and unknown rows.
  it.each([
    ['Mac Chrome', { os: 'Mac OS', browser: 'Chrome', device: 'Apple Macintosh' }],
    ['Mac Safari', { os: 'Mac OS', browser: 'Safari', device: 'Apple Macintosh' }],
    ['Windows Chrome', { os: 'Windows NT', browser: 'Chrome', device: 'Desktop' }],
    ['Windows Firefox', { os: 'Windows NT', browser: 'Firefox', device: 'Desktop' }],
    ['Linux Chrome', { os: 'Linux', browser: 'Chrome', device: 'Linux Desktop' }],
    ['ChromeOS Chrome', { os: 'Chrome OS', browser: 'Chrome', device: 'Chromebook' }],
    ['legacy Mac Chrome', { os: 'Mac OS X', browser: 'Chrome', device: 'Other' }],
  ])('shows a desktop icon for %s', (_, userAgent) => {
    expect(sessionDeviceIcon({ userAgent })).toBe(Monitor)
  })

  it.each([
    ['iPhone Safari', { os: 'iOS', browser: 'Safari', device: 'Apple iPhone' }],
    ['iOS app', { os: 'iOS', browser: 'Dutypark', device: 'Apple iOS Device' }],
    ['generic Android Chrome', { os: 'Android', browser: 'Chrome', device: 'Android Mobile' }],
    ['Galaxy S23 Chrome', { os: 'Android', browser: 'Chrome', device: 'Samsung SM-S918N' }],
  ])('shows a phone icon for %s', (_, userAgent) => {
    expect(sessionDeviceIcon({ userAgent })).toBe(Smartphone)
  })

  it.each([
    ['iPad Safari', { os: 'iOS', browser: 'Safari', device: 'Apple iPad' }],
    ['iPadOS', { os: 'iPadOS', browser: 'Safari', device: 'Apple iPad' }],
    ['Android tablet', { os: 'Android', browser: 'Chrome', device: 'Android Tablet' }],
  ])('shows a tablet icon for %s', (_, userAgent) => {
    expect(sessionDeviceIcon({ userAgent })).toBe(Tablet)
  })

  it.each([
    ['curl', { os: 'Cloud', browser: 'Curl', device: 'Curl' }],
    ['unknown', { os: 'Unknown', browser: 'Unknown', device: 'Unknown' }],
  ])('shows a generic device icon for %s', (_, userAgent) => {
    expect(sessionDeviceIcon({ userAgent })).toBe(MonitorSmartphone)
  })

  it('shows a generic device icon when the user agent is missing', () => {
    expect(sessionDeviceIcon({ userAgent: null })).toBe(MonitorSmartphone)
  })
})

describe('formatSessionIp (B6)', () => {
  it.each([
    ['127.0.0.1'],
    ['127.0.1.1'],
    ['::1'],
    ['0:0:0:0:0:0:0:1'],
    ['0000:0000:0000:0000:0000:0000:0000:0001'],
    ['::ffff:127.0.0.1'],
  ])('shows the loopback address %s as local', (ip) => {
    expect(formatSessionIp(ip, t)).toBe('common.network.local')
  })

  it.each([
    ['2001:0db8:0000:0000:0000:0000:0000:0001', '2001:db8::1'],
    ['2001:db8:0:0:1:0:0:1', '2001:db8::1:0:0:1'],
    ['fe80:0:0:0:1:2:3:4', 'fe80::1:2:3:4'],
    ['2001:db8:0:1:1:1:1:1', '2001:db8:0:1:1:1:1:1'],
    ['2001:DB8:0:0:0:0:0:0', '2001:db8::'],
    ['0:0:0:0:0:0:0:0', '::'],
  ])('compresses the IPv6 address %s', (ip, expected) => {
    expect(formatSessionIp(ip, t)).toBe(expected)
  })

  it('leaves IPv4 addresses as they are and keeps the placeholder for missing ones', () => {
    expect(formatSessionIp('192.168.0.10', t)).toBe('192.168.0.10')
    expect(formatSessionIp('', t)).toBe('-')
    expect(formatSessionIp(null, t)).toBe('-')
    expect(formatSessionIp(undefined, t)).toBe('-')
  })
})
