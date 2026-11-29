import { describe, expect, it } from 'vitest'
import en from './messages/en'
import ko from './messages/ko'

// Guards that keep UI copy in shared/i18n: every literal key the code looks up must exist
// in both generated bundles, and Korean text must not be hard-coded in the sources.

const sources = import.meta.glob(
  ['/src/**/*.{ts,vue}', '!/src/**/*.test.ts', '!/src/i18n/messages/**', '!/src/test/**'],
  { query: '?raw', import: 'default', eager: true },
) as Record<string, string>

// ---------------------------------------------------------------- comment stripping

const blank = (text: string) => text.replace(/[^\n]/g, ' ')

// Characters after which a `/` starts a regular expression rather than a division.
const REGEX_PRECEDERS = new Set('(,=:[!&|?{};+-*%<>~^'.split(''))
const REGEX_KEYWORDS = /(?:^|[^\w$])(?:return|typeof|case|in|of|void|delete|throw|new|yield|await)$/

/** Replaces JS/TS comments with spaces, keeping strings, template literals, regexes and line numbers. */
function stripScriptComments(source: string): string {
  let out = ''
  let i = 0
  // Brace depth of each `${` we are inside; a `}` at that depth resumes the template literal.
  const templateStack: number[] = []
  let braceDepth = 0
  let lastSignificant = ''

  const readTemplate = () => {
    // Called just after an opening backtick or after the `}` closing a substitution.
    while (i < source.length) {
      const char = source[i]!
      if (char === '\\') {
        out += source.slice(i, i + 2)
        i += 2
      } else if (char === '`') {
        out += char
        i++
        lastSignificant = '`'
        return
      } else if (char === '$' && source[i + 1] === '{') {
        out += '${'
        i += 2
        templateStack.push(braceDepth)
        braceDepth++
        lastSignificant = '{'
        return
      } else {
        out += char
        i++
      }
    }
  }

  while (i < source.length) {
    const char = source[i]!
    const next = source[i + 1]
    if (char === '/' && next === '/') {
      const end = source.indexOf('\n', i)
      const stop = end === -1 ? source.length : end
      out += blank(source.slice(i, stop))
      i = stop
    } else if (char === '/' && next === '*') {
      const end = source.indexOf('*/', i + 2)
      const stop = end === -1 ? source.length : end + 2
      out += blank(source.slice(i, stop))
      i = stop
    } else if (char === "'" || char === '"') {
      let j = i + 1
      while (j < source.length && source[j] !== char && source[j] !== '\n') j += source[j] === '\\' ? 2 : 1
      out += source.slice(i, j + 1)
      i = j + 1
      lastSignificant = char
    } else if (char === '`') {
      out += char
      i++
      readTemplate()
    } else if (char === '/' && (lastSignificant === '' || REGEX_PRECEDERS.has(lastSignificant) || REGEX_KEYWORDS.test(out.trimEnd()))) {
      let j = i + 1
      let inClass = false
      while (j < source.length && source[j] !== '\n') {
        if (source[j] === '\\') j++
        else if (source[j] === '[') inClass = true
        else if (source[j] === ']') inClass = false
        else if (source[j] === '/' && !inClass) break
        j++
      }
      out += source.slice(i, j + 1)
      i = j + 1
      lastSignificant = '/'
    } else {
      if (char === '{') braceDepth++
      if (char === '}') {
        braceDepth--
        if (templateStack.length && templateStack[templateStack.length - 1] === braceDepth) {
          templateStack.pop()
          out += char
          i++
          readTemplate()
          continue
        }
      }
      out += char
      i++
      if (!/\s/.test(char)) lastSignificant = char
    }
  }
  return out
}

