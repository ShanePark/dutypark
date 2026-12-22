# Dutypark iOS

Dutypark is an iPhone-only SwiftUI app. The native client follows the web/PWA's
five-tab product structure while owning its own session, cache, outbox, and
offline recovery behavior.

## Requirements

- Xcode 26 or later
- iOS 17 or later
- Swift 6

## Native social login setup

KakaoTalk and Naver app login are enabled only when the provider SDK is
configured locally and the server advertises the native exchange capability.
Without those values, or when the provider app is not installed, the existing
web OAuth flow is used. Provider cancellation and authentication failures stay
in the native flow and are shown to the user without silently opening a web
page.

Copy `Config/OAuth.local.xcconfig.example` to
`Config/OAuth.local.xcconfig` and fill in the Kakao native app key and the
existing Naver client ID and client secret. The local file is ignored by Git;
never commit these values. Register the iOS bundle ID
`io.github.shanepark.dutypark` in the Kakao native app settings and register
`kakao<APP_KEY>` as its redirect scheme. Register
`io.github.shanepark.dutypark.naver` as the Naver iOS URL scheme; the SDK
returns to `io.github.shanepark.dutypark.naver://thirdPartyLoginResult`.
Keep the `KAKAO_NATIVE_CALLBACK_SCHEME` line from the example file so the
Kakao URL scheme matches the app key. Native Naver login is used only when
the Naver app is installed; `LSApplicationQueriesSchemes` declares the
`naversearchthirdlogin` scheme for that check. KakaoTalk is not probed: the SDK
opens it through a universal link, and when it cannot handle the login the app
falls back to the web flow.

Debug builds use a separate development identity so they install beside the
TestFlight / App Store app: bundle ID `io.github.shanepark.dutypark.dev`
(widgets `io.github.shanepark.dutypark.dev.widgets`), display name
`Dutypark Dev`, the `AppIconDev` icon, and the App Group
`group.io.github.shanepark.dutypark.dev`. The Naver scheme follows the bundle
ID (`$(PRODUCT_BUNDLE_IDENTIFIER).naver`), so the Naver console lists
`io.github.shanepark.dutypark.dev.naver` as a second iOS URL scheme. A Kakao
native app key accepts one bundle ID, so the Kakao app has a second native app
key whose bundle ID is `io.github.shanepark.dutypark.dev`; set it as
`KAKAO_NATIVE_APP_KEY[config=Debug]` in `OAuth.local.xcconfig`. Both keys
belong to the same Kakao app, so the server's `KAKAO_APP_ID` check and the
Kakao user ID are the same for both builds. Release keeps the identity above.

The Kakao SDK is initialized with `KakaoSDK.initSDK` and the Naver SDK with
`NidOAuth.initialize` during app launch. The Naver client secret is used only
inside the Naver SDK; the native exchange sends its refresh token to the
Dutypark server. Because the official Naver SDK requires the client secret in
the app, treat it as a public mobile configuration value that can be extracted
from a built IPA; the server never accepts a client-supplied secret. The
server's Kakao native configuration must use the same Kakao app ID, and its
native capability endpoint must advertise the provider before native login is
attempted.

## Offline behavior

Offline support is currently native-iOS functionality; it is not the same as
the web PWA service worker. The web worker handles push presentation,
notification-click routing, badges, and locale data, but does not cache the
app shell or arbitrary fetch responses. The native app can reopen a recently
verified regular account for up to 30 days when the API is unavailable.

### Local storage and reads

Account-scoped data is stored in Application Support under:

```text
Dutypark/Offline/accounts/<memberID>/
```

The cache contains a reduced profile snapshot (including friends and D-Days),
monthly calendar snapshots (calendar cells, schedules, duties, Korean holidays,
and compared-member duties), and the Todo board. OAuth provider identifiers and
access/refresh tokens are not written to the cache. Calendar prefetch maintains
a rolling thirteen-month window: the current month plus six months on either
side. Cached values are snapshots and may be stale until the next successful
online refresh.

When offline, Calendar and Todo can render their cached data. Home, Social,
Team, and Notifications are online-only at the root level. Cached detail views
remain read-only where a mutation would require the server.

