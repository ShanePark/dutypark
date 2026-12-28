import { marked, Renderer, type Tokens } from 'marked'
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

export function renderPolicyMarkdown(markdown: string, type?: PolicyDto['policyType']): string {
  return String(marked(markdown, { breaks: true, renderer: type === 'PRIVACY' ? privacyRenderer : renderer }))
}