/** Strips comments from a source file: script blocks as JS, style blocks as CSS, the rest as HTML. */
function stripComments(path: string, source: string): string {
  if (!path.endsWith('.vue')) return stripScriptComments(source)
  return source.replace(
    /(<script\b[^>]*>)([\s\S]*?)(<\/script>)|(<style\b[^>]*>)([\s\S]*?)(<\/style>)|<!--[\s\S]*?-->/g,
    (match, scriptOpen, script, scriptClose, styleOpen, style, styleClose) => {
      if (scriptOpen) return scriptOpen + stripScriptComments(script) + scriptClose
      if (styleOpen) return styleOpen + style.replace(/\/\*[\s\S]*?\*\//g, blank) + styleClose
      return blank(match)
    },
  )
}

const lineOf = (source: string, index: number) => source.slice(0, index).split('\n').length

// ---------------------------------------------------------------- message keys

const KEY_CALL = /(?<![\w$.])(\$t|t|te|translateGlobal|i18n\.global\.t|i18n\.global\.te)\(\s*/g
const QUOTED = `(?:'[^'\\\\\\n]*'|"[^"\\\\\\n]*"|\`[^\`\\\\$]*\`)`
// A whole first argument that is one literal, or a ternary between two literals.
const LITERAL_ARGUMENT = new RegExp(`^(${QUOTED})\\s*[,)]`)
const TERNARY_ARGUMENT = new RegExp(`^[^'"\`()?\\n]+\\?\\s*(${QUOTED})\\s*:\\s*(${QUOTED})\\s*[,)]`)
const KEYPATH = /<i18n-t\b[^>]*?\skeypath="([^"]+)"/g

interface KeyUse {
  key: string
  line: number
}

/** Literal message keys a source looks up; dynamic keys (template substitutions, concatenation, variables) are skipped. */
function extractKeys(path: string, source: string): KeyUse[] {
  const code = stripComments(path, source)
  const uses: KeyUse[] = []
  for (const match of code.matchAll(KEY_CALL)) {
    const start = match.index + match[0].length
    const rest = code.slice(start, start + 400)
    const literal = LITERAL_ARGUMENT.exec(rest) ?? TERNARY_ARGUMENT.exec(rest)
    if (!literal) continue
    for (const quoted of literal.slice(1)) {
      uses.push({ key: quoted.slice(1, -1), line: lineOf(code, start) })
    }
  }
  for (const match of code.matchAll(KEYPATH)) {
    uses.push({ key: match[1]!, line: lineOf(code, match.index) })
  }
  return uses
}

function isMessage(messages: unknown, key: string): boolean {
  let node: unknown = messages
  for (const part of key.split('.')) {
    if (typeof node !== 'object' || node === null || !Object.hasOwn(node, part)) return false
    node = (node as Record<string, unknown>)[part]
  }
  return typeof node === 'string'
}

/** Literal keys known to be missing, per source. Only for defects tracked elsewhere; fix rather than add. */
const KNOWN_MISSING_KEYS: Record<string, { reason: string; keys: string[] }> = {
  '/src/views/support/MyReportList.vue': {
    reason: 'TODO(i18n): no such message; the shared copy is apiErrors.report.scheduleVersionTarget',
    keys: ['report.scheduleVersionTarget'],
  },
}

// ---------------------------------------------------------------- Hangul

const HANGUL_RUN = /[\u1100-\u11FF\u3130-\u318F\uAC00-\uD7A3]+/g

/** Lines that still contain Hangul once comments are removed: string literals, regexes or template text. */
function hangulOutsideComments(path: string, source: string): Array<{ line: number; runs: string[] }> {
  return stripComments(path, source)
    .split('\n')
    .flatMap((text, index) => {
      const runs = text.match(HANGUL_RUN)
      return runs ? [{ line: index + 1, runs }] : []
    })
}

/**
 * Sources that may contain Hangul, and the exact Hangul runs each may contain. UI copy never
 * belongs here: add it to shared/i18n/messages/*.json instead (shared/i18n/README.md).
 */
const HANGUL_ALLOWLIST: Record<string, { reason: string; runs: string[] }> = {
  '/src/components/admin/reportModeration.ts': {
    reason: 'parses the fixed Korean snapshot format the backend stores (ReportService)',
    runs: ['이름', '프로필', '사진', '제목', '내용', '첨부', '있음', '없음'],
  },
  '/src/components/team/DutyTypeModal.vue': {
    reason: 'input pattern that accepts Hangul duty abbreviations ([A-Za-z가-힣])',
    runs: ['가', '힣'],
  },
  '/src/i18n/localeUtils.ts': {
    reason: 'endonym: the Korean language option reads 한국어 in every locale',
    runs: ['한국어'],
  },
  '/src/notifications/scheduleChangeMessage.ts': {
    reason: 'Korean grammar: picks the 으로/로 particle for a ko-only placeholder',
    runs: ['으로', '로'],
  },
}

