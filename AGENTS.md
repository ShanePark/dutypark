# Dutypark Agent Instructions

The source code, tests, and task-specific documentation are the source of truth for implementation details.

## Implementation

- Read the relevant code, tests, and local instructions before editing.
- Before implementation, ask clarifying questions about any remaining material ambiguity that affects scope, behavior, interfaces, or acceptance criteria. Do not proceed on material assumptions.
- For behavior changes and bug fixes, start with a focused failing test whenever practical.
- Follow RED–GREEN–REFACTOR: confirm the test fails for the intended reason, make the smallest change that passes it, then refactor while keeping tests green.
- Make the smallest, simplest change that fully satisfies the request.
- Do not invent requirements, broaden scope, or add speculative abstractions or dependencies.
- Follow existing conventions and preserve unrelated behavior and work.
- Write clear code. Comment only non-obvious rationale, invariants, or constraints.

### Dutypark Scope

- Do not start development servers (`./gradlew bootRun`, `npm run dev`) unless the user explicitly asks.
- The user usually keeps the dev servers running already: the web on `http://localhost:5173` and the backend on `http://localhost:8080`. Check those ports before concluding a server is unavailable, and use the running ones for verification instead of starting your own.
- Unless explicitly platform-specific, complete service features and user-facing policy, UI, or UX changes across the backend, responsive web, and native iOS. If a client is deferred, report the gap and do not mark the work complete.

### Messages

- Every web and iOS UI string lives in `shared/i18n/messages/*.json` (format: `shared/i18n/README.md`). Edit strings only there, then run `npm run i18n` in `frontend/`.
- `frontend/src/i18n/messages/ko.ts`, `en.ts` and every iOS `.xcstrings` catalog are generated. Never edit them by hand, including in Xcode's String Catalog editor; CI fails when they differ from `shared/i18n`.
- To add or change a string:
  1. Edit one entry with `ko`, `en`, and the `web` paths and/or `ios` `Table/key` names that use it. When web and iOS show the same text, reuse one entry for both.
  2. Run `npm run i18n` in `frontend/`.
  3. Commit the JSON together with the regenerated files.
  - A new iOS table also needs an entry in `shared/i18n/catalogs.json`.
- Never hard-code user-facing text in `.vue`, `.ts` or `.swift` sources, and never reference a key the catalogs do not define.
- When you remove the last use of a key, delete its entry.
- Follow the copy style that `frontend/src/i18n/copyStyle.test.ts` checks for every string: English writes "To-do", and errors read "Couldn't …" with a straight apostrophe.
- Run `npm run i18n:check` before committing message changes.
- `frontend/src/i18n/sourceGuards.test.ts` and `ios/DutyparkTests/LocalizationSourceGuardTests.swift` fail on literal keys the catalogs lack and on Hangul in source code. Fix the source instead of extending their allowlists; allowlist only text that is not UI copy, with a reason.

### Local Development

- Run Gradle commands from `backend/`.
- The local development database is defined in `deploy/dev-db/docker-compose.yml`. From the repository root, start it with `(cd deploy/dev-db && docker compose up -d)` and stop it with `(cd deploy/dev-db && docker compose stop)`. The `dutypark-dev-db` container stores MySQL data in the ignored `deploy/dev-db/data/` directory and serves `dutypark` on port 3307.
- Local backend database connection settings are in `backend/src/main/resources/application-dev.yml`.
- Check for already-running servers with `lsof -nP -iTCP:5173 -iTCP:8080 -sTCP:LISTEN`. If a port is listening, that server is the user's: use it, and never restart or stop it.

### Web Browser Verification

- Use Playwright in headless mode for browser verification. Do not use Computer Use or control a visible browser or app window; that interrupts the user's work. If the sandbox blocks headless browser startup, request the needed execution permission instead of switching to Computer Use.
- For manual web verification, use the running local web app at `http://localhost:5173` and sign in with `test@duty.park` / `12345678`.
- The account above is for local development browser checks. Accounts and data from `docs/demo` and `seed-local-demo` are reserved for automated app tests and screenshot fixtures; do not use them for ordinary local web verification.
- For web changes involving design, hover, interaction, or themes, run the relevant automated checks first, then verify the change in a real browser while signed in with the local development account. When relevant, check light and dark themes, desktop hover and focus states, and responsive/touch behavior.
- Do not restart or stop development servers, create or seed accounts, or change passwords for browser verification. If sign-in or verification is unavailable, report the exact reason.
- Completion reports for applicable web changes must state what browser verification was performed.

### Flyway Migrations

- Once a versioned Flyway migration file is created, treat it as immutable: never modify its contents, rename it, renumber it, or delete it.
- Add every follow-up change or correction as a new migration with a version higher than all existing migrations.

## Delegation and Parallel Work

- The main agent's primary role is orchestration: planning, decomposition, delegation, coordination, review, user communication, and handling additional work—not hands-on execution.
- Delegate repository exploration, implementation, testing, and verification to subagents by default. Do not occupy the main agent with substantial work that can be delegated.
- Maximize safe parallelism across independent workstreams.
- The main agent may directly handle only brief, local tasks that do not benefit from delegation, as well as integration, conflict resolution, or work that requires its broader context.
- Give each delegated task a single owner with explicit scope, deliverables, dependencies, and verification criteria.
- Parallelize only independent work. Concurrent writes must not overlap in files, mutable state, or contracts.
- Shared files and cross-cutting contracts must have a single owner.
- The main agent remains accountable for integration, review of the final diff and verification results, and the accuracy of the completion report.