### Offline writes and synchronization

Only these new, plain creates can be persisted while offline:

- schedules with content/title, description, visibility, and start/end times;
- Todos with title, content, status, and due date.

Schedules can be queued only for the signed-in member's own calendar. Tags,
Todo assignees, attachments, AI time parsing, edits, deletes, duty changes,
D-Day changes, friend/team actions, and notification operations require a
connection. Each queued create receives a local UUID operation ID. The ID
identifies the local outbox entry only; it is not sent as an API idempotency
header. On the server, duplicate creates are suppressed by content: schedule
owner + content + description + start/end time, and Todo owner + effective
status + title + content. Schedule visibility and Todo due date are
intentionally excluded from that identity.
The schedule save response includes `created`: `true` for a new schedule and
`false` when an existing schedule is returned or an existing ID is updated.
A direct duplicate create shows a notice rather than creation-success feedback.
Automatic outbox reconciliation still treats an existing schedule as synchronized.
Older responses containing only `id` remain compatible with the app.

The outbox stores `pending` and `permanentFailure` entries with attempt count,
last failure, and the next retry time. Recovery drains entries in creation
order. Transport/decoding failures and HTTP 408, 425, 429, and 5xx responses
use exponential backoff from five seconds up to five minutes. Validation and
permission 4xx responses become permanent failures and require an explicit
retry. A 401 stops the drain without recording a retry.
`APIClient` refreshes the access token before a request when the token is missing
or expires within 60 seconds. After a 401 it refreshes once and repeats the
request once, and a 401 that remains goes to `SessionStore`, which ends the
session. An impersonated session is never refreshed.
A failed account switch or return keeps the current account while its cookies are
unchanged. If the server accepted the change but the new account can't be loaded, or
the switch has expired, the app shows the retry screen instead of signing out.
After the server accepts a switch or return, `APIClient` holds every request except the
session endpoints and cancels them once the new account's session starts, so the previous
account's screen can't load or change the next account's data.
Logging out or switching accounts purges that account's cache and outbox, and
authentication-generation guards prevent in-flight work from crossing into a
different account. Offline mode does not provide conflict-free update/delete
sync; the server is authoritative after recovery.

The implementation lives in `Dutypark/Core/Offline/`, with the offline session
in `Dutypark/Core/Auth/OfflineSessionStore.swift`, and is covered by focused
unit tests in `DutyparkTests` (cache, outbox, session fallback, and sync
coordinator behavior).

## Home screen widget

`DutyparkWidgets` is an iOS 17+ WidgetKit extension with a large monthly
calendar widget for the signed-in member. It shows the month, weekday labels,
dates, that member's duty abbreviations, and a compact holiday name when one is
present; other members are not included. Schedule content is intentionally not
shown in the calendar widget so each date keeps a consistent duty layout.

The Todo widget supports small square and medium wide sizes. Both show up to
three incomplete Todos with their status and open the Todo screen when tapped.
The small size uses compact status icons to leave more room for titles. Choose
the size when adding the widget from the Home Screen widget gallery; on iOS
versions that support resizing, the widget's Home Screen menu also offers the
supported sizes.

The app and the extension share the App Group from the `APP_GROUP_ID` build
setting: `group.io.github.shanepark.dutypark` in Release and
`group.io.github.shanepark.dutypark.dev` in Debug. Both entitlements files use
it, and the Info.plist key `DutyparkAppGroupIdentifier` exposes it to Swift.
The app saves monthly snapshots (duties, holiday names, and each day's first
schedule title and schedule count), a Todo snapshot, and the app language in
that container, and the widgets read them without their own login session or
network request.
Server changes become visible after the app next opens online and refreshes the
current month, or after a calendar or Todo refresh. Cached months remain
available across month boundaries; a month without saved data shows a sync
prompt. Logging out clears the account's widget data and requests a widget
reload.

Before signing for a device or TestFlight, register the App Group and enable
it for both `io.github.shanepark.dutypark` and the extension App ID
`io.github.shanepark.dutypark.widgets`, then refresh their provisioning profiles.
A Debug device build needs the same for the `.dev` App IDs and App Group.

