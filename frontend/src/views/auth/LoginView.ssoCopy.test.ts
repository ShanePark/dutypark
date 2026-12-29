import { describe, expect, it } from 'vitest'
import en from '@/i18n/messages/en'
import ko from '@/i18n/messages/ko'
import introCta from '@/components/intro/IntroCTA.vue?raw'
import loginView from './LoginView.vue?raw'

// Kakao, Naver and Apple both sign members in and start signup for new users,
// so the copy must not read as "existing members only".
describe('SSO sign-in and sign-up copy', () => {
  it('labels the social buttons as start/continue actions', () => {
    expect(ko.auth.login.social).toMatchObject({
      kakao: '카카오로 시작하기',
      naver: '네이버로 시작하기',
      apple: 'Apple로 계속하기',
    })
    expect(en.auth.login.social).toMatchObject({
      kakao: 'Continue with Kakao',
      naver: 'Continue with Naver',
      apple: 'Continue with Apple',
    })
  })

  it('tells new users the social buttons also sign them up', () => {
    expect(ko.auth.login.social.signupHint).toBe('처음이라면 바로 가입할 수 있어요')
    expect(en.auth.login.social.signupHint).toBe('New here? You can sign up with these too.')
  })

  it('names every SSO provider and both signup and sign-in in the landing CTA', () => {
    expect(ko.intro.cta.description).toBe('카카오·네이버·Apple 계정으로 가입하거나 로그인할 수 있어요.')
    expect(en.intro.cta.description).toBe('Sign up or sign in with Kakao, Naver, or Apple.')
    expect(introCta).toContain("t('intro.cta.description')")
  })

  it('wraps the longer Korean CTA between words, not inside them', () => {
    const description = introCta.match(/<p[^>]*>\s*\{\{ t\('intro\.cta\.description'\) \}\}/)?.[0] ?? ''
    expect(description).toContain('break-keep')
    expect(description).toContain('text-balance')
  })

  it('shows the signup hint instead of the plain "or" divider above the social buttons', () => {
    expect(loginView).toContain("t('auth.login.social.signupHint')")
    expect(loginView).not.toContain("t('common.labels.or')")
  })

  it('asks the Apple JS button for the "Continue with Apple" variant', () => {
    expect(loginView).toContain('data-type="continue"')
    expect(loginView).not.toContain('data-type="sign-in"')
  })
})
