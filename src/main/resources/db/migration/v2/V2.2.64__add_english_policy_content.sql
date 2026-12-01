-- Adds an English body (content_en) to policy_version and translates the version of each policy type
-- that is current as of this migration. Version, effective date and current-version selection stay
-- locale-independent because the version is the consent key; older versions keep content_en NULL and
-- English clients fall back to the Korean content for them.
--
-- Rule: every policy version published after this migration must set content_en together with content.
-- EnglishPolicyContentGuardTest fails CI otherwise. See docs/policy-versions.md.
ALTER TABLE policy_version ADD COLUMN content_en TEXT NULL;

UPDATE policy_version
SET content_en = 'Dutypark Terms of Service

This English version is provided for convenience. If it differs from the Korean version, the Korean version prevails.

Effective date: 2026-08-20

Please review these Terms before using Dutypark (the "Service").


## Article 1 (Purpose and Scope)

1. These Terms set out the conditions for using the Service and the rights, obligations and responsibilities between users and the Service provider.
2. These Terms apply to the services provided by Dutypark, including the web and the iOS app.
3. A service agreement under these Terms is formed when a user agrees to these Terms by signing up or by another method the Service presents.


## Article 2 (Accounts and Authentication)

1. Users may create an account by signing up directly or through a supported social login, and must provide accurate information.
2. Users must keep their password, login sessions and connected devices secure, and must prevent others from using their account without authorization.
3. Disconnecting a social account such as Kakao or Naver only removes the link between Dutypark and that account; it does not delete the account with the social provider itself.
4. If users suspect that their account has been stolen or used without authorization, they must report it through the contact channel provided by the Service.


## Article 3 (Service and Optional Features)

1. The Service provides schedules, duty schedules, D-Day, To-do, team, friend and family relationships, profiles, attachments and other features described on screen.
2. Web Push and iOS push notifications are optional features provided only when the user has allowed them on the device or browser and registered them with the Service. Users can turn them off in the device or Service settings.
3. AI schedule time recognition is provided only when the user has given separate optional consent. Users may withdraw consent at any time, and even if they do not consent or withdraw consent, they can create and edit schedules by entering the date and time manually.
4. The specific data processing for optional features is governed by the relevant consent notice and the Privacy Policy.


## Article 4 (User Content, Sharing and Permissions)

1. Text, images, files and other material that users enter or upload to schedules, To-dos, profiles, teams and other features are user content.
2. User content may be displayed to, shared with or downloaded by other users according to the visibility chosen by the user, team, friend, family, manager and To-do participant relationships, and the permissions of each feature.
3. Attachments follow the access permissions of the item they are linked to, such as SCHEDULE, PROFILE, TEAM or TODO. Users must not upload files that infringe the rights of others or violate the law.
4. Data used jointly by multiple users, such as TEAM data, may not belong exclusively to one member, and depending on team permissions and joint-use relationships it may continue to be retained or its management rights may be transferred to another administrator.


## Article 5 (Account Deletion)

1. Members may request deletion through the account deletion feature in the Service.
2. Account deletion may be processed asynchronously for safe cleanup and transfer of permissions, and use of the account is restricted while it is being processed.
3. Member-owned data and files subject to deletion are deleted according to the procedure described by the Service. However, shared TEAM data, content used together with other users, data whose permissions must be transferred, and information that must be retained under applicable laws may be retained, transferred or stored separately according to the relevant relationships and permissions or the law, so not all data is deleted at once immediately upon request.
4. Completed deletions cannot be recovered, and neither disconnecting a social account nor deleting a Dutypark account means deleting the account with the social provider.


## Article 6 (Changes to and Suspension of the Service)

1. The Service provider may change or temporarily suspend all or part of the Service for operational or technical needs, security responses or legal compliance.
2. Foreseeable significant changes or suspensions are announced in advance by reasonable means, such as an in-service notice. Where advance notice is difficult, such as in the case of an urgent outage, a security incident or a natural disaster, notice may be given afterwards.


## Article 7 (Prohibited Conduct)

Users must not engage in the following conduct.

1. Registering false information, misappropriating another person''s information, or wrongfully using an account
2. Interfering with other users'' use of the Service, accessing data without permission, or bypassing security features
3. Infringing the rights of the Service, other users or third parties, such as copyright, personal information or reputation
4. Transmitting or posting illegal or harmful content, malicious code, or automated means not provided for by the Service
5. Any conduct that violates applicable laws, these Terms or the usage standards announced by the Service

