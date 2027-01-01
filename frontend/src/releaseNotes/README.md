# Release Notes

Release notes are shown in `/guide` under the changelog section. Their single source of truth is
`backend/src/main/resources/public-content/release-notes.json` at the repository root.

## Preparing a PR to `main`

Open a human-authored PR as a draft (`gh pr create --draft`) to get its number. The PR-specific
check waits until the PR is ready. Choose one path before running `gh pr ready <number>`.

- **User-visible changes.** Commit and push exactly one entry for the PR using the steps below.
  If the PR also includes internal work, describe only the user-visible changes.
- **No user-visible changes.** Run `gh pr edit <number> --add-label skip-release-note` while the PR
  is a draft. Omit the PR's metadata and both translations. The label and an entry for the same PR
  cannot coexist. If the scope changes, remove the label before adding an entry.

Dependabot-only dependency updates remain exempt. Skipping a note leaves builds and deployment
unchanged and creates neither an in-app entry nor a GitHub Release, even on a manual retry.

## Choosing a version

1. Use the PR date in Asia/Seoul. Check both `release-notes.json` and the remote tags for that date
   (`git ls-remote --tags origin 'refs/tags/YYYY.MM.DD*'`, substituting the actual date).
2. Use `YYYY.MM.DD` for the first version, then `.02`, `.03`, and so on. Continue after the highest
   number in either source. Never reuse a published tag, even if its in-app entry was removed.
3. Add one item with `id: "pr-<number>"` and the chosen version. Add the same ID under
   `locales.en.entries` and `locales.ko.entries`.
4. From `frontend/`, run `npm run release-notes:check` and `npm run type-check` before committing.

## Writing the entry

App users read these notes in `/guide`, and the English entry becomes the GitHub Release body. Write
briefly about what users will notice.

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

Do not add or edit a `contentVersion` field. The backend derives the API `contentVersion` and ETag
automatically from the canonical JSON file's SHA-256 digest.

## Validation and publication

The PR check in `.github/scripts/check-pr-release-note.mjs` validates the entry or exemption
for the current PR number.

The release note checker validates JSON syntax, metadata uniqueness and ordering, supported labels,
exact entry parity across both locales, and the title-plus-changes entry shape. Entries up to PR #440
predate the three-change limit and keep their longer lists.

The public-content API still returns `summary` on every release note item, always as `""`, only because
shipped iOS apps (1.4.0 and earlier) require the field. Clients ignore it; never add it back to the file.

After successful deployment, the GitHub Release workflow publishes the matching English entry and
PR link against the `main` merge commit. Missing metadata or English copy fails publication for an
eligible PR. To retry, use `workflow_dispatch` with the merged PR number. The same exemptions apply.