// ---------------------------------------------------------------- tests

describe('source scanning', () => {
  it('finds literal keys in calls, ternaries and <i18n-t>', () => {
    const source = [
      "t('a.one')",
      '$t("a.two", { n: 1 })',
      'translateGlobal(`a.three`)',
      "i18n.global.t('a.four')",
      "t(isOn ? 'a.five' : 'a.six')",
      '<i18n-t keypath="a.seven" tag="span">',
    ].join('\n')
    expect(extractKeys('/src/x.vue', `<template>${source}</template>`).map(use => use.key)).toEqual([
      'a.one', 'a.two', 'a.three', 'a.four', 'a.five', 'a.six', 'a.seven',
    ])
  })

  it('skips dynamic keys, other functions and comments', () => {
    const source = [
      't(`a.${name}`)',
      "t('a.' + name)",
      't(labelKey)',
      "format('a.b')",
      "item.t('a.b')",
      "// t('a.commented')",
      "/* t('a.block') */",
    ].join('\n')
    expect(extractKeys('/src/x.ts', source)).toEqual([])
  })

  it('reports Hangul in strings, regexes and templates but not in comments', () => {
    const script = [
      "const a = '가' // 나",
      '/* 다 */ const b = /라/',
      'const c = `마${d ? `바` : "사"}` / 2 // 아',
    ].join('\n')
    expect(hangulOutsideComments('/src/x.ts', script)).toEqual([
      { line: 1, runs: ['가'] },
      { line: 2, runs: ['라'] },
      { line: 3, runs: ['마', '바', '사'] },
    ])
    const vue = '<template>\n<!-- 가 -->\n<p>나</p>\n</template>\n<script setup lang="ts">\n// 다\n</script>\n<style>\n/* 라 */\n</style>'
    expect(hangulOutsideComments('/src/x.vue', vue)).toEqual([{ line: 3, runs: ['나'] }])
  })
})

describe('message keys used in the sources', () => {
  it('exist in the ko and en bundles', () => {
    const missing: string[] = []
    const knownStillMissing = new Set<string>()
    let checked = 0
    for (const [path, source] of Object.entries(sources)) {
      const known = new Set(KNOWN_MISSING_KEYS[path]?.keys ?? [])
      for (const { key, line } of extractKeys(path, source)) {
        checked++
        const locales = Object.entries({ ko, en }).filter(([, messages]) => !isMessage(messages, key))
        if (!locales.length) continue
        if (known.has(key)) knownStillMissing.add(`${path}: ${key}`)
        else missing.push(`${path}:${line} "${key}" (missing in ${locales.map(([locale]) => locale).join(', ')})`)
      }
    }
    expect(checked, 'the scan found the literal keys').toBeGreaterThan(1000)
    expect(missing, 'add these keys to shared/i18n/messages/*.json and run `npm run i18n`').toEqual([])
    const listed = Object.entries(KNOWN_MISSING_KEYS).flatMap(([path, { keys }]) => keys.map(key => `${path}: ${key}`))
    expect(listed.filter(entry => !knownStillMissing.has(entry)), 'remove these from KNOWN_MISSING_KEYS').toEqual([])
  })
})

describe('hard-coded Korean', () => {
  it('appears only in allowlisted sources', () => {
    const failures: string[] = []
    for (const [path, source] of Object.entries(sources)) {
      const allowed = new Set(HANGUL_ALLOWLIST[path]?.runs ?? [])
      for (const { line, runs } of hangulOutsideComments(path, source)) {
        const unexpected = runs.filter(run => !allowed.has(run))
        if (unexpected.length) failures.push(`${path}:${line} ${unexpected.join(' ')}`)
      }
    }
    expect(failures, 'move UI copy to shared/i18n/messages/*.json (shared/i18n/README.md)').toEqual([])
  })

  it('keeps the allowlist current', () => {
    const stale: string[] = []
    for (const [path, { runs }] of Object.entries(HANGUL_ALLOWLIST)) {
      const source = sources[path]
      const found = new Set(source ? hangulOutsideComments(path, source).flatMap(line => line.runs) : [])
      for (const run of runs) if (!found.has(run)) stale.push(`${path}: ${run}`)
    }
    expect(stale, 'remove these from HANGUL_ALLOWLIST').toEqual([])
  })
})