The Service provider may take necessary measures, such as stopping the violation, restricting access to content or restricting use of the account.


## Article 8 (Prohibited Content)

1. Users must not create, post, share or transmit the following content.
   1) Expressions that defame or harass others, or hate speech against a specific individual or group
   2) Obscene material or content that causes sexual humiliation, or violent or cruel content
   3) Spam, repeated transmissions, or advertising, promotional or marketing content the recipient does not want
   4) Content that impersonates another person or organization or falsely represents an affiliation
   5) Information that encourages illegal acts or is prohibited by law
   6) Personal information or private matters of others posted without their consent
2. This Article applies to all user content entered or uploaded to the Service, including schedules, To-dos, profiles, team information and attachments.
3. The Service blocks clearly violating content at the time of posting through a prohibited content filter, and content not caught by the filter is handled under Article 10 after a report is received. However, the Service provider is not obligated to monitor all user content at all times.


## Article 9 (Reporting and Blocking)

1. Users can report other users, schedules or To-dos through the reporting feature in the app and on the web. When reporting, users select a reason and may also submit details if needed.
2. Users can block other users with the blocking feature. Blocking removes the friend and family relationships between the two users, deletes pending friend requests, and blocks viewing each other''s calendars, member search, friend requests and notifications in both directions.
3. However, the duty schedules of users in the same team remain visible after blocking because they are needed for team operations.
4. The other user is not notified of the block, and users can unblock at any time from their block list.
5. Interfering with other users or the operation of the Service through false or repeated reports constitutes prohibited conduct under Article 7.


## Article 10 (Enforcement Actions and Sanction Levels)

1. The Service provider reviews the reported content and account and takes necessary action within 24 hours of receiving a report.
2. If a violation is confirmed, the Service provider takes action according to the following levels, considering the nature and severity of the violation and whether it is repeated.
   1) Warning
   2) Deletion of the content
   3) Suspension of the account
   4) Termination of the service agreement
3. For urgent or serious violations, such as those that seriously infringe the safety or rights of other users or involve illegal content, the Service provider may immediately delete content, suspend the account or terminate the service agreement without going through the levels above.
4. When an account is suspended, signing in and using the Service are restricted and all existing login sessions are ended. During the suspension, user content is retained unless it is individually deleted.
5. To protect the personal information of the users involved, the result of a report may not be shared with the reporter in detail.


## Article 11 (Appeals and Inquiries)

1. Users who object to actions under Article 10, such as content deletion, account suspension or termination of the service agreement, may file an appeal through the support page (/support). The support page can be used without signing in.
2. An appeal must include an email address for the reply and the reasons for the appeal, and the Service provider re-examines the grounds for the action in the order received.
3. If the appeal is found to be valid, the Service provider lifts or adjusts the action and sends the result to the email address provided.
4. Reports, blocks, appeals and other inquiries are received through the following channel.
   - Support page: https://dutypark.o-r.kr/support


## Article 12 (Copyright)

1. Rights to the screens, software, trademarks and content created by the Service provider belong to the Service provider or the legitimate rights holder.
2. Rights to content created by users belong, in principle, to those users.
3. Users permit the Service to store, reproduce and transmit their content to the extent necessary to provide Service features and to display the content within the sharing scope chosen by the user.
4. Users must hold the rights necessary for the content they post or share.


## Article 13 (Limitation of Liability)

1. Unless it acts intentionally or with gross negligence, the Service provider is not liable for damages caused by circumstances beyond its reasonable control, such as natural disasters, network failures, failures of external platforms or causes attributable to the user.
2. The Service is a tool that helps with schedules and collaboration, and does not guarantee the accuracy of information entered by users or its fitness for a particular purpose.
3. In principle, disputes arising between users, or between users and third parties, over content, sharing or relationships are to be resolved by the parties involved. However, this does not exclude the liability of the Service provider under applicable laws.


## Article 14 (Changes to the Terms and Consent)

1. The Service provider may change these Terms to the extent that doing so does not violate applicable laws.
2. When these Terms change, the effective date and main changes are announced by reasonable means, such as an in-service notice, and significant changes that are unfavorable to users are announced with a sufficient advance notice period.
3. Where separate consent is required by law or by the nature of the changes, the Service explicitly asks users to consent again.
4. Users who do not agree to the changed Terms may turn off optional features, or stop using the Service and request account deletion.


