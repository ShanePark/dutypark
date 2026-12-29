/// <reference types="node" />

import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

describe('SPA document policy', () => {
  // Meta policies only cover resources that follow them.
  const html = readFileSync('index.html', 'utf8')
  const beforeResources = html.split(/<(?:link|script)\b/i)[0] ?? ''

  it('limits scripts to the app and the Apple sign-in SDK and disables base URLs and plugins', () => {
    const policy = beforeResources.match(/<meta\s+http-equiv="Content-Security-Policy"\s+content="([^"]+)"/i)?.[1]
    expect(policy?.split(';').map(rule => rule.trim())).toEqual(expect.arrayContaining([
      "script-src 'self' https://appleid.cdn-apple.com",
      "base-uri 'none'",
      "object-src 'none'",
    ]))
  })

  it('keeps paths and query parameters out of the referrer', () => {
    expect(beforeResources).toMatch(/<meta\s+name="referrer"\s+content="strict-origin"/i)
  })
})