## Opening and Verification

Open `Dutypark.xcodeproj` in Xcode, or use the following command:

```sh
xcodebuild \
  -project Dutypark.xcodeproj \
  -scheme Dutypark \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  build
```

By default, run only the `DutyparkTests` unit test target by specifying the name of an installed iPhone simulator. The `-only-testing` option prevents the scheme's UI test target from running:

```sh
xcodebuild \
  -project Dutypark.xcodeproj \
  -scheme Dutypark \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  -only-testing:DutyparkTests \
  test
```

The commands above intentionally disable signing and therefore cannot verify an
App Group container. For simulator-only inspection, make a local ad-hoc build
with `CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-`, copy the product, and
re-sign the extension before the app with the App Group-only entitlements. The
entitlements files hold `$(APP_GROUP_ID)`, which `codesign` does not expand, so
the commands write the Debug group into a temporary entitlements file. This
keeps the local product launchable while registering the shared container; it
does not replace device or TestFlight signing. `xcrun simctl get_app_container
<device-udid> io.github.shanepark.dutypark.dev groups` should then list
`group.io.github.shanepark.dutypark.dev`, and `xcrun simctl launch <device-udid>
io.github.shanepark.dutypark.dev` should return a process ID.

```sh
SIGNED_DERIVED_DATA=/tmp/dutypark-widget-signed-required
LOCAL_SIGNED_APP=$(mktemp -d /tmp/dutypark-widget-local-signed.XXXXXX)
DEVICE_UDID="<device-udid>"
xcodebuild -project Dutypark.xcodeproj -scheme Dutypark \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$SIGNED_DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- build
ditto "$SIGNED_DERIVED_DATA/Build/Products/Debug-iphonesimulator/Dutypark.app" \
  "$LOCAL_SIGNED_APP/Dutypark.app"
APP_GROUP_ENTITLEMENTS="$LOCAL_SIGNED_APP/app-group.entitlements"
cat > "$APP_GROUP_ENTITLEMENTS" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.application-groups</key>
	<array>
		<string>group.io.github.shanepark.dutypark.dev</string>
	</array>
</dict>
</plist>
PLIST
codesign --force --sign - \
  --entitlements "$APP_GROUP_ENTITLEMENTS" \
  "$LOCAL_SIGNED_APP/Dutypark.app/PlugIns/DutyparkWidgets.appex"
codesign --force --sign - \
  --entitlements "$APP_GROUP_ENTITLEMENTS" \
  "$LOCAL_SIGNED_APP/Dutypark.app"
xcrun simctl install "$DEVICE_UDID" "$LOCAL_SIGNED_APP/Dutypark.app"
xcrun simctl get_app_container "$DEVICE_UDID" io.github.shanepark.dutypark.dev groups
xcrun simctl launch "$DEVICE_UDID" io.github.shanepark.dutypark.dev
```

### TestFlight Upload

After logging into the Apple Developer account in Xcode (`Xcode > Settings > Accounts`), run the local release script from the repository root:

```sh
./ios/scripts/upload-testflight.sh
```

The script reads the canonical app marketing version from
`Config/Version.xcconfig`, generates a KST `YYYYMMDD` build number, creates a
Release archive, exports it with App Store distribution signing, and submits it
to App Store Connect. The same config is inherited by the app, tests, and widget
targets, while the running app displays the built `CFBundleShortVersionString`.
Release-note metadata keeps its separate `YYYY.MM.DD` changelog version format.
Artifacts are written under `ios/build/testflight/`, which is ignored by Git.
The script removes its per-run `DerivedData-<version>-<build>` directory when it
exits, even after a failed upload, and keeps the archive and export. A
`DERIVED_DATA_PATH` you pass yourself is left in place.

The command succeeding means that the transport accepted the upload; it does
not mean that App Store Connect has finished processing or validation. Check
the build's processing state and TestFlight availability in App Store Connect
before calling a release verified. The same marketing version/build number
cannot be uploaded twice: use an explicitly increasing `BUILD_NUMBER` for a
second run on the same day. The script also refuses to overwrite an existing
archive or export path, so preserve the paths for investigation and set a new
`BUILD_NUMBER`, or `ARCHIVE_PATH` and `EXPORT_PATH`, when retrying.