## Article 15 (Governing Law and Dispute Resolution)

1. These Terms and the use of the Service are governed by the laws of the Republic of Korea.
2. The Service provider and users will endeavor to resolve disputes amicably, and any dispute that is not resolved will be settled by the court of competent jurisdiction under the relevant procedural laws of the Republic of Korea.


Addendum

- Announcement date: 2026-08-20
- Effective date: 2026-08-20
- Article 8(3) of the previous Terms (effective 2026-08-18) has been revised to reflect the operation of the prohibited content filter.'
WHERE policy_type = 'TERMS'
  AND version = '2026-08-20';

UPDATE policy_version
SET content_en = 'Privacy Policy

This English version is provided for convenience. If it differs from the Korean version, the Korean version prevails.

Effective date: 2026-08-19

Dutypark (the "Service") describes below the personal information and device information it actually processes.


## Article 1 (Personal Information Processed and How It Is Collected)

| Category | Items processed | How it is collected or generated |
|------|----------|----------------|
| Direct sign-up | Name, email, bcrypt-hashed password | Entered by the user. The original password is not stored. |
| Kakao and Naver sign-up and account linking | The name the user entered directly in Dutypark, provider (KAKAO/NAVER), the provider''s unique identifier | Only the unique identifier is checked in the OAuth authentication result. The provider profile name and email are neither requested nor stored. |
| Apple sign-up, sign-in, account linking and iOS re-authentication for account deletion | The name the user entered directly in Dutypark, provider (APPLE), Apple sub, encrypted refresh token, issuing client_id | The server verifies the Sign in with Apple authentication result from the iOS app or the web. The Apple name and email are neither requested nor stored. |
| Service use | Schedules, D-Day, duty schedules, To-dos, friend, family, manager and team relationships, visibility settings, profile photos and other content entered by the user | Entered or generated while using Service features. |
| Consent records | The type of Terms or Privacy Policy and the version consented to, consent time, IP address, User-Agent | Generated during sign-up and consent. |
| Authentication, sessions and security | Refresh session identifier, IP address, User-Agent, last used time, expiry time, and the email, IP address, time and success of login attempts | Generated during login, token refresh and security checks. |
| Operational logs | May include request, processing and error information such as IP address, email, User-Agent and file name | Recorded during server operation, security response and error analysis. |
| Web Push | Subscription endpoint, p256dh public key, auth secret | Linked to the current refresh session when the user allows and subscribes to notifications. |
| iOS push | APNs device token, sandbox flag, the push preference chosen on the device | Linked to the current refresh session when the user allows and registers for notifications. |
| Attachments | Original file, original filename, MIME type, size, stored filename and storage path, thumbnail and thumbnail metadata, SCHEDULE/PROFILE/TEAM/TODO context, uploader | Processed when the user uses the attachment upload feature. |
| Social OAuth | provider, authentication purpose, callback, authorization code, identity token, raw nonce, state and its hash, PKCE code challenge and verifier verification data, one-time exchange code and its expiry and use times | Only the items needed for each authentication flow are processed temporarily while sign-in, sign-up and account linking are in progress in the iOS app and on the web, and while re-authentication for account deletion is in progress in the iOS app. |
| Schedule time extraction | Schedule date and schedule content text, extraction result | Processed only when the user has given optional consent to the current version of AI_SCHEDULE_PARSING and the operational transmission conditions are met, when the time of a schedule containing a time expression is extracted automatically. |
| Non-member inquiries | Email, subject, body, IP address | Entered or generated when a non-member submits an inquiry. |
| Member inquiries | Link to the member account, email, subject, body, IP address | Entered or generated when a signed-in member submits an inquiry. |
| Inquiry handling | Handling status, administrator notes, reply body, reply and closing times, and the identifier of the handling administrator | Generated when an administrator reviews and replies to an inquiry or changes its handling status. |
| Content reports | Name snapshots of the reporter and the reported member and links to their member accounts, the type and identifier of the reported target, the report reason and details, a snapshot of the reported content, handling status, administrator notes, handling time and the identifier of the handling administrator | Entered or generated when a member reports a member, schedule or To-do and an administrator reviews and handles the report. |

