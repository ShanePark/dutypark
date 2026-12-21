# App Store Connect submission draft

Last reviewed: 2026-08-30 (KST)

The statements about app behavior and data handling were rechecked against the code on
2026-12-22. App Store Connect values were not.

This document is the version-controlled input draft for App Store Connect. It is not
evidence that the fields were saved in App Store Connect. Do not add reviewer passwords,
OAuth secrets, private keys, webhook URLs, device tokens, or real user data here.

## 1. App Privacy Details draft

App Store Connect verification on 2026-08-30: the privacy policy URL and all eight data
types below are published. Each data type is marked as linked to the user, used for App
Functionality, and not used for tracking.

Declare all listed data as **linked to the user**, used for **App Functionality**, and
**not used for tracking**, unless the final production-flow check proves a narrower
answer. Dutypark does not use data to track users across other companies' apps or sites.

| App Store Connect category | Data used by Dutypark | Recommended answer |
|---|---|---|
| Contact Info — Name | Profile name (Sign in with Apple can pre-fill it at signup), report name snapshots, and names in the admin action log | Collected, linked, App Functionality, not tracking |
| Contact Info — Email Address | Email of password accounts and the reply email of inquiries (no email is requested from Apple, Kakao, or Naver) | Collected, linked, App Functionality, not tracking |
| User Content — Photos or Videos | Profile images, the profile-photo copy kept with a member report, and user-selected/camera attachments | Collected, linked, App Functionality, not tracking |
| User Content — Customer Support | Inquiry subject/body, replies, history, and related support metadata | Collected, linked, App Functionality, not tracking |
| User Content — Other User Content | Schedules, D-Days, duty data, Todo, team/friend content, report text and content snapshots, and file attachments | Collected, linked, App Functionality, not tracking |
| Identifiers — User ID | Dutypark account/member/session relationships and OAuth account links | Collected, linked, App Functionality, not tracking |
| Identifiers — Device ID | APNs registration token and device/session registration metadata | Collected, linked, App Functionality, not tracking |
| Other Data Types | IP address, user-agent, session/security/consent metadata, operational and account-deletion records | Collected, linked, App Functionality, not tracking |

The bundled iOS privacy manifest must contain the corresponding collected-data entries,
including `NSPrivacyCollectedDataTypeCustomerSupport`. The manifest is a binary declaration
and does not replace App Store Connect Privacy Details.

### Processors and external flows

- Apple, Kakao, and Naver provide authentication. Dutypark stores the account link. For
  Apple it also stores an encrypted refresh token, so access can be revoked. Kakao and
  Naver tokens are used only to look up the provider account ID and are not stored on the
  server.
- Apple login on iOS and the web requests the name scope, never the email scope. The name
  only pre-fills the signup form; it reaches the server as the profile name when the user
  submits that form.
- Apple Push Notification service receives the device token and notification payload
  required to deliver notifications. The payload can carry the sender's name and a
  schedule, to-do, inquiry, or team title. Do not add other personal or free-form content.
- Google Gemini receives only the date and title of a schedule, and only for users whose AI
  schedule parsing is on: users who opted in to `AI_SCHEDULE_PARSING`, and members registered
  before that consent was introduced in August 2026. Either can turn it off in settings.
  Dutypark does not intentionally send member, team, or record identifiers in that request.
  Manual schedule entry remains available.
- Current Slack application events are restricted to fixed operational text, enums,
  team-managed labels (team names and duty type names), exception class names, the HTTP
  method, route pattern, and status code, short operational values such as an attempt count
  or holiday year, and the build branch and commit; member names, email addresses, user IDs,
  record IDs, IP addresses, inquiry/report content, request bodies, exception messages, and
  stack traces are excluded. If production behavior later sends user-linked data, update
  both the policy and App Privacy Details.

### Retention and deletion boundaries

- Account deletion is asynchronous and normally completes within five minutes for the
  account data and files identified by the product UI. A receipt can be checked after
  sign-out; receipt status is retained for 30 days.
- Incomplete uploads are cleaned up after 24 hours. Login-attempt data is kept for 7 days,
  and operational logs for up to 365 days, as stated in the current privacy policy.
- In-app notifications are deleted after 30 days. A pending social sign-up is deleted when
  the sign-up completes, or by a daily job once it is a day old. The current privacy policy
  does not state these two periods.
- Inquiry and report records, including necessary content/name snapshots, may remain after
  account deletion until the support, safety, dispute, or legal purpose ends. No fixed
  purge period is currently approved for these records. Only the profile-photo copy kept
  with a member report is purged automatically, 180 days after the report is closed. Do
  not answer App Store Connect or Review Notes as if these records are deleted within five
  minutes. Exact periods, minimization, and access controls remain non-blocking
  privacy-governance follow-up work.

Public privacy policy URL: <https://dutypark.o-r.kr/privacy>

The page was opened without a login gate on 2026-08-29 and displayed the policy with an
effective date of 2026-08-19.