For a command preview without archiving or uploading:

```sh
DRY_RUN=1 ./ios/scripts/upload-testflight.sh
```

Set `BUILD_NUMBER` to override the generated build number, for example
`BUILD_NUMBER=20260826.1` for another upload on the same day. If
`MARKETING_VERSION` is provided, it must match `Config/Version.xcconfig`; the
canonical file is the single source for the app release version. App Store
Connect processing continues asynchronously after the upload command succeeds.

### Submit for App Review

`ios/scripts/submit-review.py` (Python 3 standard library and `openssl`) uploads
an exported `.ipa` with `xcrun altool` using an App Store Connect team API key.
It then waits for processing and prepares the App Store version. If an editable
version exists it is reused; otherwise a new one is created. The script then
replaces the ko/en What's New text, rewrites the first `Version x.y.z …`
sentence of the App Review notes, attaches the build, and submits it through the
reviewSubmissions API.

Export the archive to a local `.ipa` first. Use a temporary copy of the export
options with `destination` set to `export`, written to the path the script
expects:

```sh
VERSION=1.3.1 BUILD=20261122
cp ios/ExportOptions-TestFlight.plist /tmp/ExportOptions-export.plist
plutil -replace destination -string export /tmp/ExportOptions-export.plist
xcodebuild -exportArchive \
  -archivePath "ios/build/testflight/Dutypark-$VERSION-$BUILD.xcarchive" \
  -exportPath "ios/build/testflight/local-auto-export-$VERSION-$BUILD" \
  -exportOptionsPlist /tmp/ExportOptions-export.plist -allowProvisioningUpdates
```

Set `ASC_KEY_ID` and `ASC_ISSUER_ID`, or pass `--key-id` and `--issuer-id`. The
key is read from `~/.appstoreconnect/private_keys/AuthKey_<key-id>.p8` unless
`--key-path` is given. Write the What's New text to UTF-8 files. Also write a
one-sentence review summary of what this release changes, ending with a period
and without the leading `Version x.y.z` (for example `restores tagged friends on multi-day ribbons.`).
The script replaces the notes' first sentence with `Version <x.y.z> <summary>`
and keeps the rest of the notes. Then run:

```sh
ASC_KEY_ID=<key-id> ASC_ISSUER_ID=<issuer-id> \
  python3 ios/scripts/submit-review.py \
  --build-number 20261122 \
  --whats-new-ko ios/build/testflight/whats-new-1.3.1-ko.txt \
  --whats-new-en ios/build/testflight/whats-new-1.3.1-en.txt \
  --review-summary ios/build/testflight/review-summary-1.3.1.txt
```

The marketing version comes from `Config/Version.xcconfig` and the build number
defaults to today's KST `YYYYMMDD`. Add `--skip-upload` when the build is
already uploaded. Add `--dry-run` to print the plan; a dry run makes only read
requests and does not upload.

If a previous version is still `WAITING_FOR_REVIEW` or `IN_REVIEW`, the script
asks whether to remove it from review and replace it with the new version and
build. Only `y` or `yes` continues: it cancels that review submission, waits for the
version to become editable, and reuses it. Any other answer, or a
non-interactive run, aborts without changes.

App Store Connect processing usually takes 10–30 minutes after the upload. The
script polls every 30 seconds for up to 60 minutes and fails on `INVALID` or
`FAILED` builds. Run the offline tests with
`python3 -m unittest discover -s ios/scripts/tests`.

### iOS release tags

Keep the existing `YYYY.MM.DD` release tags and add an annotated
`ios/v<marketing-version>` tag for each iOS release, such as `ios/v1.2.2`.
The iOS tag must point to the commit used to build the submitted archive;
record its marketing version and build number in the tag message. The upload
script does not create tags.

Upload transport acceptance, completed App Store Connect processing, submission
for App Review, and App Store release are separate states. Record only the state
actually confirmed; an iOS tag or successful upload alone does not confirm review
submission or release.

### Screenshots and demo captures

