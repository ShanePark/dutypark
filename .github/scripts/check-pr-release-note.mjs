import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const locales = ['en', 'ko']
const maxChanges = 3
const __dirname = path.dirname(fileURLToPath(import.meta.url))
const repositoryRoot = path.resolve(__dirname, '..', '..')
const releaseNotesPath = path.join(repositoryRoot, 'backend', 'src', 'main', 'resources', 'public-content', 'release-notes.json')

function fail(message) {
  console.error(message)
  process.exit(1)
}

function requirePrNumber() {
  const value = process.argv[2] || process.env.PR_NUMBER || ''
  if (!/^\d+$/.test(value)) fail('Usage: node .github/scripts/check-pr-release-note.mjs <pr-number>')
  return Number(value)
}

function readReleaseNotes() {
  try {
    return JSON.parse(fs.readFileSync(releaseNotesPath, 'utf8'))
  } catch (error) {
    fail(`Unable to read canonical release notes at ${releaseNotesPath}: ${error.message}`)
  }
}

const prNumber = requirePrNumber()
const releaseNotes = readReleaseNotes()
const matches = releaseNotes.items?.filter(item => item.pr === prNumber) || []
const labels = JSON.parse(process.env.PR_LABELS || '[]')
if (!Array.isArray(labels)) fail('PR_LABELS must be an array of label names.')

if (labels.includes('skip-release-note')) {
  const id = `pr-${prNumber}`
  const hasCopy = locales.some(locale => Object.hasOwn(releaseNotes.locales?.[locale]?.entries ?? {}, id))
  if (matches.length || releaseNotes.items.some(item => item.id === id) || hasCopy) {
    fail(`PR #${prNumber} has the skip-release-note label. Remove its metadata and both localized entries or remove the label.`)
  }
  console.log(`Confirmed no public release note for PR #${prNumber}.`)
  process.exit(0)
}

if (matches.length !== 1) fail(`Expected exactly one release note for PR #${prNumber} in ${releaseNotesPath}.`)

const note = matches[0]
if (note.id !== `pr-${prNumber}`) fail(`Release note for PR #${prNumber} must use id "pr-${prNumber}".`)
if (typeof note.version !== 'string' || !note.version.trim()) fail(`Release note for PR #${prNumber} must include a version.`)

for (const locale of locales) {
  const copy = releaseNotes.locales?.[locale]?.entries?.[note.id]
  if (!copy) fail(`Missing ${locale} release note copy for PR #${prNumber} in ${releaseNotesPath}.`)
  if (
    typeof copy.title !== 'string' || !copy.title.trim() ||
    !Array.isArray(copy.changes) || copy.changes.length === 0 || copy.changes.length > maxChanges ||
    copy.changes.some(change => typeof change !== 'string' || !change.trim())
  ) {
    fail(`${locale} release note copy for PR #${prNumber} must include a title and one to ${maxChanges} changes.`)
  }
  if (Object.hasOwn(copy, 'summary')) {
    fail(`${locale} release note copy for PR #${prNumber} must not include summary; put its point in the first change.`)
  }
}

console.log(`Release note entry found for PR #${prNumber} in canonical JSON and ${locales.length} locales.`)