Of the account information related to social authentication that is stored permanently, for Kakao and Naver it is the name the user entered directly in Dutypark, provider (KAKAO/NAVER) and the provider''s unique identifier. For Sign in with Apple in the iOS app and on the web, the name the user entered directly in Dutypark, provider (APPLE) and the Apple sub whose signature has been verified are stored permanently. The Apple name and email are neither requested nor stored, and an existing account is never linked automatically just because the email matches. The provider access token received during the Kakao or Naver OAuth process is used only to look up the provider''s unique identifier and is not stored in the Dutypark database. The Apple refresh token and the client_id it was issued to are stored so that Apple-side authorization can be revoked first when the account is unlinked or the member deletes their account, and the refresh token is encrypted with a separate AES-256-GCM key.


## Article 2 (Purposes of Processing Personal Information)

The Service processes the above information for the following purposes.

1. Sign-up, identification of the user''s own account, login, social account linking and re-authentication
2. Providing schedules, duty schedules, To-dos, team, friend and family relationships, profiles and attachments
3. Sending Web Push and iOS notifications chosen by the user, deep link navigation and unread badge synchronization
4. Proving consent to the Terms and Privacy Policy, preventing unauthorized logins, managing sessions and responding to security issues
5. Error analysis, ensuring service stability and managing operational records
6. Providing extraction of time information from schedule text using Google Gemini to users who have given optional consent to the current version of AI_SCHEDULE_PARSING
7. Receiving and answering inquiries, checking request history, preventing misuse, and handling operations and disputes
8. Receiving, reviewing and acting on content reports, checking repeated reports, keeping the Service safe, and handling operations and disputes


## Article 3 (Retention and Use Period)

| Item | Retention and cleanup criteria |
|------|----------------|
| Member accounts and service content | Retained while the member uses the account or until the content is individually deleted. Account deletion requests are handled through a separate deletion procedure, and shared data used jointly with other users, such as TEAM data, may be retained or transferred according to the result of processing that context, to the extent needed for permission transfer and service continuity. Not all information is deleted at once immediately upon account deletion. |
| access_token session cookie | Expires after 30 minutes by default. |
| refresh_token session cookie and server refresh session | 7 days by default, and may be renewed for another 7 days from each valid refresh. Deleted on logout, when sessions are deleted individually or all at once, or in the daily cleanup after expiry. |
| Web Push and APNs registrations | Follow the retention period of the linked refresh session. Removed when the user turns off notifications, logs out, or the session is deleted or expires, or when the push provider responds that the subscription has expired. |
| Incomplete attachment upload sessions and temporary files | Valid for 24 hours after creation, and expired items are cleaned up every day at 02:00. Unneeded temporary files are also cleaned up when the user cancels or completes the session. |
| Completed attachments | Retained for as long as the related SCHEDULE, PROFILE, TEAM or TODO is kept, or until the attachment is individually deleted. On account deletion, the shared data and context processing criteria above also apply. |
| Login attempt records | Retained for 7 days under the current operating contract and then cleaned up daily. If this setting changes, this Policy will be updated as well. |
| Operational file logs | Retained for up to 365 days. |
| Inquiry records | Retained for as long as needed to receive and answer inquiries and to handle operations and disputes. The records are kept even after account deletion, and their link to the member account is removed. No fixed automatic deletion cycle is currently in place. They are deleted or anonymized once the purpose of retention has been achieved and there is no longer a possibility of related disputes or a legal need to retain them. |
| Content report records | Retained for as long as needed to review and act on reports, keep the Service safe, and handle operations and disputes. Even after the reporter or the reported member deletes their account, the records and the name and content snapshots are kept, and their link to the member account is removed. No fixed automatic deletion cycle is currently in place. They are deleted or anonymized once the purpose of retention has been achieved and there is no longer a possibility of related disputes or a legal need to retain them. |
| Mobile OAuth state and one-time exchange data | The state is valid for 5 minutes and the one-time exchange code for 2 minutes. Expired transactions are deleted by a daily job after a 1-day cleanup grace period. The provider access token is used only temporarily while looking up the unique identifier and is not stored in the database. |

Where information is found to require retention under applicable laws, it is stored separately within the scope of those laws and then destroyed. Specific statutory retention items and periods will be added to this Policy, if necessary, after a separate legal review.


