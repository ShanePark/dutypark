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

Debug keeps the same servers as before: the simulator talks to `http://localhost:8080/api/`, and a device talks to production with the APNs sandbox.

## Push contract

`POST /api/auth/push/apns/register` accepts an optional `bundleId`:

```json
{ "deviceToken": "…", "sandbox": true, "bundleId": "io.github.shanepark.dutypark.dev" }
```

- If `bundleId` is missing or null, it is `io.github.shanepark.dutypark`. Shipped apps (1.4.0 and earlier) send no `bundleId`.
- It must be one of `dutypark.apns.bundle-ids` in `application.yml`, which defaults to the release and `.dev` IDs. Any other value is rejected with 400.
- Registering an existing token again updates its `bundleId` and `sandbox`.
- The `apns_installation.bundle_id` column stores the value. It is `VARCHAR(255) NOT NULL DEFAULT 'io.github.shanepark.dutypark'`, added by `V2.2.63__apns_installation_bundle_id.sql`.
- When sending, the `apns-topic` header is the installation's `bundle_id`.

## Implementation (done)

- The app identity differs between Debug and Release only in the bundle ID, display name, icon set, App Group, Naver callback scheme and Kakao native app key. These come from build settings in `ios/Dutypark.xcodeproj/project.pbxproj` and `ios/Config/`.
- The App Group comes from one build setting (`APP_GROUP_ID`) used by both entitlements files. It reaches Swift through the Info.plist key `DutyparkAppGroupIdentifier` in the app and the widget; nothing hard-codes the group string.
- The Naver callback scheme is derived from the bundle ID, both in `Info.plist` and in Swift (`NativeOAuthClient.swift`).
- `APNsRegistrationAPI.register` sends `bundleId: Bundle.main.bundleIdentifier`.
- iOS tests: `DevelopmentAppIdentityTests`, `APNsRegistrationAPITests`, `MobileOAuthClientTests` and `DutyparkWidgetSnapshotTests`.
- Backend tests: `ApnsInstallationControllerTest`, `ApnsInstallationServiceTest` and `ApnsPushServiceTest` for the push topic; `AppleClientSecretFactoryTest` and `AppleNativeAdditionalClientIdFlowTest` for the additional Apple client ID.

## Console work (done by the user)

- Kakao: a second native app key, "Dutypark Dev", with the `.dev` bundle ID.
- Naver: `io.github.shanepark.dutypark.dev.naver` as a second iOS URL scheme.
- Apple Developer portal: the `.dev` App Group, the `.dev` app and widget App IDs, and Sign in with Apple on the `.dev` app grouped with the release App ID.
