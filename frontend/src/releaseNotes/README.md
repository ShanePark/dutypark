# Release Notes

Release notes are shown in `/guide` under the changelog section. Their single source of truth is
`backend/src/main/resources/public-content/release-notes.json` at the repository root.

When preparing a human-authored PR that targets `main`:

1. Open the PR as a draft (`gh pr create --draft`) so the PR number is known. CI skips the
   release note check on draft PRs, so the PR does not show a failed check while the entry is missing.
2. Add one metadata item to `release-notes.json` with `id: "pr-<number>"`.
3. Use the PR date in Asia/Seoul as the version: `YYYY.MM.DD`.
4. If multiple PRs share a date, keep the first as `YYYY.MM.DD` and append `.02`, `.03`, and so on.
5. Add the same entry id under both `locales.en.entries` and `locales.ko.entries`.
6. Run `npm run release-notes:check` and `npm run type-check`.
7. Commit and push the entry, then mark the PR ready with `gh pr ready <number>`. The
   `ready_for_review` event runs the release note check with the entry in place.

## Writing the entry

App users read these notes in `/guide`, and the English entry becomes the GitHub Release body. Write
for users, not developers: say what they will notice, briefly.

An entry is a short `title` plus one to three `changes`. There is no `summary` field; the checks reject one.

- **Title:** a short noun phrase naming the main change (about 20 characters in Korean, 40 in English).
- **Changes:** one to three items, one short sentence each. The first change carries the main point:
  what the user gets. Order the rest by importance.
- **Include** only what a user can notice: a new feature, changed behavior, or a fixed problem they could
  have hit.
- **Leave out:**
  - tests, refactoring, CI, builds, docs, dependency updates, release tooling and version bumps;
  - small copy, spacing, color or alignment tweaks, unless they fix something users could not read or use;
  - implementation detail: components, API or key names, exact pixel or timing values.
- Group related small changes into one item instead of listing each screen or control.
- Name a platform only when the change applies to one ("iOS 앱에서" / "On iOS"); don't split items by
  web and iOS when both changed.
- Use the app's own words for screens and controls, and follow the copy style in
  `frontend/src/i18n/copyStyle.test.ts` (English writes "To-do"). The Korean and English entries say
  the same things; translate the meaning, not word for word.
- A PR with no user-visible change still needs an entry: one short change item that says so.

Do not add or edit a `contentVersion` field. The backend derives the API `contentVersion` and ETag
automatically from the canonical JSON file's SHA-256 digest.

Dependabot-only dependency update PRs are exempt from in-app release notes.

The PR CI checks the current PR number explicitly with `.github/scripts/check-pr-release-note.mjs`.
If the `pr-<number>` metadata or locale copy is missing, the PR should fail before review or merge.

The release note checker validates JSON syntax, metadata uniqueness and ordering, supported labels,
exact entry parity across both locales, and the title-plus-changes entry shape. Entries up to PR #440
predate the three-change limit and keep their longer lists.

The public-content API still returns `summary` on every release note item, always as `""`, only because
shipped iOS apps (1.4.0 and earlier) require the field. Clients ignore it; never add it back to the file.

GitHub Releases are created only for future human-authored merges. The `GitHub Release` workflow creates a date-based release from the `main` merge commit. It resolves the merged PR, skips Dependabot-only dependency update PRs, reads the matching English in-app release note entry for other PRs, and publishes its changes plus the PR link as the GitHub Release body. If the metadata or English copy is missing, the workflow fails instead of publishing a different release note.

If a release ever needs to be retried, run the workflow manually with `workflow_dispatch` and the merged PR number.