## Completion

- Run verification proportional to the change, starting with focused checks and expanding based on risk and blast radius.
- Never weaken or bypass tests or checks to make a change pass.
- Do not claim completion without relevant verification. State exactly what was not verified and why.
- Distinguish failures caused by the current change from pre-existing failures.
- Report what changed, the checks run and their results, unverified areas, and remaining risks or assumptions.

### Dutypark Verification

- Backend: run focused Gradle tests first, then expand by risk.
- Web: run `npm run type-check` and `npm run build`, plus affected tests.
- iOS: when affected, run the build and `DutyparkTests` unit tests documented in `ios/README.md` by default.
  - While iterating, run only the affected test classes or methods with `-only-testing:DutyparkTests/<TestClass>`.
  - Run the full `DutyparkTests` suite once, when the work is finished and before reporting completion or committing.
  - When several agents work in parallel, the main agent owns that single full run. Subagents run focused tests only.
- Do not run `DutyparkUITests` as part of default verification, including UI tests related to the changed area. Run specific or full iOS UI tests only when the user explicitly requests them; full iOS UI test runs are strictly opt-in.
- After completing an iOS app change, install the latest successfully verified build on the simulator named exactly `iPhone 13 mini` so the user can inspect it immediately. This does not authorize starting a development server. If that simulator is unavailable or installation is blocked by CoreSimulator or another error, report the exact reason.
- Also build and install the latest verified version on the user's connected physical iPhone after every iOS app change. If multiple physical iPhones are available and the user's device cannot be identified, ask which one to use. If the device is disconnected or signing, pairing, or installation is blocked, report the exact reason.

### iOS Build Artifacts

- Reuse documented, fixed DerivedData paths for routine verification. Do not create persistent date- or task-specific build directories for each verification run.
- Install the original build product directly on the simulator or device when possible. Avoid duplicate app copies such as `verified-simulator`; when re-signing requires a copy, use a task-owned temporary path.
- When an isolated build is necessary, use a task-owned temporary path and remove the temporary products and unneeded DerivedData created by that task after testing and installation. Preserve active builds, other tasks' files, and pre-existing user artifacts.
- Do not delete release `.xcarchive` bundles, dSYMs, IPAs, or release records without an explicit request.

### iOS Simulator Resources

Each booted simulator uses a lot of memory. The shared `Dutypark` scheme runs both test targets serially (`parallelizable = "NO"`), so `xcodebuild test` uses only its destination simulator. Keep it that way; parallel clones caused severe memory pressure.

- Check before booting a simulator or starting `xcodebuild test`:
  - memory pressure: `sysctl -n kern.memorystatus_vm_pressure_level`, where 1 is normal, 2 is warn and 4 is critical;
  - booted simulators: `xcrun simctl list devices booted`;
  - booted test clones: `xcrun simctl --set testing list devices | grep Booted`.
- Do not start a run while pressure is above normal or another iOS test run is active. Wait for it to finish, or report the reason.
- Never run more than one `xcodebuild test` at a time, including across agents.
- After testing, shut down the simulators you booted. Never shut down or erase `iPhone 13 mini` or other simulators you did not boot.

### iOS Interaction Feedback

- Use semantic haptics consistently throughout the iOS app: `.selection` for tabs, menus, pickers, toggles, consent choices, and other discrete value changes; a routine impact for explicit modal dismissal and navigation; `.warning` before logout, deletion, or other destructive intent; and `.success` only after a create, update, delete, or save operation has actually completed.
- Use `.error` or `.warning` for actionable validation or API failures. A deliberately dismissed modal may use a routine impact, but a cancelled operation must not emit outcome feedback. Keep no-op actions, disabled controls, and passive modal/view disappearance silent.
- Centralize feedback through the shared `sensoryFeedback` helper (or the existing shared abstraction), trigger one event per semantic transition, and avoid duplicate press-plus-result feedback for the same action.
- Keep haptic decisions at the UI/view-model/store result boundary so feedback reflects the completed outcome rather than merely a button press. Add focused tests for the mapping and trigger guards; hardware haptic output itself does not need UI-test coverage.

## Git

- Write all GitHub-facing communication and metadata in English, including issue and PR titles and bodies, comments, and review comments. This does not require localized user-facing product content or app release note copy to be in English.
- Do not perform version-control operations that change local or remote repository state unless explicitly requested.
- Before any requested version-control write, inspect the working tree and relevant diffs.
- Commit only changes made for the current task.
- Treat pre-existing changes as user-owned. Never discard, overwrite, stage, or commit unrelated work.

### Release Notes

- Open human-authored PRs to `main` as drafts. Follow [the release note guide](frontend/src/releaseNotes/README.md) before marking them ready. Dependabot dependency updates remain exempt.
- For any user-visible change, use the real PR number and push exactly one short entry in English and Korean. Check that day's existing entries and published tags before choosing the next version. Never reuse an old tag.
- Use `skip-release-note` only for PRs with no user-visible changes. Add the label to the draft and omit the PR's entry. The label and entry cannot coexist. Builds and deployment still run. Both automatic and manual GitHub Releases skip the PR.

## Communication

- Respond to the user in Korean.