Use a local, marker-owned demo account and local backend data for captures;
never use production credentials or production data as a screenshot fixture.
Populate the current Asia/Seoul date, a full calendar month, Todo statuses,
friends, tags/notifications, duties, and a future D-Day before capturing. Upload
profile photos through the authenticated profile-photo flow before generating
tag/friend events so notification actor snapshots carry the same photo version.

Korean and English capture runs use separate local demo datasets; the harness
logs out first and signs in with the owner account for the selected locale,
then signs in again as the ward admin for the Team screen.

Keep raw app captures separate from App Store compositions. Produce Korean and
English sets independently, and keep UI text/data in the real app capture.
Image-generation tools may add only a restrained outer marketing canvas,
mascot, or decorative sticker; they must not redraw or translate UI text,
icons, status bars, or data. Keep App Store raw captures,
generated artwork, and final Korean/English deliverables under
`docs/app-store/{raw,generated,final}/`; see
[`docs/app-store/README.md`](../docs/app-store/README.md). The current 6.9-inch
portrait reference is `1320x2868`; verify all final dimensions against Apple's
[Screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
and [upload guidance](https://developer.apple.com/help/app-store-connect/manage-app-information/upload-app-previews-and-screenshots/).

### UI Tests (Explicit Request Only)

Do not run `DutyparkUITests` during default verification, even when an iOS UI change affects an existing UI test. Run a specific UI test or the full UI test target only when the user explicitly requests it.

To run a requested test class or method, use its Xcode test identifier:

```sh
xcodebuild \
  -project Dutypark.xcodeproj \
  -scheme Dutypark \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  -only-testing:DutyparkUITests/TestClassName/testMethodName \
  test
```

To run the full UI test target when the user explicitly requests a full UI test run:

```sh
xcodebuild \
  -project Dutypark.xcodeproj \
  -scheme Dutypark \
  -destination 'platform=iOS Simulator,name=iPhone 13 mini' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  -only-testing:DutyparkUITests \
  test
```

## Project Structure

- `Dutypark/App`: App entry point and root navigation
- `Dutypark/Core`: Shared app infrastructure
- `Dutypark/Domain`: Shared domain types
- `Dutypark/Features`: Screen-specific features
- `Dutypark/Components`: Shared SwiftUI components
- `Dutypark/Resources`: Shared String Catalogs, asset catalog, fonts, and launch screen (some features keep their own String Catalog in `Dutypark/Features`)
- `Config`: Marketing version and OAuth build settings (`.xcconfig`)
- `scripts`: Release, App Review submission, build metadata, and pagination benchmark scripts
- `DutyparkTests`: Unit tests
- `DutyparkUITests`: UI tests
- `DutyparkWidgets`: Home screen WidgetKit extension
- `DutyparkWidgetShared`: App Group snapshot contract shared by the app and widget

The `.xcstrings` String Catalogs are generated from `shared/i18n/messages/*.json`, the single source shared with the web (see `shared/i18n/README.md`). Do not edit them in Xcode or by hand: edit `shared/i18n`, run `npm run i18n` in `frontend/`, and commit the regenerated catalogs. Xcode builds the committed catalogs and needs no build script. A new table needs an entry in `shared/i18n/catalogs.json`.

The Xcode project uses filesystem-synchronized groups. In most cases, adding files to the source directories above does not require changes to `project.pbxproj`.

## Signing Status

The individual Apple Developer Program membership was approved on 2026-08-14. The Team ID is `2V47G42CDS`, and the Release bundle identifier in the Xcode project is set to the registered Explicit App ID `io.github.shanepark.dutypark` (Debug uses the `.dev` identity described above). The Sign in with Apple, Push Notifications, and Associated Domains capabilities are enabled; the entitlements also declare the App Group shared with the widgets.

After switching the Xcode Development Team and Bundle ID, a generic iOS Release build with development signing succeeded. A distribution export and App Store Connect transport upload were verified on 2026-08-22 using the local Xcode account. That archive record confirms upload acceptance only; verify App Store Connect processing/validation and TestFlight availability separately before release. When releasing under an individual membership, the account holder's legal name may appear as the App Store seller name.