## Article 4 (Cookies and Device Storage)

1. The Service uses HttpOnly cookies named access_token and refresh_token to keep users signed in. These cookies are not used for advertising or for tracking users.
2. The access_token cookie has the path / and a default lifetime of 30 minutes. The refresh_token cookie has the path /api/auth and a default lifetime of 7 days, which may be renewed.
3. Both cookies use SameSite=Lax, and the Secure attribute is used in production. The HttpOnly attribute prevents web scripts from reading the token values.
4. The web does not store authentication tokens in localStorage. However, it may store convenience data such as the dp-login-member basic member cache, an optionally remembered email, theme, language, filters, the selected D-Day, guide display state and the expiry of an administrator proxy login.
5. The iOS app uses the same HttpOnly cookie session through the URLSession cookie storage and does not store authentication tokens in UserDefaults. An optionally remembered email, language and screen selection state, dutypark.apns.device-token and the push enabled preference may be stored in UserDefaults.
6. On logout, the server refresh session and authentication cookies are cleared, and iOS also clears its local authentication cookies. Depending on the item, convenience data and push settings can be cleared by logging out, through the Service settings, by clearing browser data or by deleting the app.


## Article 5 (Push Notification Processing)

1. Push notifications are an opt-in feature used only when the user has granted permission in the browser or on iOS and registered.
2. The endpoint, p256dh and auth of a Web Push subscription, and the APNs device token and sandbox flag, are each tied to the current refresh session.
3. Notification payloads may include the notification type, notification ID, deep link URL and unread count. For display on screen, they may also include the sender''s name and the schedule or To-do title.
4. iOS notifications are sent through the Apple Push Notification service (APNs), and Web Push notifications are sent through the push service of the browser in use.
5. Related registrations are also removed when the user turns off notifications or logs out, when a refresh session is deleted, or when a refresh session expires and is cleaned up. Server registrations are also removed when a subscription is confirmed to have expired, such as by a 404 or 410 response from the Web Push provider or a 410 response from APNs.


## Article 6 (Attachment Processing and Sharing)

1. On upload, the original file and original filename, MIME type, size, the stored filename and path on the server, the thumbnail and metadata, and the context and uploader are processed.
2. Incomplete upload sessions are valid for 24 hours and are cleaned up every day at 02:00. Completed files are moved from the temporary location to the storage location of the relevant SCHEDULE, PROFILE, TEAM or TODO.
3. Attachments may be displayed to, downloaded by or shared with users who have the permissions of the relevant feature, such as schedule visibility, To-do participation or public profile reading.
4. Completed files are retained while the related context is kept or until the user deletes them individually. On account deletion, when and how some files are processed may differ depending on the result of processing shared TEAM data or contexts related to other users.


## Article 7 (Social OAuth and Use of External Services)

In principle, the Service does not provide users'' personal information to third parties beyond the scope of its purposes. The following external services are used to perform the authentication, notifications or schedule time extraction requested by the user.

| External service | Information actually sent and received | Purpose |
|------------|--------------------|----------|
| Kakao | Dutypark receives an authorization code and the unique identifier from the provider. Dutypark sends the code, callback and client information needed for the standard OAuth token exchange to the Kakao authentication server, and uses the issued access token only to look up the unique identifier. | Kakao login, account linking and re-authentication |
| Naver | Dutypark receives an authorization code and the unique identifier from the provider. Dutypark sends the code, state and client information needed for the standard OAuth token exchange to the Naver authentication server, and uses the issued access token only to look up the unique identifier. | Naver login, account linking and re-authentication |
| Apple | Dutypark receives an identity token, an authorization code and a refresh token from Apple. Dutypark sends the credentials and client information needed for token exchange and authorization revocation to the Apple authentication server. | Apple sign-in, sign-up and account linking in the iOS app and on the web, re-authentication for account deletion on iOS, and revocation of Apple authorization |
| Apple Push Notification service (APNs) | APNs device token, app identification information, sandbox or production environment, notification payload | Sending iOS push notifications allowed by the user |
| Push service of the browser in use | Web Push endpoint and encrypted notification payload | Sending Web Push notifications allowed by the user |
| Google Generative Language API (Gemini) | Schedule date and content text containing a time expression, from users who have given optional consent to the current version of AI_SCHEDULE_PARSING | Extracting the start and end times, and a title without the time expressions, from schedule text |