As of 2026-12-22 that policy, still the latest version in the repository migrations, is
behind the code. It says iOS and the web do not request the Apple name scope and that the
Apple name is not sent to the server. It says AI schedule parsing runs only after explicit
consent to the current version of the notice, but members registered before that consent was
introduced have it on without opting in (`V2.2.30`), and the server also accepts an earlier
consent to an older version. It also does not mention:

- the inquiry subject and the team name that some iOS push notifications show;
- the profile-photo copy kept with a member report, or its 180-day purge;
- the schedule edit history, which keeps the member IDs of the author, editors and tagged
  members;
- each member's last login and last activity times;
- the admin action log, which keeps member names. Entries not linked to a report are deleted
  with the target member's account.

## 2. Review Notes draft (English)

Copy the following into Review Notes after confirming the reviewer account is active.
Credentials belong exclusively in App Review Information's secure username/password
fields, never in these notes.

> Dutypark is a productivity app for personal schedules, shift calendars, D-Days, to-do
> items, and optional team/friend sharing. It does not provide a social feed, content
> discovery, or user-to-user chat.
>
> Sign in with the reviewer account supplied in App Review Information. The primary tabs
> are Home, Calendar, To-do, Team, and More. The reviewer account has representative sample
> data. Camera access is requested only when the reviewer chooses to take a photo. Photos
> and files are chosen through the system pickers, without a library permission prompt.
>
> User-generated text can be reported and the related user can be blocked from the
> relevant shared-content flow. Dutypark applies a content filter to covered public/shared
> text fields. The service has no public social feed.
>
> AI schedule parsing is optional. New accounts see a separate consent disclosure before
> first use, and users can turn the feature off in settings at any time. Only the selected
> date and schedule title are sent for parsing; manual entry remains available if the
> feature is off or parsing fails.
>
> Account deletion is available in the app at More > profile card > Delete account. After
> the final confirmation, the request is processed asynchronously and normally completes
> within five minutes. The app signs the user out and provides a receipt-based status page
> that can show processing, completed, or failed/support states. Inquiry and report records
> may be retained separately for support, safety, dispute, or legal purposes as described
> in the privacy policy; the five-minute estimate does not apply to those retained records.
>
> Apple, Kakao, and Naver are optional external sign-in providers. Core functionality is
> available with the reviewer account supplied in App Review Information, without using
> a reviewer's personal third-party account. The reviewer account and core backend will
> remain available throughout review.
>
> Please review other feature flows before using Delete account because successful
> deletion permanently removes that login.

## 3. Review account operation

Put the reviewer username and password only in App Store Connect's secure
`App Review Information` fields, and keep that account and the core backend available for
the review window. This is covered by the consolidated App Store Connect list below.

Use a reviewer account created after the AI consent was introduced (`V2.2.30`, August 2026).
Older accounts already have AI schedule parsing on, so the disclosure described in the
Review Notes does not appear for them.

## 4. Age Rating questionnaire

The following answers were saved in App Store Connect on 2026-08-30 after checking the
current questionnaire wording against the product behavior.

| Questionnaire area | Saved answer and rationale |
|---|---|
| Primary category | Productivity |
| User-Generated Content | Yes. Users create schedules, D-Days, Todo, profile text, team/friend content, photos, and files; some schedule/D-Day content can be public or shared. Reporting, blocking, and text filtering are present. |
| Messaging and Chat | No. Inquiry replies are customer support, not communication between users; there is no direct or group chat. |
| Social Media | No based on the current product: there is no social feed, discovery, recommendation, follower graph, or general-audience posting surface. Public links and ShareLink exist, so re-evaluate if App Store Connect defines those as social-media functionality. |
| Unrestricted Web Access | No. External policy/support/authentication pages and purpose-specific links are not a general web browser, and the final binary has no service-admin web console. |
| Advertising | No, based on the current source, product flow, and production configuration. |
| Contests, Gambling, Loot Boxes | None. |
| Sexual Content, Nudity, Violence, Alcohol, Tobacco, Drugs, Medical/Treatment | Not intentionally provided by Dutypark. Answer frequency using actual production content and the questionnaire wording; do not treat a banned-word list as proof that user-entered content can never appear. |
| Parental Controls / Age Assurance | None in the current product. Do not claim these controls unless implemented and reviewer-visible. |

The saved result is global **4+**, **All Ages** in Korea, **6+** in Brazil, and **00+** in
Vietnam. If the product later adds a social feed, discovery/recommendation, user chat,
advertising, age-gated content, or intentionally provided mature content, reassess the
answers before the next submission.

## 5. Required in App Store Connect

- [x] App Store Connect Privacy Details saved values and public privacy-policy URL.
- [x] Content Rights declares that the app has the necessary rights to its third-party content.
- Review Notes and secure reviewer-account fields saved values.
- [x] Questionnaire answers and calculated age rating.
- [x] Prepared ko/en screenshots uploaded in the intended order.
- Uploaded build processing and export-compliance status.
