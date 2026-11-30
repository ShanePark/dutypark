# iOS development app identity

Debug builds install beside the TestFlight / App Store app instead of replacing it.

## Decisions (2026-11-30)

| Topic | Decision |
|---|---|
| Scope | Separate the app identity, and support push and Sign in with Apple for the development app. |
| Bundle IDs (Debug) | App `io.github.shanepark.dutypark.dev`, widgets `io.github.shanepark.dutypark.dev.widgets` |
| Bundle IDs (Release) | Unchanged: `io.github.shanepark.dutypark`, `io.github.shanepark.dutypark.widgets` |
| Display name (Debug) | `Dutypark Dev` in every language, for the app and the widget gallery |
| Icon (Debug) | The release icon with a black-edged orange diagonal `DEV` ribbon in the top-right corner (option B), in its own `AppIconDev` set |
| App Group (Debug) | `group.io.github.shanepark.dutypark.dev`, so the two apps never share widget snapshots |
| Naver callback scheme | `<bundle id>.naver`: the release value stays `io.github.shanepark.dutypark.naver`, and Debug uses `io.github.shanepark.dutypark.dev.naver` |
| Kakao | The `.dev` bundle ID has its own Kakao native app key in the same Kakao app, set as `KAKAO_NATIVE_APP_KEY[config=Debug]` in `OAuth.local.xcconfig`. |
| Universal links | Unchanged. `apple-app-site-association` lists only the release app. |
| Sign in with Apple | The `.dev` App ID is grouped with the release App ID in the Apple Developer portal, so both apps see the same Apple user. The backend accepts `oauth.apple.additional-native-client-ids` (default `io.github.shanepark.dutypark.dev`) beside `APPLE_CLIENT_ID`, picks the client ID from the identity token `aud`, and exchanges, stores and revokes with it. |

Debug keeps today's servers: the simulator talks to `http://localhost:8080/api/`, and a device talks to production with the APNs sandbox.

## Push contract

`POST /api/auth/push/apns/register` gains an optional `bundleId`:

```json
{ "deviceToken": "…", "sandbox": true, "bundleId": "io.github.shanepark.dutypark.dev" }
```

- If `bundleId` is missing or null, it is `io.github.shanepark.dutypark`. Shipped apps (1.4.0 and earlier) send no `bundleId`.
- It must be one of `dutypark.apns.bundle-ids` in `application.yml`, which defaults to the release and `.dev` IDs. Any other value is rejected with 400.
- Registering an existing token again updates its `bundleId` and `sandbox`.
- A new `apns_installation.bundle_id` column stores the value. It is `VARCHAR(255) NOT NULL DEFAULT 'io.github.shanepark.dutypark'`, added by a new migration `V2.2.63__apns_installation_bundle_id.sql`. Never edit existing migrations.
- When sending, the `apns-topic` header is the installation's `bundle_id` instead of the constant.

## Work packages

### WP-BE: backend push topic (single owner)

**Files:**
- `src/main/kotlin/.../push/apns/**`
- `src/main/resources/application.yml` (`dutypark.apns` block only)
- the new migration
- `src/test/kotlin/.../push/apns/**`

**Verification:**
- Focused Gradle tests for `com.tistory.shanepark.dutypark.push.*`.
- RED first: a registration with a `.dev` bundle ID is stored, and a push to it uses the `.dev` topic. A missing `bundleId` keeps the release topic. An unknown `bundleId` returns 400.

### WP-iOS: development identity and registration (single owner)

**Files:**
- `ios/Dutypark.xcodeproj/project.pbxproj`
- `ios/Config/*`
- both `.entitlements` files
- `ios/Dutypark/Info.plist`
- `ios/DutyparkWidgets/Info.plist`
- `ios/DutyparkWidgetShared/DutyparkWidgetSnapshot.swift`
- `ios/Dutypark/Features/Auth/NativeOAuthClient.swift`
- `ios/Dutypark/Features/Notifications/APNsRegistration.swift`
- the new `AppIconDev.appiconset`
- `ios/README.md`
- related `ios/DutyparkTests/*`

**Required outcomes:**
- Debug and Release differ only in:
  - bundle ID
  - display name
  - icon set
  - App Group
  - Naver callback scheme
- The App Group comes from one build setting (`APP_GROUP_ID`) used by both entitlements files. It reaches Swift through an Info.plist key in the app and the widget; nothing hard-codes the group string.
- The Naver callback scheme is derived from the bundle ID, both in `Info.plist` and in Swift.
- `APNsRegistrationAPI.register` sends `bundleId: Bundle.main.bundleIdentifier`.
- Release build settings for identity keys are byte-identical before and after. Check with `xcodebuild -showBuildSettings -configuration Release` for the app and the widgets.

**Verification:**
- Simulator Debug build.
- Focused `DutyparkTests` classes for the snapshot, OAuth and APNs registration.
- The main agent runs the full `DutyparkTests`, then installs on `iPhone 13 mini` and checks that both icons sit side by side.

## Console work (done by the user)

- Kakao: a second native app key, "Dutypark Dev", with the `.dev` bundle ID.
- Naver: `io.github.shanepark.dutypark.dev.naver` as a second iOS URL scheme.
- Apple Developer portal: the `.dev` App Group, the `.dev` app and widget App IDs, and Sign in with Apple on the `.dev` app grouped with the release App ID.