Automatic schedule time recognition is used only when the user has explicitly given optional consent to the current version of AI_SCHEDULE_PARSING. Users can withdraw consent at any time in settings, and the server checks the current consent and policy version again when a schedule is saved and right before the external API call from the queue. If the user has not consented or has withdrawn consent, nothing is sent to Google, and the user can enter the date and time manually.

The operator must configure only an API key of a Cloud Project for which it has confirmed that Google''s Data Processing Addendum (DPA) applies to the paid service with Cloud Billing enabled. Until this condition is confirmed, AI automatic recognition is not used in production, and schedule dates and content text are not sent to unpaid services.

Kakao and Naver access tokens are used only temporarily for the identifier lookup above and are not stored in the Dutypark database. The actual processing and storage by external services may be subject to each service''s terms and policies and to operating contracts. Legally required disclosure fields, such as the countries to which data is transferred overseas and the retention periods of external providers, are not filled in arbitrarily with unconfirmed values, and the necessary details will be additionally disclosed after the operating contracts are confirmed and a separate legal review is completed.


## Article 8 (Users'' Rights and Security Measures)

1. Users may request access to, correction, deletion and suspension of processing of their personal information, and may withdraw consent, through the Service settings and the contact channels provided. Requests involving shared data or the rights of other users are handled after the relevant relationships and permissions are verified.
2. The Service stores passwords as bcrypt hashes and does not keep the original, and applies HTTPS communication, HttpOnly, Secure and SameSite cookies, access permission checks and attachment context permission checks.
3. Unauthorized access and reuse are reduced through login attempt limits, session expiry and deletion, and verification of OAuth state, PKCE and one-time codes.


## Article 9 (Changes to this Privacy Policy)

When laws, Service features or actual data flows change, this Policy is updated accordingly, and the effective date and changes are announced in the Service.

## Article 10 (Sign in with Apple Processing in the iOS App and on the Web)

1. The Service uses Sign in with Apple for sign-in, new sign-up and linking existing accounts in the iOS app and on the web. Account deletion that requires Apple re-authentication is provided only in the iOS app.
2. The iOS app and the web do not request the name and email scopes from Apple. The Apple name and email are neither sent to nor stored on the Dutypark server, and an account is never automatically merged with an existing Dutypark account just because the email is the same.
3. To identify the account, provider (APPLE) and the sub issued by Apple, whose signature, issuer, audience, expiry, issue time and nonce the server has verified, are stored permanently. The sub is used to maintain the link between the Apple account and the Dutypark account and to find the account to sign in to.
4. For each authentication request, the iOS app and the web generate a random raw nonce and state, and the Apple authentication request uses the SHA-256-hashed nonce and the state for comparison. The web, in the Apple sign-in pop-up that uses the Apple Services ID and a registered Return URL, and the iOS app, in the Apple authentication response, compare the original state returned to them with the requested value and then discard it. The server receives the identity token, authorization code and raw nonce, does not receive the state, and verifies the nonce claim of the identity token. The identity token, authorization code, raw nonce and state are processed only temporarily during the authentication request, and their original values are not stored in operational logs or the database.
5. To prevent identity token reuse, the server stores only the SHA-256 hash of the entire original token and the token''s expiry time. These hashes are deleted daily after a 1-day cleanup grace period following token expiry. The authorization code is verified as single-use at the Apple token endpoint.
6. The server sends to the Apple token endpoint (/auth/token) the authorization code, the client_id, which is the iOS App ID or the web Services ID, and a short-lived ES256 client_secret that the server generates with the Apple Team ID, Key ID and EC private key. For web authentication, the registered redirect_uri is also sent. The server verifies again that the identity token received from Apple has the same sub, and uses the refresh token only for the revocation purposes described below.
7. The Apple refresh token is encrypted with AES-256-GCM using a dedicated 32-byte key separate from the ordinary session refresh_token and the JWT secret, and is stored together with the client_id it was issued to. Credentials linked to an account are retained while the Apple account link is maintained. Credentials not linked to any member because sign-up was not completed are managed as orphans. Even when a newly issued credential cannot be revoked immediately after an account linking failure, it is encrypted and stored in an independent transaction together with a random internal retry identifier instead of the Apple sub. For orphan credentials older than 1 day, the daily cleanup job retries Apple authorization revocation and deletes them after revocation succeeds.
8. When an Apple account is unlinked, the server first revokes Apple-side authorization by sending the decrypted refresh token, the client_id the refresh token was issued to and a client_secret generated with that client_id to the Apple revoke endpoint (/auth/revoke). After receiving a success response, it deletes the provider (APPLE) link and the encrypted credential. If revocation fails, the local link and credential are kept so that revocation can be retried.
9. When a member deletes their account, the deletion job likewise first revokes Apple-side authorization by sending the same information to the Apple revoke endpoint, and after it succeeds deletes the Dutypark account data, the provider (APPLE) link and the encrypted credential. Kakao and Naver have no stored revocation credentials, as before, so this procedure does not apply to them.
10. The information shared with Apple is the authorization code, client_id and client_secret, plus the redirect_uri for web authentication, when verifying tokens, and the refresh token, client_id and client_secret when revoking authorization. The purposes are verifying Apple sign-in and account linking credentials in the iOS app and on the web, and revoking Apple authorization when an account is unlinked or a member deletes their account. Dutypark does not request, share or store the Apple name or email.

