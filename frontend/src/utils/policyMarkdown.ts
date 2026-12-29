import { marked, Renderer, type Token, type Tokens } from 'marked'
import type { PolicyDto } from '@/api/policy'

const LINK_SCHEMES = new Set(['http', 'https', 'mailto', 'tel'])

function hasAllowedUrl(href: string, schemes: ReadonlySet<string>): boolean {
  const normalized = href.trim().replace(/[\u0000-\u0020\u007f-\u009f]/g, '')

  if (!normalized || normalized.startsWith('//') || normalized.startsWith('\\')) {
    return false
  }

  const schemeBoundary = normalized.search(/[/?#]/)
  const schemeCandidate = normalized.slice(0, schemeBoundary === -1 ? undefined : schemeBoundary)

  // Character references are decoded by the browser after HTML rendering and can
  // otherwise hide a colon in the scheme candidate (for example, &colon;).
  if (/&(?:colon|#0*58|#x0*3a);?/i.test(schemeCandidate)) {
    return false
  }

  const scheme = /^([^/?#]*):/.exec(normalized)?.[1]
  return scheme === undefined || schemes.has(scheme.toLowerCase())
}

class PolicyMarkdownRenderer extends Renderer {
  override html(_token: Tokens.HTML | Tokens.Tag): string {
    return ''
  }

  override link(token: Tokens.Link): string {
    if (!hasAllowedUrl(token.href, LINK_SCHEMES)) {
      return this.parser.parseInline(token.tokens)
    }
    return super.link(token)
  }

  override image(_token: Tokens.Image): string {
    return ''
  }

  // Policy tables are wider than a phone; scroll them in their own box so the page does not.
  override table(token: Tokens.Table): string {
    return `<div class="policy-table-scroll">${super.table(token)}</div>\n`
  }
}

class PrivacyMarkdownRenderer extends PolicyMarkdownRenderer {
  override table(token: Tokens.Table): string {
    const table = super.table(token)
    const columns = token.header.length
    if ((columns !== 2 && columns !== 3) || !token.rows.length) return table

    // Use the same inline renderer for cards as for tables. Raw cell text is not safe HTML.
    const renderCell = (cell: Tokens.TableCell) => this.parser.parseInline(cell.tokens)
    const labels = token.header.map(renderCell)
    // The first label is visually hidden in each heading. Never hide a focusable link.
    if (labels.some(label => !label.trim()) || labels[0]?.includes('<a ')) return table

    const rows = token.rows.map(row => row.map(renderCell))
    if (rows.some(row => row.length !== columns || row.some(value => !value.trim()))) return table

    const cards = rows.map(([title, ...values]) => {
      const fields = values.map((value, i) => `<dt>${labels[i + 1]}</dt><dd>${value}</dd>`).join('')
      const heading = `<h3><span class="sr-only">${labels[0]} </span>${title}</h3>`
      return `<section>${heading}<dl>${fields}</dl></section>`
    }).join('')

    return `<div class="policy-table-cards sm:hidden">${cards}</div><div class="hidden sm:block">${table}</div>\n`
  }
}

const renderer = new PolicyMarkdownRenderer()
const privacyRenderer = new PrivacyMarkdownRenderer()

function policyOptions(type?: PolicyDto['policyType']) {
  return { ...marked.getDefaults(), breaks: true, renderer: type === 'PRIVACY' ? privacyRenderer : renderer }
}

export function renderPolicyMarkdown(markdown: string, type?: PolicyDto['policyType']): string {
  return String(marked(markdown, policyOptions(type)))
}

export function preparePolicyDocument(policy: PolicyDto, title: string) {
  const options = policyOptions(policy.policyType)
  // Lex the whole document once so references can resolve across article boundaries.
  const tokens = marked.lexer(policy.content, options)
  const render = (part: Token[]) => marked.parser(part, options)
  const first = tokens[0]
  if (first && (first.type === 'paragraph' || (first.type === 'heading' && first.depth === 1))
    && (first.text === title || first.text === `Dutypark ${title}`)) {
    tokens.shift()
  }

  // Leave rich headings in the original Markdown flow instead of flattening links or formatting.
  const headings = tokens.flatMap((token, index) => {
    if (token.type !== 'heading' || token.depth !== 2
      || token.tokens?.length !== 1 || token.tokens[0]?.type !== 'text') return []
    const match = /^([\p{L}]+\s?\d+\p{L}*)\s+(.+)$/u.exec(token.text)
    return match ? [{ index, number: match[1]!, title: match[2]! }] : []
  })

  const lead = tokens.slice(0, headings[0]?.index)
  const dateIndex = lead.findIndex(token => token.type === 'paragraph'
    && /^[\p{L} ]+:\s*\d{4}-\d{2}-\d{2}$/u.test(token.text)
    && token.text.endsWith(policy.effectiveDate))
  const date = lead[dateIndex]

  return {
    preface: dateIndex === -1 ? '' : render(lead.slice(0, dateIndex)),
    date: date?.type === 'paragraph' ? date.text : '',
    intro: render(lead.slice(dateIndex + 1)),
    articles: headings.map(({ index, number, title }, i) => ({
      number,
      title,
      html: render(tokens.slice(index + 1, headings[i + 1]?.index)),
    })),
  }
}
