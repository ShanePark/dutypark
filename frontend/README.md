# Dutypark Frontend

Vue 3 SPA for Dutypark. The frontend is Vite-based, cookie-authenticated through the shared backend client, localized, and installable as a PWA with web push support.

## Tech Stack

| Category | Technology |
|----------|------------|
| Framework | Vue 3 with `<script setup lang="ts">` |
| Build | Vite + `@vitejs/plugin-vue` |
| Language | TypeScript |
| State | Pinia |
| Routing | Vue Router |
| Localization | Vue I18n (`ko`, `en`) |
| Styling | Tailwind CSS 4 + `--dp-*` design tokens |
| Tests | Vitest |
| UI helpers | Lucide Vue, SweetAlert2, Uppy, SortableJS, Pickr |

## Quick Start

```bash
npm install
npm run dev
npm run type-check
npm run build
npm run test
```

The dev server runs on `http://localhost:5173` and proxies `/api`, `/admin/api`, `/logout`, and `/docs` to the backend on `http://localhost:8080`.

## Environment

| Variable | Purpose |
|----------|---------|
| `VITE_NAVER_CLIENT_ID` | Shows Naver login and linking when set; the value itself is not used |
| `VITE_APPLE_CLIENT_ID` | Apple Services ID for the Sign in with Apple JS SDK |
| `VITE_APPLE_REDIRECT_URI` | Redirect URI registered for that Services ID; the Apple button stays disabled unless both Apple values are set |

Vite reads these values from `frontend/.env.development`, `frontend/.env.production`, or process environment. Backend OAuth credentials and shared deployment variables live in `deploy/.env.sample`.

## Project Structure

```
src/
├── api/           # Axios API modules; authenticated calls use the shared cookie clients
├── assets/        # Bundled fonts
├── components/    # Common UI, layout, duty, team, todo, member, admin, and intro components
├── composables/   # useSwal, useKakao, useNaver, useApple, usePushNotification, and UI helpers
├── stores/        # auth, notification polling/badge state, theme, locale, AI schedule consent, content filter
├── styles/        # Intro page styles; global styles and design tokens live in style.css
├── test/          # Shared Vitest environment and host renderer
├── views/         # Route-level pages for dashboard, auth, duty, todo, member, team, notifications, more, settings, admin, guide, support, policy, account deletion status
├── i18n/          # Locale utilities and message bundles
├── notifications/ # Static notification rendering helpers for push/service worker contexts
├── push/          # Service worker runtime and push presentation helpers
├── releaseNotes/  # Release-note authoring documentation
├── router/        # Route definitions and auth/admin guards
├── types/         # Shared TypeScript DTOs and UI types
└── utils/         # Date, visibility, redirect, notification, and push utilities
```

## Auth And API

`src/api/client.ts` owns two Axios clients that share one refresh state:

- `apiClient` (default export) uses `/api`; `adminApiClient` uses `/admin/api`.
- `withCredentials: true` sends HttpOnly access/refresh cookies.
- A signed-in session refreshes through `/auth/refresh` before a request when its access token has a minute or less left (`accessTokenExpiry.ts` reads the `access_token_expires_at` cookie). Session endpoints and impersonation sessions skip this, and the request still goes out when the refresh fails on the network or with a 5xx.
- A 401 is the fallback: concurrent 401s share one refresh, then each request replays once. Session endpoints and one-time POSTs (`unauthorizedRetryPolicy.ts`) are not replayed, and an expired impersonation session is ended instead of refreshed.
- The SPA does not persist access tokens in `localStorage`.
- Backend Bearer-token fallback still exists for non-SPA clients.

Kakao and Naver login/link flows live in `useKakao.ts` and `useNaver.ts`. Both post to `/api/auth/oauth2/authorize` and navigate to the `authorizationUrl` the backend returns; the backend owns the state and callback URL. `useApple.ts` opens the Apple JS SDK popup and exchanges the credential through `/api/auth/web/oauth/apple/exchange`.

## Routes

| Path | Auth | Description |
|------|------|-------------|
| `/` | Optional | Dashboard |
| `/auth/login` | Guest only | Login page |
| `/auth/oauth-callback` | Public | OAuth redirect handler |
| `/auth/sso-signup` | Public | SSO signup |
| `/auth/sso-congrats` | Required | Post-signup page |
| `/auth/account-deletion-oauth-callback` | Public | OAuth reauthentication return for account deletion |
| `/account-deletion-status` | Public | Account deletion status |
| `/duty/:id` | Optional | Duty calendar |
| `/todo` | Required | Kanban todo board |
| `/more` | Required | Menu for pages outside the footer tabs |
| `/member` | Required | Profile, duty pattern, calendar visibility, AI schedule consent, managed accounts, sessions, social login, and account |
| `/settings` | Required | Theme, language, and push notifications |
| `/friends` | Required | Friends and relationship requests |
| `/team` | Required | Team calendar |
| `/team/manage/:teamId` | Required | Team management |
| `/notifications` | Required | Notification list |
| `/admin` | Admin | Admin dashboard |
| `/admin/teams` | Admin | Admin team list |
| `/admin/reports` | Admin | Report moderation |
| `/admin/inquiries` | Admin | Inquiry inbox |
| `/admin/dev` | Admin | Development playground |
| `/support` | Public | Support and inquiries |
| `/guide` | Public | Product guide and changelog |
| `/terms`, `/privacy` | Public | Policy pages |

Any other path renders the not-found page. Routes are defined in `src/router/routes.ts`. When a new route should be discoverable from navigation, also add it to the More menu (`src/views/more/moreMenu.ts`) or the footer tabs (`src/components/layout/AppFooter.vue`).

## Localization

User-facing copy is edited in `shared/i18n/messages/*.json` at the repository root, the single source shared with iOS (see `shared/i18n/README.md`). `src/i18n/messages/ko.ts` and `en.ts` are generated from it: never edit them by hand. `npm run i18n` regenerates them, and `dev`, `build`, `type-check` and `test` run it first; `npm run i18n:check` fails when a generated file is stale, and `npm run i18n:test` tests the generator. Supported locales are `ko` and `en`; push notifications render from the same bundles through `src/notifications/staticTranslate.ts`. Shared guide and release-note content is managed in the backend canonical JSON resources. Language names are shown in their native forms through `localeUtils.ts`.

The locale store separates detected browser locale from explicit user choice and syncs the active locale to the service worker for localized push notifications.

## PWA And Push

`public/sw.js` imports `src/push/sw-runtime.ts` during development. The production build emits `sw-runtime.js` through Vite rollup input configuration.

The service worker handles install/activate, push presentation, notification-click routing, locale cache, and app badge updates. It does not currently implement app-shell or fetch-response offline caching.

## Release Notes

Open human-authored PRs to `main` as drafts. Before marking the PR ready, follow the [release note guide](src/releaseNotes/README.md). For user-visible changes, check the day's existing entries and published tags, then push exactly one entry in English and Korean to [`release-notes.json`](../backend/src/main/resources/public-content/release-notes.json). Never reuse a tag. Run `npm run release-notes:check` from `frontend/`.

For a PR with no user-visible changes, add `skip-release-note` to the draft and omit the entry. The label and entry cannot coexist. Dependabot-only dependency updates remain exempt. Skipped PRs still build and deploy, with no in-app note or GitHub Release, including manual retries.