## Article 11 (Processing of Inquiry and Report Information)

1. When a non-member inquiry is received, the email, subject, body and IP address are processed. Member inquiries add a link to the member account to the same items in order to provide the member''s own inquiry history and replies.
2. While an inquiry is handled, the handling status, administrator notes, reply body, reply and closing times, and the identifier of the handling administrator may be generated.
3. Content reports store name snapshots of the reporter and the reported member and links to their member accounts, the type and identifier of the reported target, the report reason and details, and a snapshot of the reported content. During handling, the handling status, administrator notes, handling time and the identifier of the handling administrator may be generated.
4. Inquiries are used to receive and answer them, check request history, prevent misuse, and handle operations and disputes. Reports are used to receive, review and act on them, check repeated reports, keep the Service safe, and handle operations and disputes.
5. Inquiry and report records are kept after account deletion for operations and dispute handling. The link to the member account is removed at that point, but the submitted inquiry information and handling records, and the names of the report parties, content snapshots and handling records, are not deleted automatically.
6. No fixed automatic deletion cycle is currently in place for inquiry and report records. They are deleted or anonymized once the purpose of retention has been achieved and there is no longer a possibility of related disputes or a legal need to retain them. Where retention is required by applicable laws, they are stored separately within that scope and then destroyed.

- Announcement date: 2026-08-19
- Effective date: 2026-08-19'
WHERE policy_type = 'PRIVACY'
  AND version = '2026-08-19';

UPDATE policy_version
SET content_en = 'Optional Consent Notice for AI Schedule Time Recognition

This English version is provided for convenience. If it differs from the Korean version, the Korean version prevails.

Effective date: 2026-08-14


## 1. Purpose of Use

If the user chooses, Dutypark uses an external AI processing service to extract the start and end times, and a title without the time expressions, from schedule text.


## 2. Information Sent

1. Only the schedule date and schedule content text needed for automatic time recognition are sent to the external AI processing service.
2. Member identifiers and team identifiers are not sent.
3. Consent events may record the fact of consent or withdrawal, the policy version, the time, the IP address and the User-Agent, but do not record the original schedule text, AI requests and responses, or API keys.


## 3. Retention and Processing

Dutypark uses AI requests for time extraction and does not store the original schedule text or AI responses in consent audit records. The provider actually in operation and the detailed processing terms are described in the Privacy Policy.


## 4. Optional Consent and Withdrawal

1. This consent is optional. Even without consenting, users can use core features such as creating and editing schedules by entering the date and time manually.
2. Schedule dates and content text are not sent to the external AI processing service before consent is given.
3. Users can withdraw consent at any time in the Service settings. After withdrawal, no new AI time recognition requests are sent.
4. Even if a job is waiting in the queue, the current consent status and policy version are checked again right before the actual external API call, and nothing is sent if there is no consent or consent has been withdrawn.


## 5. Changes to Consent

If important details such as the information sent, the external AI processing service or the purpose of use change, or if consent to a new policy version is required, the Service will notify users so that they can choose again.


- Announcement date: 2026-08-14
- Effective date: 2026-08-14'
WHERE policy_type = 'AI_SCHEDULE_PARSING'
  AND version = '2026-08-14';
