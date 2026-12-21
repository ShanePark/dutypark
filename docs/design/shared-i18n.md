# Shared web/iOS message catalog

This document records the decisions. The file format and commands are in `shared/i18n/README.md`.

## Decisions (2026-11-29, revised the same day)

The first decision was a partial shared source of 300–450 keys. The user replaced it with a single source for every string, so that copy is edited in one place.

### Direction
Use a **single source for all UI strings**.
- `shared/i18n/messages/*.json` holds every web and iOS UI string, with ko and en.
  - Each entry says which platform consumes it: the web message path(s), the iOS table and key(s), or both.
  - A string that means the same thing on both platforms is one entry with both targets.
- A dependency-free Node generator writes the consumers' files:
  - web `frontend/src/i18n/messages/ko.ts` and `en.ts`, as complete generated files;
  - every iOS `.xcstrings` table, as complete generated files with the existing tables and keys, so Swift call sites do not change.
- Placeholders use the web form `{name}` in the source. The generator emits `%@`, `%lld` and so on for iOS, and positional `%1$@` when a string has two or more arguments.
- The generated files are committed.
  - The web regenerates automatically before `npm run dev`, `build`, `type-check` and `test`.
  - Xcode builds the committed catalogs and needs no build script or Node.
  - CI runs the generator with `--check` and fails when a generated file differs from the source.
- Generated files are never edited by hand. `AGENTS.md` and the READMEs say to edit `shared/i18n` and regenerate.

### Copy differences between web and iOS
- Where the same meaning has different copy, I pick one, then report it. iOS copy is the default, because iOS was the reference for the mobile-web parity work. The web copy wins when it is clearly more specific or accurate.
- Every choice from that pass is listed in the tables below, so the user can override any of them.

### English wording
- **To-do:** use `To-do` everywhere, not `Todo` or `To do`.
- **Errors:** use `Couldn't …`, not `Failed to …`, `Unable to …` or `Could not …`. Use a straight apostrophe.
- **Sign in:** use `sign in`, not `log in` (added 2026-11-30).

### Rollout (done 2026-11-29)
1. Generator, source format and a mechanical import of the web and iOS strings with no copy changes (`9a92975f`).
2. Copy unification: the differing pairs were merged and the English wording rules applied, in the source only (`694b8c40`).

### Copy style (both platforms)
- Confirmation questions use `~할까요?`, not `~하시겠습니까?`.
- Use `해 주세요`, not `해주세요`.
- Follow the standard spacing: `할 일`, `진행 중`, `이번 달`, `전체 공개`.
- Korean copy says `할 일`, not `TODO`, notifications included.
- Ellipsis is the single character `…`, not `...`.
- Quote names in confirmations with straight double quotes: `"{name}" 근무 유형을 숨길까요?`. Do not use brackets or curly quotes. This follows the existing Calendar copy.
- Guards: the `*CopyStyle.test.ts` files in `frontend/src` and `SharedCopyStyleTests` on iOS.

## Open points
- **Backend coverage:** whether a missing error-code check is a warning or a failure. No test compares every backend error code with the catalogs yet. `ApnsLocKeyCoverageTest` covers every push notification key; for API errors, `reportMessages.test.ts` and `APIErrorLocalizationTests` only check selected codes.

Closed in step 2:
- **Apple sign-in button:** keep `Continue with Apple`. The Korean label became `Apple로 계속하기` on 2026-12-01.
- **Name honorific spacing:** attach the honorific, `{name}님`, with no space.

## Copy choices

Step 2 changed 481 entries. 179 of them are choices between differing web and iOS copy; they are listed below by domain. Each value is `ko / en`. "Chosen" is the final copy, after the style and English rules. The rest are mechanical passes, counted at the end.

These tables record the 2026-11-29 pass; the current text is always in `shared/i18n/messages/*.json`. Changed since (as of 2026-12-22):
- `auth.login.social.apple`: `Apple로 계속하기 / Continue with Apple`.
- `member.accountDeletion.scope.access` also says that every active session ends. `scope.async` went back to the old web text.
- `member.visibility.options.public.label` is part of `visibility.labels.public`: `전체 공개 / Public`.
- `aiScheduleConsent.confirmTitle` en: `Allow AI to detect times?`
- `duty.schedule.placeholders.title` en: `Schedule title`.
- `duty.todo.labels.taggedFriends` and `duty.todo.labels.taggedTodo` are gone. iOS `Todo/todo.field.tags` is `참여자 / Participants`.
- `todoBoard.statusShort.inProgress` en: `Doing`.
- `team.manage.actions.addMember`: `팀원 초대 / Invite member`. `team.view.emptyDescription` asks for an invitation.
- `notifications.items.todo*` ko: `할 일` instead of `TODO`.
- `Errors/auth.oauth.mobile.pkce.invalid` en: `social sign-in` instead of `social login`.

### Common (1)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `common.actions.retry`<br>`duty.view.retry`<br>`support.history.retry`<br>`iOS Home/home.retry`<br>`iOS Notifications/notifications.common.retry`<br>`iOS Settings/settings.action.retry`<br>`iOS Calendar/calendar.retry`<br>`iOS Guest/guest.retry`<br>`iOS Localizable/common.retry`<br>`iOS Support/support.history.retry`<br>`iOS Team/team.common.retry`<br>`iOS Todo/common.retry` | 다시 시도 / Retry<br>다시 시도 / Try again | 다시 시도 / Retry<br>다시 시도 / Try again | 다시 시도 / Try again | iOS uses "Try again" 7:3; web is split 2:3. One shared retry label. |

### Auth & policy (8)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `auth.login.social.apple`<br>`iOS OAuth/auth.oauth.apple` | Apple로 로그인 / Sign in with Apple | Apple로 로그인 / Continue with Apple | Apple로 로그인 / Continue with Apple | iOS default. This is the open "Apple sign-in button" point in the design doc. |
| `auth.ssoSignup.policy.termsTitle`<br>`iOS OAuth/auth.oauth.signup.terms` | 이용약관 / Terms of Service | 서비스 이용약관 / Terms of Service | 서비스 이용약관 / Terms of Service | iOS default; ko matches "Terms of Service". |
| `auth.ssoSignup.policy.viewAll`<br>`iOS OAuth/auth.oauth.signup.viewPolicy` | 전체보기 / View full document | 전체보기 / View full text | 전체보기 / View full text | iOS default. |
| `auth.ssoSignup.title`<br>`iOS OAuth/auth.oauth.signup.title` | 회원가입 / Sign up | 회원가입 / Create account | 회원가입 / Create account | iOS default; matches the submit button "Create account" on both platforms. |
| `policy.loading`<br>`iOS Guest/guest.policy.loading` | 약관 정보를 불러오는 중입니다. / Loading policy document. | 정책을 불러오는 중 / Loading policy | 정책을 불러오는 중… / Loading policy… | iOS wording plus the ellipsis every other loading string uses. |
| `policy.privacy.title`<br>`auth.ssoSignup.policy.privacyTitle`<br>`iOS Settings/settings.policy.privacy` | 개인정보 처리방침 / Privacy Policy | 개인정보처리방침 / Privacy Policy | 개인정보 처리방침 / Privacy Policy | Style rule (iOS "개인정보처리방침"); iOS OAuth table already uses the spaced form. |
| `policy.unavailable`<br>`iOS Guest/guest.policy.unavailable`<br>`iOS Settings/settings.policy.unavailable` | 내용을 불러올 수 없습니다. / Unable to load the content. | 정책을 표시할 수 없습니다. / The policy is unavailable.<br>정책을 불러올 수 없습니다 / Policy unavailable | 정책을 불러오지 못했습니다. / Couldn't load the policy. | Three variants; merged into one specific error that already follows the Couldn't rule. |
| `report.login.message`<br>`iOS Guest/guest.calendar.report.loginMessage` | 신고하려면 로그인이 필요합니다. / You need to log in to report. | 신고하려면 로그인이 필요합니다. / You need to sign in to report. | 신고하려면 로그인이 필요합니다. / You need to sign in to report. | iOS default. |

### Settings & account (39)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `member.account.deleteAccount`<br>`member.accountDeletion.title`<br>`iOS Settings/settings.accountDeletion.title` | 회원 탈퇴 / Delete account | 계정 삭제 / Delete account | 계정 삭제 / Delete account | iOS ko matches "Delete account". Web uses "회원 탈퇴" across the whole deletion flow (12 strings) — decide the term once. |
| `member.account.deleteInfo`<br>`iOS Settings/settings.account.deleteInfo` | 회원 탈퇴는 관리자에게 문의해 주세요. / Please contact an administrator to delete your account. | 회원 탈퇴는 관리자에게 문의해 주세요. / Please contact the administrator to delete your account. | 계정 삭제는 관리자에게 문의해 주세요. / Please contact the administrator to delete your account. | iOS default. |
| `member.accountDeletion.completion.acceptedTitle`<br>`iOS Settings/settings.accountDeletion.accepted.title` | 회원 탈퇴 요청이 접수되었습니다 / Your account deletion request was accepted | 탈퇴 요청이 접수되었습니다 / Deletion request received | 계정 삭제 요청이 접수되었습니다 / Account deletion request received | Same meaning; uses the "계정 삭제" term. |
| `member.accountDeletion.completion.signedOut`<br>`iOS Settings/settings.accountDeletion.accepted.loggedOut` | Dutypark에서 안전하게 로그아웃되었습니다. / You have been safely signed out from Dutypark. | Dutypark에서 안전하게 로그아웃되었습니다. / You have been safely signed out of Dutypark. | Dutypark에서 안전하게 로그아웃되었습니다. / You have been safely signed out of Dutypark. | "signed out of" is idiomatic. |
| `member.accountDeletion.final.irreversible`<br>`iOS Settings/settings.accountDeletion.final.irreversible` | 이 요청은 취소할 수 없으며 삭제된 계정 데이터는 복구할 수 없습니다. / This request cannot be undone. Deleted account data cannot be restored. | 처리가 시작되면 계정과 관련 파일, 삭제 대상 팀을 복구할 수 없습니다. / Once processing starts, your account, related files, and any team scheduled for deletion cannot be recovered. | 처리가 시작되면 계정과 관련 파일, 삭제 대상 팀을 복구할 수 없습니다. / Once processing starts, your account, related files, and any team scheduled for deletion cannot be recovered. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.final.message`<br>`iOS Settings/settings.accountDeletion.final.message` | 위의 모든 영향을 이해한 경우에만 탈퇴를 요청해 주세요. / Submit the deletion request only if you understand all effects above. | 삭제 요청은 즉시 적용되며 취소할 수 없습니다. / Your deletion request takes effect immediately and cannot be canceled. | 삭제 요청은 즉시 적용되며 취소할 수 없습니다. / Your deletion request takes effect immediately and cannot be canceled. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.loading`<br>`iOS Settings/settings.accountDeletion.loading` | 회원 탈퇴 영향을 확인하고 있습니다… / Loading the effects of account deletion… | 계정 정보를 불러오는 중… / Loading account information… | 계정 정보를 불러오는 중… / Loading account information… | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.name.message`<br>`iOS Settings/settings.accountDeletion.name.message` | 삭제할 계정을 확인하기 위해 아래 이름을 똑같이 입력해 주세요. / Type the name shown below exactly to confirm which account will be deleted. | 확인을 위해 아래 표시된 이름을 똑같이 입력해 주세요. / To confirm, enter your name exactly as shown below. | 확인을 위해 아래 표시된 이름을 똑같이 입력해 주세요. / To confirm, enter your name exactly as shown below. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.name.placeholder`<br>`iOS Settings/settings.accountDeletion.name.placeholder` | 계정 이름을 정확히 입력 / Enter the exact account name | 이름 입력 / Enter your name | 이름 입력 / Enter your name | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.name.title`<br>`iOS Settings/settings.accountDeletion.name.title` | 정확한 계정 이름 입력 / Enter your exact account name | 이름 확인 / Confirm your name | 이름 확인 / Confirm your name | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.reauth.complete`<br>`iOS Settings/settings.accountDeletion.reauth.complete` | 본인 확인이 완료되었습니다. 계속할 수 있습니다. / Identity verified. You can continue. | 본인 확인 완료 / Identity verified | 본인 확인 완료 / Identity verified | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.reauth.message`<br>`iOS Settings/settings.accountDeletion.reauth.message` | 현재 로그인 수단 중 하나로 다시 인증해 주세요. 인증 정보는 이 창의 메모리에만 잠시 유지됩니다. / Verify again with one of your current sign-in methods. The proof stays only in this window and expires shortly. | 계정을 보호하기 위해 계속하기 전에 본인 확인을 다시 진행해 주세요. / Verify your identity again to protect your account before continuing. | 계정을 보호하기 위해 계속하기 전에 본인 확인을 다시 진행해 주세요. / Verify your identity again to protect your account before continuing. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.reauth.passwordAction`<br>`iOS Settings/settings.accountDeletion.reauth.passwordAction` | 비밀번호로 확인 / Verify password | 비밀번호로 확인 / Verify with password | 비밀번호로 확인 / Verify with password | iOS en matches ko. |
| `member.accountDeletion.scope.access`<br>`iOS Settings/settings.accountDeletion.scope.access` | 요청이 접수되는 즉시 계정 접근과 모든 활성 세션이 종료됩니다. / Your account access and active sessions end as soon as the request is accepted. | 삭제를 요청하면 즉시 계정에 접근할 수 없게 됩니다. / You will lose access immediately after requesting deletion. | 삭제를 요청하면 즉시 계정에 접근할 수 없게 됩니다. / You will lose access immediately after requesting deletion. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.scope.async`<br>`iOS Settings/settings.accountDeletion.scope.async` | 일정, 할 일, 첨부파일과 저장 파일은 백그라운드에서 안전하게 삭제되며 시간이 걸릴 수 있습니다. / Schedules, to-dos, attachments, and stored files are removed safely in the background and may take some time. | 계정과 관련 파일은 비동기로 삭제되며 처리에 시간이 걸릴 수 있습니다. / Your account and related files will be deleted asynchronously. This may take some time. | 계정과 관련 파일은 비동기로 삭제되며 처리에 시간이 걸릴 수 있습니다. / Your account and related files will be deleted asynchronously. This may take some time. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.scope.auxiliary`<br>`iOS Settings/settings.accountDeletion.scope.auxiliary` | 다음 보조 계정도 함께 삭제됩니다 / These auxiliary accounts will also be deleted | 다음 연결 계정도 함께 삭제됩니다: / The following linked accounts will also be deleted: | 다음 보조 계정도 함께 삭제됩니다: / The following auxiliary accounts will also be deleted: | iOS sentence, but "보조 계정"/"auxiliary" kept: that is the term everywhere else and "연결" now means social sign-in |
| `member.accountDeletion.scope.message`<br>`iOS Settings/settings.accountDeletion.scope.message` | 계속하기 전에 즉시 적용되는 항목과 백그라운드 처리 항목을 확인해 주세요. / Review the immediate and background effects before continuing. | 계정을 삭제하면 어떻게 처리되는지 확인해 주세요. / Review what happens when your account is deleted. | 계정을 삭제하면 어떻게 처리되는지 확인해 주세요. / Review what happens when your account is deleted. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.scope.title`<br>`iOS Settings/settings.accountDeletion.scope.title` | 삭제 범위를 확인해 주세요 / Review what will be deleted | 계속하기 전에 / Before you continue | 계속하기 전에 / Before you continue | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.status.completedTitle`<br>`iOS Settings/settings.accountDeletion.completed.message` | 회원 탈퇴가 완료되었습니다 / Account deletion is complete | 계정 삭제가 완료되었습니다. / Account deletion is complete. | 계정 삭제가 완료되었습니다. / Account deletion is complete. | Follows the "계정 삭제" term above; period added. |
| `member.accountDeletion.team.memberOnly`<br>`iOS Settings/settings.accountDeletion.team.memberOnly` | 이 팀에서 회원님의 소속만 제거됩니다. / Only your membership in this team will be removed. | 이 팀에서 탈퇴하며 팀 자체는 유지됩니다. / You will leave this team. The team itself will remain. | 이 팀에서 탈퇴하며 팀 자체는 유지됩니다. / You will leave this team. The team itself will remain. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.team.select`<br>`iOS Settings/settings.accountDeletion.team.select` | 구성원 선택 / Select a member | 팀원 선택 / Select a member | 팀원 선택 / Select a member | "팀원" is the team-member term used elsewhere. |
| `member.accountDeletion.team.soloDelete`<br>`iOS Settings/settings.accountDeletion.team.soloDelete` | 현재 팀의 유일한 활성 구성원입니다. 계정과 함께 팀도 삭제됩니다. / You are the only active team member. The team will be deleted with your account. | 혼자 있는 팀이므로 팀과 팀 데이터도 함께 삭제됩니다. / Since you are the only team member, the team and its data will also be deleted. | 혼자 있는 팀이므로 팀과 팀 데이터도 함께 삭제됩니다. / Since you are the only team member, the team and its data will also be deleted. | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.team.successor`<br>`iOS Settings/settings.accountDeletion.team.successor` | 새 팀 관리자 / New team admin | 새 관리자 / New administrator | 새 관리자 / New administrator | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.team.title`<br>`iOS Settings/settings.accountDeletion.team.title` | 팀 영향을 확인해 주세요 / Review team effects | 팀 처리 / Team impact | 팀 처리 / Team impact | Same step on the same screen; iOS copy taken |
| `member.accountDeletion.team.transferRequired`<br>`iOS Settings/settings.accountDeletion.team.transferRequired` | 팀을 떠나기 전에 새 팀 관리자를 선택해 주세요. / Choose a member to become team admin before you leave. | 이 팀의 관리자입니다. 관리자 권한을 넘겨받을 팀원을 선택해 주세요. / You are this team's administrator. Choose a member to transfer administrator privileges to. | 이 팀의 관리자입니다. 관리자 권한을 넘겨받을 팀원을 선택해 주세요. / You are this team's administrator. Choose a member to transfer administrator privileges to. | Same step on the same screen; iOS copy taken |
| `member.auxiliary.description`<br>`iOS Settings/settings.auxiliary.description` | 자녀, 부업 등 별도 시간표 관리용 계정을 만들 수 있습니다.\n이 화면에서 바로 전환하여 사용할 수 있습니다. / Create an extra account for a child, side job, or any separate schedule.\nYou can switch to it directly from this screen. | 별도 시간표에 사용할 이름 전용 계정을 생성합니다. 최대 20자입니다. / Create a name-only account for a separate schedule. Up to 20 characters. | 별도 시간표에 사용할 이름 전용 계정을 생성합니다. 최대 20자입니다. / Create a name-only account for a separate schedule. Up to 20 characters. | Same step on the same screen; iOS copy taken |
| `member.manager.empty`<br>`iOS Settings/settings.manager.empty` | 등록된 관리자가 없습니다 / No managers assigned yet. | 지정된 관리자가 없습니다. / No managers assigned. | 지정된 관리자가 없습니다. / No managers assigned. | iOS default (period, "지정"). |
| `member.password.validation.currentRequired`<br>`iOS Settings/settings.password.currentRequired` | 현재 비밀번호를 입력해 주세요 / Enter your current password. | 현재 비밀번호를 입력해 주세요. / Enter your current password. | 현재 비밀번호를 입력해 주세요. / Enter your current password. | Web ko missing the period. |
| `member.password.validation.mismatch`<br>`iOS Settings/settings.password.mismatch` | 비밀번호가 일치하지 않습니다 / Passwords do not match. | 비밀번호가 일치하지 않습니다. / The passwords do not match. | 비밀번호가 일치하지 않습니다. / The passwords do not match. | Web ko missing the period. |
| `member.profile.nameChange.failed`<br>`iOS Settings/settings.name.failed` | 이름을 변경하지 못했습니다. 다시 시도해 주세요. / Could not change your name. Please try again. | 이름을 변경하지 못했습니다. 다시 시도해 주세요. / Could not change the name. Please try again. | 이름을 변경하지 못했습니다. 다시 시도해 주세요. / Couldn't change your name. Please try again. | "your name" is more specific. |
| `member.sessions.createdAt`<br>`iOS Settings/settings.sessions.created` | 최초 / Created | 생성 / Created | 생성 / Created | iOS ko matches "Created"; "최초" is unclear. |
| `member.sessions.current`<br>`iOS Settings/settings.sessions.current` | 현재 / Current | 현재 접속 / Current session | 현재 접속 / Current session | iOS default; more specific badge. |
| `member.sessions.signOutOthersButton`<br>`iOS Settings/settings.sessions.revokeOthers` | 전체 접속 종료 / Sign out other sessions | 전체 접속 종료 / Sign out all | 전체 접속 종료 / Sign out other sessions | Accurate: the current session stays; iOS "Sign out all" suggests otherwise. |
| `member.sessions.signOutOthersConfirm`<br>`iOS Settings/settings.sessions.revokeOthersMessage` | 현재 접속을 제외한 {count}개의 다른 기기에서 모두 로그아웃됩니다. / This signs out {count} other devices and keeps your current session. | 현재 접속을 제외한 {count}개의 다른 기기에서 모두 로그아웃됩니다. 계속할까요? / This will sign out {count} other devices while keeping your current session. Continue? | 현재 접속을 제외한 {count}개의 다른 기기에서 모두 로그아웃됩니다. / This signs out {count} other devices and keeps your current session. | The title already asks; iOS trailing "계속할까요?/Continue?" repeats it. |
| `member.sso.connect`<br>`iOS Settings/settings.social.connect` | 연동하기 / Connect | 연결 / Connect | 연결 / Connect | iOS default. Web uses "연동" across 33 strings vs iOS "연결" — decide the term once. |
| `member.sso.unlink.action`<br>`iOS Settings/settings.social.unlink` | 연동 해제 / Disconnect | 연결 해제 / Disconnect | 연결 해제 / Disconnect | Same term choice as above. |
| `member.theme.sectionTitle`<br>`iOS Settings/settings.theme` | 화면 테마 설정 / Theme | 테마 / Theme | 테마 / Theme | iOS default. |
| `member.visibility.modalHint`<br>`iOS Settings/settings.visibility.modalHint` | 선택시 변경 사항이 즉시 저장됩니다. / Changes are saved immediately when you select an option. | 선택 시 변경 사항이 즉시 저장됩니다. / Changes are saved immediately when selected. | 선택 시 변경 사항이 즉시 저장됩니다. / Changes are saved immediately when selected. | Spacing rule (web "선택시"). |
| `member.visibility.options.public.label`<br>`iOS Settings/settings.visibility.public` | 누구나 / Everyone | 전체 공개 / Everyone | 전체 공개 / Everyone | iOS "전체 공개" is the visibility term; "누구나" is web-only. |

### Calendar & duty (22)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `aiScheduleConsent.confirmTitle`<br>`apiErrors.aiScheduleConsent.confirmTitle`<br>`iOS Settings/settings.aiConsent.confirmTitle` | AI 시간 자동 인식을 켤까요? / Turn on automatic AI time recognition? | AI 시간 자동 인식에 동의할까요? / Enable AI time recognition? | AI 시간 자동 인식에 동의할까요? / Agree to AI time recognition? | iOS ko (it asks for consent); en rewritten to match ko — both current en ("Turn on…"/"Enable…") ask a different question. |
| `aiScheduleConsent.consentAcknowledgement`<br>`apiErrors.aiScheduleConsent.consentAcknowledgement`<br>`iOS Settings/settings.aiConsent.confirmAcknowledgement` | 위 약관과 데이터 전송 내용을 확인했고 동의합니다. / I have reviewed and agree to the policy and data transfer details above. | 위 약관을 확인했고 동의합니다 / I have reviewed and agree to the terms above | 위 약관과 데이터 전송 내용을 확인했고 동의합니다. / I have reviewed and agree to the policy and data transfer details above. | Web is more specific (mentions the data transfer shown on both). |
| `aiScheduleConsent.consentAction`<br>`apiErrors.aiScheduleConsent.consentAction`<br>`iOS Settings/settings.aiConsent.confirmEnable` | 동의하고 켜기 / Agree and turn on | 동의하고 켜기 / Agree and enable | 동의하고 켜기 / Agree and turn on | Web en matches ko "켜기" literally; iOS "enable" is fine too — low stakes. |
| `aiScheduleConsent.renewalRequired`<br>`apiErrors.aiScheduleConsent.renewalRequired`<br>`iOS Settings/settings.aiConsent.renewalRequired` | 정책이 변경되어 다시 동의해야 합니다. / The policy changed and requires renewed consent. | 정책이 변경되어 자동 인식 전에 다시 동의해야 합니다. / The policy changed. Consent is required again before automatic recognition. | 정책이 변경되어 자동 인식 전에 다시 동의해야 합니다. / The policy changed. Consent is required again before automatic recognition. | iOS default; more specific. |
| `aiScheduleConsent.schedule.consentAndParse`<br>`apiErrors.aiScheduleConsent.schedule.consentAndParse`<br>`iOS Calendar/calendar.aiConsent.prompt.agree` | 동의하고 자동 인식 / Consent and recognize automatically | 동의하고 자동 인식 / Agree and recognize | 동의하고 자동 인식 / Agree and recognize | iOS default; "Consent and recognize automatically" is long for a button. |
| `aiScheduleConsent.schedule.promptTitle`<br>`apiErrors.aiScheduleConsent.schedule.promptTitle`<br>`iOS Calendar/calendar.aiConsent.prompt.title` | 시간을 자동으로 인식할까요? / Recognize the time automatically? | AI로 일정 시간을 인식할까요? / Recognize a time with AI? | AI로 일정 시간을 인식할까요? / Recognize the time with AI? | iOS ko (names AI); en "the time" from web reads better than "a time". |
| `aiScheduleConsent.schedule.saveWithoutAi`<br>`apiErrors.aiScheduleConsent.schedule.saveWithoutAi`<br>`iOS Calendar/calendar.aiConsent.prompt.decline` | AI 없이 저장 / Save without AI | 동의하지 않고 그대로 저장 / Save without AI | AI 없이 저장 / Save without AI | Web ko matches the shared en and fits a button; iOS "동의하지 않고 그대로 저장" is long. |
| `aiScheduleConsent.toggleLabel`<br>`apiErrors.aiScheduleConsent.toggleLabel`<br>`iOS Settings/settings.aiConsent.toggle` | AI로 일정 시간 자동 인식 / Recognize schedule times with AI | 일정 시간 자동 인식 / Recognize times automatically | AI로 일정 시간 자동 인식 / Recognize schedule times with AI | Web names AI in a consent toggle, more accurate. |
| `aiScheduleConsent.viewPolicy`<br>`apiErrors.aiScheduleConsent.viewPolicy`<br>`iOS Settings/settings.aiConsent.policy` | 상세 정책 보기 / View detailed policy | AI 시간 인식 정책 자세히 보기 / AI time recognition policy | AI 시간 인식 정책 자세히 보기 / View AI time recognition policy | iOS ko; iOS en lacks the verb ("AI time recognition policy" for a link/button). |
| `common.calendar.pickerTitle`<br>`iOS Calendar/calendar.month.choose`<br>`iOS Guest/guest.calendar.month.choose` | 연월 선택 / Select month | 연월 선택 / Choose month | 연월 선택 / Choose month | iOS default. |
| `duty.ddayList.title`<br>`iOS Calendar/calendar.dday.title`<br>`iOS Guest/guest.calendar.dday.title` | D-Day / D-Day | D-Day / D-Days | D-Day / D-Days | iOS default; it is a list title. |
| `duty.schedule.placeholders.title`<br>`team.view.schedule.modal.contentPlaceholder`<br>`iOS Team/team.view.schedule.form.contentPlaceholder`<br>`iOS Team/team.view.schedule.modal.contentPlaceholder`<br>`iOS Calendar/calendar.schedule.content.placeholder` | 일정 제목을 입력하세요 / Enter a schedule title | 일정 제목을 입력하세요 / Enter a schedule title<br>일정 제목을 입력하세요 / Schedule title | 일정 제목을 입력하세요 / Enter a schedule title | Matches iOS Team/team.view.schedule.form.contentPlaceholder; iOS Calendar "Schedule title" is the outlier. |
| `duty.search.summary`<br>`iOS Calendar/calendar.search.summary` | "{query}" 검색 결과 {count}건 / Results for "{query}" ({count}) | "{arg1}" 검색 결과 {arg2}건 / "{arg1}" · {arg2} results | "{query}" 검색 결과 {count}건 / Results for "{query}" ({count}) | iOS "… · %lld results" reads "1 results"; the web form has no plural problem. |
| `duty.typesBar.compare`<br>`iOS Calendar/calendar.compare` | 함께 보기 / Compare duties | 근무 함께 보기 / Compare duties | 근무 함께 보기 / Compare duties | iOS ko matches "Compare duties". |
| `duty.typesBar.exitEditMode`<br>`iOS Calendar/calendar.duty.quick.exit` | 편집 모드 종료 / Exit edit mode | 편집 종료 / Exit edit mode | 편집 종료 / Exit edit mode | iOS default. |
| `duty.view.goToTeam`<br>`iOS Calendar/calendar.duty.noTeam.openTeam` | 팀 메뉴로 이동 / Go to team menu | 팀 메뉴로 이동 / Go to Team | 팀 메뉴로 이동 / Go to Team | iOS default; Team is a top-level section on both. |
| `duty.view.loading`<br>`iOS Calendar/calendar.loading`<br>`iOS Guest/guest.calendar.loading` | 시간표를 불러오는 중… / Loading calendar… | 캘린더를 불러오는 중 / Loading calendar | 캘린더를 불러오는 중… / Loading calendar… | iOS wording; web ellipsis (consistent with other loading strings). |
| `friendSearchModal.noTeam`<br>`iOS Calendar/calendar.compare.noTeam` | 소속 없음 / No team | 소속 팀 없음 / No team | 소속 팀 없음 / No team | iOS default; clearer than "소속 없음". |
| `report.block.message`<br>`iOS Calendar/calendar.block.confirm.message` | 차단하면 친구 관계가 해제되고 서로의 달력·검색·요청·알림이 차단됩니다. 같은 팀 근무표는 계속 표시됩니다. / Blocking removes the friendship and hides both calendars, search results, requests and notifications from each other. Team duty rosters stay visible. | 차단하면 친구 관계가 해제되고 서로의 달력·검색·요청·알림이 차단됩니다. 같은 팀 근무표는 계속 표시됩니다. / Blocking removes the friendship and blocks each other's calendar, search, requests and notifications. Duty rosters for the same team stay visible. | 차단하면 친구 관계가 해제되고 서로의 달력·검색·요청·알림이 차단됩니다. 같은 팀 근무표는 계속 표시됩니다. / Blocking removes the friendship and hides both calendars, search results, requests and notifications from each other. Team duty rosters stay visible. | Same ko; web en reads naturally ("blocks each other's calendar, search" is awkward). |
| `iOS Social/social.confirm.block.message` | — | 차단하면 {arg1}님과의 친구 관계가 해제되고 서로의 달력·검색·요청·알림이 차단됩니다. 같은 팀 근무표는 계속 표시됩니다. / Blocking {arg1} removes your friend connection and blocks each other's calendar, search, requests and notifications. Duty schedules for the same team stay visible. | 차단하면 {arg1}님과의 친구 관계가 해제되고 서로의 달력·검색·요청·알림이 차단됩니다. 같은 팀 근무표는 계속 표시됩니다. / Blocking {arg1} removes the friendship and hides both calendars, search results, requests and notifications from each other. Team duty rosters stay visible. | wording aligned with report.block.message; kept separate because iOS passes the friend name |
| `team.batchUpload.failed`<br>`iOS Team/team.batchUpload.failed`<br>`iOS Calendar/calendar.duty.excel.failed` | 근무표 업로드에 실패했습니다. / Failed to upload the duty roster. | 근무표 업로드에 실패했습니다. / Failed to upload the duty roster.<br>근무표 업로드에 실패했습니다. / Failed to upload the duty file. | 근무표 업로드에 실패했습니다. / Couldn't upload the duty roster. | Web (and iOS Team table) say "duty roster", more accurate than "duty file". |
| `team.batchUpload.title`<br>`team.manage.fields.dutyUpload`<br>`iOS Team/team.batchUpload.title`<br>`iOS Team/team.manage.fields.dutyUpload`<br>`iOS Calendar/calendar.duty.excel.title` | 근무표 업로드 / Duty roster upload | 근무표 업로드 / Duty roster upload<br>근무표 업로드 / Roster upload | 근무표 업로드 / Duty roster upload | Matches iOS Team/team.batchUpload.title ("Duty roster upload"); "Roster upload" is the odd one out. |

### Duty pattern (4)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `member.dutyPattern.messages.deleteConfirm`<br>`iOS Settings/settings.pattern.deleteConfirm` | 패턴을 해제하면 오늘 이후의 수동 입력을 포함한 모든 근무가 삭제됩니다. / Disabling the pattern deletes every duty from today onward, including manual entries. | 패턴을 해제하면 오늘 이후의 수동 입력을 포함한 모든 근무가 삭제됩니다. 계속할까요? / Disabling the pattern deletes every duty from today onward, including manual entries. Continue? | 패턴을 해제하면 오늘 이후의 수동 입력을 포함한 모든 근무가 삭제됩니다. / Disabling the pattern deletes every duty from today onward, including manual entries. | Same as above. |
| `member.dutyPattern.messages.saveConfirm`<br>`iOS Settings/settings.pattern.saveConfirm` | 패턴을 저장하면 오늘 이후의 수동 입력을 포함한 모든 근무가 삭제되고 새 요일 규칙으로 다시 등록됩니다. / Saving deletes every duty from today onward, including manual entries, and recreates them from the new weekday rules. | 패턴을 저장하면 오늘 이후의 수동 입력을 포함한 모든 근무가 삭제되고 새 요일 규칙으로 다시 등록됩니다. 계속할까요? / Saving deletes every duty from today onward, including manual entries, and recreates them from the new weekday rules. Continue? | 패턴을 저장하면 오늘 이후의 수동 입력을 포함한 모든 근무가 삭제되고 새 요일 규칙으로 다시 등록됩니다. / Saving deletes every duty from today onward, including manual entries, and recreates them from the new weekday rules. | Both dialogs already ask the question in the title ("근무 패턴을 저장할까요?"); iOS trailing "계속할까요?/Continue?" repeats it. |
| `member.dutyPattern.summary.holidayOffBadge`<br>`iOS Calendar/calendar.pattern.holidayOff` | 공휴일 휴무 / Holidays off | 공휴일 휴무 / Off on holidays | 공휴일 휴무 / Off on holidays | iOS default. |
| `member.dutyPattern.summary.setupDescription`<br>`iOS Settings/settings.pattern.createDescription` | 반복되는 근무 요일을 등록하면 달력이 자동으로 채워집니다. / Register your recurring workdays and the calendar fills in automatically. | 반복되는 근무 요일을 등록하면 달력이 자동으로 채워집니다. / Register recurring workdays to fill the calendar automatically. | 반복되는 근무 요일을 등록하면 달력이 자동으로 채워집니다. / Register recurring workdays to fill the calendar automatically. | iOS default. |

### To-do (14)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `duty.todo.actions.add`<br>`iOS Todo/todo.action.add`<br>`iOS Todo/todo.form.createTitle` | 할 일 추가 / Add to-do | 할 일 추가 / Add Todo | 할 일 추가 / Add to-do | To-do rule, sentence case. |
| `duty.todo.labels.loadingAttachments`<br>`iOS Attachments/attachment.loading` | 첨부파일을 불러오는 중… / Loading attachments… | 첨부파일을 불러오는 중 / Loading attachments | 첨부파일을 불러오는 중… / Loading attachments… | Same text; web has the ellipsis. |
| `duty.todo.labels.taggedFriends`<br>`iOS Todo/todo.field.tags` | 태그된 친구 / Tagged friends | 친구 태그 / Tagged friends | 태그된 친구 / Tagged friends | Web ko matches the shared en "Tagged friends"; iOS "친구 태그" means "friend tags". |
| `duty.todo.messages.deleteFailed`<br>`iOS Todo/todo.error.delete` | 할 일 삭제에 실패했습니다. / Failed to delete the to-do. | 할 일을 삭제하지 못했습니다. / Failed to delete the Todo. | 할 일을 삭제하지 못했습니다. / Couldn't delete the to-do. | iOS ko, web en (To-do rule). |
| `duty.todo.messages.updateFailed`<br>`iOS Todo/todo.error.update` | 할 일 수정에 실패했습니다. / Failed to update the to-do. | 할 일을 수정하지 못했습니다. / Failed to update the Todo. | 할 일을 수정하지 못했습니다. / Couldn't update the to-do. | iOS ko, web en (To-do rule). |
| `header.menu.todo`<br>`footer.todo`<br>`iOS Localizable/tab.todo` | 할 일 / To-do | 할 일 / Todo | 할 일 / To-do | To-do rule. |
| `todoBoard.actions.clearCompleted`<br>`iOS Todo/todo.action.clearCompleted` | 완료 항목 정리 / Clear completed | 완료항목 정리 / Clear completed | 완료 항목 정리 / Clear completed | Spacing (iOS "완료항목"). |
| `todoBoard.messages.changeStatusFailed`<br>`iOS Todo/todo.error.status` | 상태 변경에 실패했습니다. / Failed to change the status. | 상태를 변경하지 못했습니다. / Failed to change the status. | 상태를 변경하지 못했습니다. / Couldn't change the status. | iOS ko. |
| `todoBoard.messages.deleteCompletedConfirm`<br>`iOS Todo/todo.confirm.clearCompletedMessage` | 내가 만든 항목은 삭제되고, 태그된 항목은 내 보드에서만 제거됩니다. / Items you created will be deleted. Tagged items will only be removed from your board. | 내가 만든 항목은 삭제되고, 태그된 항목은 내 보드에서만 제거됩니다. / Tasks you created will be deleted, and tagged tasks will be removed from your board only. | 내가 만든 항목은 삭제되고, 태그된 항목은 내 보드에서만 제거됩니다. / Items you created will be deleted. Tagged items will only be removed from your board. | Web en: "items" matches ko 항목. |
| `todoBoard.messages.deleteCompletedFailed`<br>`iOS Todo/todo.error.clearCompleted` | 완료된 할 일 정리에 실패했습니다. / Failed to clear completed tasks. | 완료 항목을 정리하지 못했습니다. / Failed to clear completed tasks. | 완료 항목을 정리하지 못했습니다. / Couldn't clear completed items. | iOS ko (matches the action label). |
| `todoBoard.messages.deleteCompletedTitle`<br>`iOS Todo/todo.confirm.clearCompletedTitle` | 완료 항목을 정리할까요? / Clear completed items? | 완료 항목을 정리할까요? / Clear completed tasks? | 완료 항목을 정리할까요? / Clear completed items? | Web en: "items" matches ko 완료 항목, which covers tagged cards too. |
| `todoBoard.messages.deleteTitle`<br>`duty.todo.messages.deleteTitle`<br>`iOS Todo/todo.confirm.deleteTitle` | 할 일을 삭제할까요? / Delete this to-do?<br>할 일을 삭제할까요? / Delete to-do? | 할 일을 삭제할까요? / Delete Todo? | 할 일을 삭제할까요? / Delete this to-do? | To-do rule; also unifies the two web variants ("Delete to-do?"). |
| `todoBoard.status.todo`<br>`todoBoard.statusShort.todo`<br>`duty.todo.status.todo`<br>`iOS Todo/todo.status.todo`<br>`iOS Todo/todo.statusShort.todo` | 할 일 / To-do | 할 일 / To do | 할 일 / To-do | To-do rule (iOS "To do"). |
| `todoBoard.statusShort.inProgress`<br>`iOS Todo/todo.statusShort.inProgress` | 진행 중 / Doing | 진행 중 / In progress | 진행 중 / In progress | iOS default; "Doing" is only on the web short label. |

### Team (18)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `common.unsavedChanges.message`<br>`iOS Calendar/calendar.discard.message`<br>`iOS Todo/todo.confirm.discardMessage`<br>`iOS Team/team.modal.discard.message` | 저장하지 않은 변경 사항이 사라집니다. / Your unsaved changes will be lost. | 저장하지 않은 변경 사항이 사라집니다. / Your unsaved changes will be lost.<br>저장하지 않은 변경 사항은 사라집니다. / Your unsaved changes will be lost. | 저장하지 않은 변경 사항이 사라집니다. / Your unsaved changes will be lost. | Matches iOS Calendar/calendar.discard.message; the Team table is the outlier. |
| `team.manage.actions.addMember`<br>`iOS Team/team.manage.actions.addMember` | 팀원 추가 / Add member | 멤버 추가 / Add member | 팀원 추가 / Add member | "팀원" is the term used elsewhere on both; "멤버" appears only here. |
| `team.manage.labels.notAvailable`<br>`iOS Team/team.manage.labels.notAvailable` | N/A / N/A | 해당 없음 / N/A | 해당 없음 / N/A | Korean UI should not show "N/A". |
| `team.manage.messages.changeAdminSuccess`<br>`iOS Team/team.manage.messages.changeAdminSuccess` | {name} 님이 대표로 변경되었습니다. / {name} is now the team lead. | {arg1} 님이 팀 대표로 변경되었습니다. / {arg1} is now the team lead. | {name}님이 팀 대표로 변경되었습니다. / {name} is now the team lead. | iOS ko says "팀 대표" like the confirm. |
| `team.manage.messages.unassignManagerFailed`<br>`iOS Team/team.manage.messages.unassignManagerFailed` | 매니저 권한 해제에 실패했습니다. / Failed to remove manager permissions. | 매니저 권한 해제에 실패했습니다. / Couldn't remove manager permissions. | 매니저 권한 해제에 실패했습니다. / Couldn't remove manager permissions. | iOS already follows the Couldn't rule. |
| `team.view.actions.deleteSchedule`<br>`iOS Team/team.view.actions.deleteSchedule` | 삭제 / Delete schedule | 일정 삭제 / Delete schedule | 일정 삭제 / Delete schedule | iOS ko matches en. |
| `team.view.actions.editSchedule`<br>`iOS Team/team.view.actions.editSchedule` | 수정 / Edit schedule | 일정 수정 / Edit schedule | 일정 수정 / Edit schedule | iOS ko matches en. |
| `team.view.createTeam.checkButton`<br>`iOS Team/team.create.checkName` | 중복 확인 / Check name | 중복 확인 / Check availability | 중복 확인 / Check availability | iOS en describes the duplicate check. |
| `team.view.createTeam.descriptionLabel`<br>`iOS Team/team.create.description` | 팀 설명 (선택) / Team description (optional) | 팀 설명(선택) / Description (optional) | 팀 설명(선택) / Team description (optional) | iOS ko spacing (like 제목(필수)); web en more specific. |
| `team.view.createTeam.nameCheck.tooLong`<br>`iOS Team/team.create.nameTooLong` | 팀 이름은 20자 이하여야 합니다. / Team names must be 20 characters or fewer. | 팀 이름은 20자 이하여야 합니다. / Team names can be at most 20 characters. | 팀 이름은 20자 이하여야 합니다. / Team names can be at most 20 characters. | iOS default. |
| `team.view.createTeam.namePlaceholder`<br>`iOS Team/team.create.namePlaceholder` | 팀 이름 입력 / Enter a team name | 팀 이름을 입력하세요 / Enter a team name | 팀 이름을 입력하세요 / Enter a team name | iOS default. |
| `team.view.emptyDescription`<br>`iOS Team/team.view.emptyDescription` | 팀 관리자에게 회원 추가를 요청하거나 새 팀을 만들어보세요. / Ask a team manager to add you, or create a new team. | 팀 관리자에게 회원 추가를 요청하거나 새 팀을 만들어보세요. / Ask a team manager to add you or create a new team. | 팀 관리자에게 회원 추가를 요청하거나 새 팀을 만들어 보세요. / Ask a team manager to add you or create a new team. | iOS default (only a comma differs). |
| `team.view.schedule.createdBy` | 작성: / by: | — | 작성: / Created by: | iOS wording ("Created by"); kept separate because the web renders the name after the label |
| `team.view.schedule.modal.contentLabel`<br>`iOS Team/team.view.schedule.modal.contentLabel` | 제목 / Title | 제목(필수) / Title (required) | 제목(필수) / Title (required) | iOS default; more specific. |
| `team.view.schedule.modal.descriptionLabel`<br>`iOS Team/team.view.schedule.modal.descriptionLabel` | 상세 / Details | 상세(선택) / Details (optional) | 상세(선택) / Details (optional) | iOS default; more specific. |
| `team.view.schedule.modal.endDate`<br>`iOS Team/team.view.schedule.modal.endDate` | 종료 / End | 종료일 / End date | 종료일 / End date | iOS default; more specific. |
| `team.view.schedule.modal.startDate`<br>`iOS Team/team.view.schedule.modal.startDate` | 시작 / Start | 시작일 / Start date | 시작일 / Start date | iOS default; more specific. |
| `team.view.schedule.saveSuccess`<br>`duty.schedule.messages.created`<br>`iOS Team/team.view.schedule.saveSuccess` | 일정이 등록되었습니다. / The schedule has been added.<br>일정이 저장되었습니다. / The schedule has been saved. | 일정이 저장되었습니다. / The schedule has been saved. | 일정이 저장되었습니다. / The schedule has been saved. | "저장" covers both create and edit. |

### Home & friends (13)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `dashboard.actions.addFriend`<br>`iOS Social/social.action.addFriend` | 친구 추가하기 / Add friend | 친구 추가 / Add friend | 친구 추가 / Add friend | iOS default. |
| `dashboard.labels.noSchedules`<br>`iOS Home/home.noSchedules` | 오늘의 일정이 없습니다. / No schedules for today. | 오늘 일정이 없습니다. / No schedules for today. | 오늘 일정이 없습니다. / No schedules for today. | iOS default. |
| `dashboard.messages.friendRequestFailed`<br>`friends.messages.friendRequestFailed`<br>`iOS Social/social.error.sendFriend` | 친구 요청을 보내는데 실패했습니다. / Failed to send the friend request. | 친구 요청 전송에 실패했습니다. / Failed to send the friend request. | 친구 요청을 보내지 못했습니다. / Couldn't send the friend request. | Both ko use "~에/는데 실패했습니다"; "보내지 못했습니다" matches the other iOS error copy. |
| `dashboard.messages.loadFriendsFailed`<br>`friends.messages.loadFailed`<br>`iOS Home/home.error.friends`<br>`iOS Social/social.error.load` | 친구 정보를 불러오는데 실패했습니다. / Failed to load friends. | 친구 정보를 불러오지 못했습니다. / Failed to load friends. | 친구 정보를 불러오지 못했습니다. / Couldn't load friends. | iOS ko; web "불러오는데" is also misspaced (불러오는 데). |
| `dashboard.messages.loadMyFailed`<br>`iOS Home/home.error.my` | 대시보드 정보를 불러오는데 실패했습니다. / Failed to load the dashboard. | 대시보드 정보를 불러오지 못했습니다. / Failed to load the dashboard. | 대시보드 정보를 불러오지 못했습니다. / Couldn't load the dashboard. | iOS ko. |
| `friends.actions.approve`<br>`iOS Social/social.action.accept` | 승인 / Approve | 승인 / Accept | 승인 / Accept | iOS default; "accept a friend request" matches notification copy ("accepted your friend request"). |
| `friends.block.blockedAt`<br>`iOS Social/social.blocked.since` | {date} 차단 / Blocked on {date} | {arg1} 차단 / Blocked {arg1} | {date} 차단 / Blocked on {date} | Web en is grammatical with a date. |
| `friends.help.title`<br>`iOS Social/social.help.title` | 친구 순서 바꾸기 / Reorder friends | 친구 순서 변경하기 / Changing the friend order | 친구 순서 바꾸기 / Reorder friends | Web copy: matches the help button "How to reorder friends" and the reorder terminology the web test pins. |
| `friends.messages.acceptFailed`<br>`iOS Social/social.error.accept` | 친구 요청 수락에 실패했습니다. / Failed to accept the friend request. | 요청 수락에 실패했습니다. / Failed to accept the request. | 요청 수락에 실패했습니다. / Couldn't accept the request. | Web names the friend request; iOS Social also handles family requests? — check: if the iOS error is shared by friend and family requests keep iOS "요청". |
| `friends.messages.rejectFailed`<br>`iOS Social/social.error.reject` | 친구 요청 거절에 실패했습니다. / Failed to reject the friend request. | 요청 거절에 실패했습니다. / Failed to reject the request. | 요청 거절에 실패했습니다. / Couldn't reject the request. | Same as above. |
| `friends.messages.removeFamilyFailed`<br>`iOS Social/social.error.removeFamily` | 가족에서 제외하는데 실패했습니다. / Failed to remove the family connection. | 가족에서 제외하지 못했습니다. / Failed to remove the family connection. | 가족에서 제외하지 못했습니다. / Couldn't remove the family connection. | iOS ko. |
| `friends.sections.list`<br>`iOS Social/social.section.friends` | 친구 목록 / Friends list | 친구 목록 / Friends | 친구 목록 / Friends list | Web en: matches ko 친구 목록 and stays distinct from the dashboard section "Friends". |
| `header.menu.friends`<br>`iOS Social/social.title` | 친구 관리 / Friends | 친구 관리 / Manage friends | 친구 관리 / Manage friends | iOS en matches ko "친구 관리". |

### Notifications (17)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `notifications.changes.empty`<br>`iOS Notifications/notifications.changes.empty` | (비어 있음) / (empty) | 없음 / Empty | (비어 있음) / (empty) | Shown as a value in "before → after"; the parenthesised form cannot be mistaken for literal text "없음". |
| `notifications.changes.heading`<br>`iOS Notifications/notifications.changes.heading` | {actorName}님이 일정을 수정했습니다. / {actorName} updated a schedule. | {arg1}님이 일정을 수정했습니다. / {arg1} updated the schedule. | {actorName}님이 일정을 수정했습니다. / {actorName} updated the schedule. | iOS default; "the" fits a detail heading about one schedule. |
| `notifications.changes.headingWithTitle`<br>`iOS Notifications/notifications.changes.titledHeading` | {actorName}님이 ‘{scheduleTitle}’ 일정을 수정했습니다. / {actorName} updated “{scheduleTitle}”. | {arg1}님이 "{arg2}" 일정을 수정했습니다. / {arg1} updated the "{arg2}" schedule. | {actorName}님이 "{scheduleTitle}" 일정을 수정했습니다. / {actorName} updated the "{scheduleTitle}" schedule. | Straight quotes; web uses curly ‘’ / “”. |
| `notifications.changes.inlineText`<br>`iOS Notifications/notifications.changes.inlineClause` | ‘{before}’ → ‘{after}’ / “{before}” → “{after}” | "{arg1}" → "{arg2}" / "{arg1}" → "{arg2}" | "{before}" → "{after}" / "{before}" → "{after}" | Straight quotes; web uses curly quotes in both languages. |
| `notifications.dropdown.viewAll`<br>`iOS Notifications/notifications.dropdown.viewAll` | 더보기 / View all | 전체보기 / View all | 전체보기 / View all | iOS ko matches the shared en "View all"; web "더보기" reads as "More". |
| `notifications.items.inquiryAnswered.v1`<br>`iOS Localizable/notifications.items.inquiryAnswered`<br>`iOS Notifications/notifications.items.inquiryAnswered` | 문의 [{subject}]에 답변이 등록되었습니다. / Your inquiry [{subject}] has been answered. | 문의 "{arg1}"에 답변이 등록되었습니다. / Your inquiry "{arg1}" has been answered. | 문의 "{subject}"에 답변이 등록되었습니다. / Your inquiry "{subject}" has been answered. | Quote rule. |
| `notifications.items.scheduleTagged.v1`<br>`iOS Localizable/notifications.items.scheduleTagged`<br>`iOS Notifications/notifications.items.scheduleTagged` | {actorName}님의 [{scheduleTitle}] 일정에 태그되었습니다. / {actorName} tagged you in [{scheduleTitle}]. | {arg1}님의 "{arg2}" 일정에 태그되었습니다. / {arg1} tagged you in "{arg2}". | {actorName}님의 "{scheduleTitle}" 일정에 태그되었습니다. / {actorName} tagged you in "{scheduleTitle}". | Straight double quotes per the quote rule; web uses [brackets]. |
| `notifications.items.scheduleTaggedFallback.v1`<br>`iOS Localizable/notifications.items.scheduleTaggedFallback`<br>`iOS Notifications/notifications.items.scheduleTaggedFallback` | [{scheduleTitle}] 일정에 태그되었습니다. / You were tagged in [{scheduleTitle}]. | "{arg1}" 일정에 태그되었습니다. / You were tagged in "{arg1}". | "{scheduleTitle}" 일정에 태그되었습니다. / You were tagged in "{scheduleTitle}". | Quote rule. |
| `notifications.items.todoStatusDone.v1`<br>`iOS Localizable/notifications.items.todoStatusDone`<br>`iOS Notifications/notifications.items.todoStatusDone` | {actorName}님이 [{todoTitle}] TODO를 완료 처리했습니다. / {actorName} marked TODO [{todoTitle}] as done. | {arg1}님이 "{arg2}" TODO를 완료 처리했습니다. / {arg1} marked TODO "{arg2}" as done. | {actorName}님이 "{todoTitle}" TODO를 완료 처리했습니다. / {actorName} marked the to-do "{todoTitle}" as done. | Quote rule. |
| `notifications.items.todoStatusDoneFallback.v1`<br>`iOS Localizable/notifications.items.todoStatusDoneFallback`<br>`iOS Notifications/notifications.items.todoStatusDoneFallback` | [{todoTitle}] TODO가 완료 처리되었습니다. / TODO [{todoTitle}] was marked as done. | "{arg1}" TODO가 완료 처리되었습니다. / TODO "{arg1}" was marked as done. | "{todoTitle}" TODO가 완료 처리되었습니다. / The to-do "{todoTitle}" was marked as done. | Quote rule. |
| `notifications.items.todoStatusInProgress.v1`<br>`iOS Localizable/notifications.items.todoStatusInProgress`<br>`iOS Notifications/notifications.items.todoStatusInProgress` | {actorName}님이 [{todoTitle}] TODO를 진행 중으로 변경했습니다. / {actorName} moved TODO [{todoTitle}] to In progress. | {arg1}님이 "{arg2}" TODO를 진행 중으로 변경했습니다. / {arg1} moved TODO "{arg2}" to In progress. | {actorName}님이 "{todoTitle}" TODO를 진행 중으로 변경했습니다. / {actorName} moved the to-do "{todoTitle}" to In progress. | Quote rule. |
| `notifications.items.todoStatusInProgressFallback.v1`<br>`iOS Localizable/notifications.items.todoStatusInProgressFallback`<br>`iOS Notifications/notifications.items.todoStatusInProgressFallback` | [{todoTitle}] TODO가 진행 중으로 변경되었습니다. / TODO [{todoTitle}] was moved to In progress. | "{arg1}" TODO가 진행 중으로 변경되었습니다. / TODO "{arg1}" was moved to In progress. | "{todoTitle}" TODO가 진행 중으로 변경되었습니다. / The to-do "{todoTitle}" was moved to In progress. | Quote rule. |
| `notifications.items.todoStatusTodo.v1`<br>`iOS Localizable/notifications.items.todoStatusTodo`<br>`iOS Notifications/notifications.items.todoStatusTodo` | {actorName}님이 [{todoTitle}] TODO를 할 일로 변경했습니다. / {actorName} moved TODO [{todoTitle}] to To-do. | {arg1}님이 "{arg2}" TODO를 할 일로 변경했습니다. / {arg1} moved TODO "{arg2}" to To-do. | {actorName}님이 "{todoTitle}" TODO를 할 일로 변경했습니다. / {actorName} moved the to-do "{todoTitle}" to To-do. | Quote rule. |
| `notifications.items.todoStatusTodoFallback.v1`<br>`iOS Localizable/notifications.items.todoStatusTodoFallback`<br>`iOS Notifications/notifications.items.todoStatusTodoFallback` | [{todoTitle}] TODO가 할 일로 변경되었습니다. / TODO [{todoTitle}] was moved to To-do. | "{arg1}" TODO가 할 일로 변경되었습니다. / TODO "{arg1}" was moved to To-do. | "{todoTitle}" TODO가 할 일로 변경되었습니다. / The to-do "{todoTitle}" was moved to To-do. | Quote rule. |
| `notifications.items.todoTagged.v1`<br>`iOS Localizable/notifications.items.todoTagged`<br>`iOS Notifications/notifications.items.todoTagged` | {actorName}님의 [{todoTitle}] TODO에 태그되었습니다. / {actorName} tagged you in TODO [{todoTitle}]. | {arg1}님의 "{arg2}" TODO에 태그되었습니다. / {arg1} tagged you in TODO "{arg2}". | {actorName}님의 "{todoTitle}" TODO에 태그되었습니다. / {actorName} tagged you in the to-do "{todoTitle}". | Quote rule. "TODO" handled in en-rewrites; ko "TODO" left as is (see style section). |
| `notifications.items.todoTaggedFallback.v1`<br>`iOS Localizable/notifications.items.todoTaggedFallback`<br>`iOS Notifications/notifications.items.todoTaggedFallback` | [{todoTitle}] TODO에 태그되었습니다. / You were tagged in TODO [{todoTitle}]. | "{arg1}" TODO에 태그되었습니다. / You were tagged in TODO "{arg1}". | "{todoTitle}" TODO에 태그되었습니다. / You were tagged in the to-do "{todoTitle}". | Quote rule. |
| `iOS Notifications/notifications.items.scheduleUpdated` | — | {arg1}님이 일정을 수정했습니다 / {arg1} updated a schedule | {arg1}님이 일정을 수정했습니다. / {arg1} updated a schedule. | final period added; kept separate from the web line that names the changed fields |

### Report & support (26)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `apiErrors.report.cancel.notOpen`<br>`iOS Support/support.reports.cancel.error.notOpen` | 이미 처리되었거나 취소된 신고입니다. / This report has already been handled or withdrawn. | 이미 처리되었거나 철회된 신고입니다. / This report has already been handled or withdrawn. | 이미 처리되었거나 철회된 신고입니다. / This report has already been handled or withdrawn. | iOS "철회" matches en "withdrawn" and the rest of the report copy. |
| `member.accountDeletion.completion.contactSupport`<br>`member.accountDeletion.status.support`<br>`iOS Settings/settings.accountDeletion.accepted.support` | 고객지원 문의 / Contact support | 문의하기 / Contact support | 문의하기 / Contact support | iOS default. |
| `report.messages.submitted`<br>`iOS Report/report.success.message` | 신고가 접수되었습니다. 24시간 이내에 확인합니다. / Your report was received. We will review it within 24 hours. | 신고가 접수되었습니다. 24시간 이내에 확인합니다. / Your report has been received. We will review it within 24 hours. | 신고가 접수되었습니다. 24시간 이내에 확인합니다. / Your report has been received. We will review it within 24 hours. | iOS default. |
| `report.modal.submit`<br>`iOS Report/report.action.submit` | 신고하기 / Submit report | 신고 접수 / Submit report | 신고 접수 / Submit report | iOS ko matches "Submit report". |
| `report.reasons.harassment`<br>`iOS Report/report.reason.harassment` | 괴롭힘 또는 비방 / Harassment or abuse | 괴롭힘·비방 / Harassment or abuse | 괴롭힘·비방 / Harassment or abuse | iOS default. |
| `report.reasons.spam`<br>`iOS Report/report.reason.spam` | 스팸 또는 광고 / Spam or advertising | 스팸·광고 / Spam or advertising | 스팸·광고 / Spam or advertising | iOS default. |
| `support.form.description`<br>`iOS Support/support.form.description` | 답변은 입력하신 이메일로 보내드립니다. 회신받을 주소를 정확히 입력해 주세요. / We reply by e-mail, so please double-check the address you enter. | 입력하신 이메일로 답변드리니 주소를 정확히 확인해 주세요. / We reply by e-mail, so please make sure the address is correct. | 입력하신 이메일로 답변드리니 주소를 정확히 확인해 주세요. / We reply by e-mail, so please make sure the address is correct. | iOS default. |
| `support.form.error.content`<br>`iOS Support/support.error.contentRequired` | 문의 내용을 입력해 주세요. / Enter your message. | 문의 내용을 입력해 주세요. / Enter the message you want to send. | 문의 내용을 입력해 주세요. / Enter the message you want to send. | iOS default. |
| `support.form.error.email`<br>`iOS Support/support.error.emailInvalid` | 올바른 이메일 주소를 입력해 주세요. / Enter a valid e-mail address. | 이메일 주소 형식이 올바르지 않습니다. / Enter a valid e-mail address. | 올바른 이메일 주소를 입력해 주세요. / Enter a valid e-mail address. | Web ko matches the shared imperative en. |
| `support.form.error.rateLimit`<br>`iOS Support/support.error.rateLimit` | 문의가 너무 많이 접수되었습니다. 잠시 후 다시 시도해 주세요. / Too many inquiries have been submitted. Please try again in a little while. | 문의가 너무 많이 접수되었습니다. 잠시 후 다시 시도해 주세요. / Too many inquiries were sent. Please try again in a moment. | 문의가 너무 많이 접수되었습니다. 잠시 후 다시 시도해 주세요. / Too many inquiries were sent. Please try again in a moment. | iOS default. |
| `support.form.guestHint`<br>`iOS Support/support.guest.signInHint` | 로그인 후 문의하면 앱에서 답변을 확인할 수 있습니다. / Sign in before sending an inquiry to read the reply right here in the app. | 로그인 후 문의하면 앱에서 답변을 확인할 수 있습니다. / Sign in before sending an inquiry to read the reply in the app. | 로그인 후 문의하면 앱에서 답변을 확인할 수 있습니다. / Sign in before sending an inquiry to read the reply in the app. | iOS default. |
| `support.form.title`<br>`iOS Support/support.form.title` | 문의하기 / Contact us | 문의 남기기 / Send an inquiry | 문의 남기기 / Send an inquiry | iOS default. |
| `support.history.answered`<br>`iOS Support/support.history.answered` | 답변 완료 / Answered | 답변 있음 / Answered | 답변 있음 / Answered | iOS default. |
| `support.history.empty`<br>`iOS Support/support.history.empty` | 접수한 문의가 없습니다. / You have not sent an inquiry yet. | 아직 접수한 문의가 없습니다. / You have not sent any inquiries yet. | 아직 접수한 문의가 없습니다. / You have not sent any inquiries yet. | iOS default. |
| `support.history.emptyAction`<br>`iOS Support/support.history.emptyAction` | 문의하기 / Contact us | 문의하기 / Send inquiry | 문의하기 / Send inquiry | iOS default; matches the form submit "Send inquiry". |
| `support.history.loadFailed`<br>`iOS Support/support.history.loadFailed` | 문의 내역을 불러오지 못했습니다. / We could not load your inquiries. | 문의 내역을 불러오지 못했습니다. / Could not load your inquiries. | 문의 내역을 불러오지 못했습니다. / Couldn't load your inquiries. | iOS default. |
| `support.history.loading`<br>`iOS Support/support.history.loading` | 문의 내역을 불러오는 중입니다… / Loading your inquiries… | 문의 내역을 불러오는 중… / Loading your inquiries… | 문의 내역을 불러오는 중… / Loading your inquiries… | iOS default (shorter, same as other loading strings). |
| `support.history.status.closed`<br>`iOS Support/support.history.status.closed` | 처리완료 / Handled | 처리완료 / Closed | 처리 완료 / Closed | iOS en; ko spaced (web admin already uses "처리 완료"). |
| `support.reports.cancel.confirmMessage`<br>`iOS Support/support.reports.cancel.confirmMessage` | 철회하면 검토가 중단되고 목록에는 철회됨으로 남습니다. 차단은 그대로 유지되며 친구 설정의 차단한 사용자 목록에서 관리할 수 있습니다. / Withdrawing stops the review and the report stays in this list as withdrawn. Any block you set stays in place; manage it in the blocked list under friend settings. | 철회하면 검토가 중단되고 목록에는 철회됨으로 남습니다. 차단은 그대로 유지되며 친구 관리의 차단한 사용자 목록에서 관리할 수 있습니다. / Withdrawing stops the review and leaves the report in this list as withdrawn. Anyone you blocked stays blocked, and you can manage that under Blocked users in Manage friends. | 철회하면 검토가 중단되고 목록에는 철회됨으로 남습니다. 차단은 그대로 유지되며 친구 관리의 차단한 사용자 목록에서 관리할 수 있습니다. / Withdrawing stops the review and leaves the report in this list as withdrawn. Anyone you blocked stays blocked, and you can manage that under Blocked users in Manage friends. | iOS names the real screen ("친구 관리"); web says "친구 설정", which does not exist. |
| `support.reports.empty`<br>`iOS Support/support.reports.empty` | 접수한 신고가 없습니다. / You have not filed a report yet. | 아직 접수한 신고가 없습니다. / You have not filed any reports yet. | 아직 접수한 신고가 없습니다. / You have not filed any reports yet. | iOS default. |
| `support.reports.loadFailed`<br>`iOS Support/support.reports.loadFailed` | 신고 내역을 불러오지 못했습니다. / We could not load your reports. | 신고 내역을 불러오지 못했습니다. / Could not load your reports. | 신고 내역을 불러오지 못했습니다. / Couldn't load your reports. | iOS default. |
| `support.reports.loading`<br>`iOS Support/support.reports.loading` | 신고 내역을 불러오는 중입니다… / Loading your reports… | 신고 내역을 불러오는 중… / Loading your reports… | 신고 내역을 불러오는 중… / Loading your reports… | iOS default. |
| `support.reports.privacyNotice`<br>`iOS Support/support.reports.privacyNotice` | 상대방의 개인정보 보호를 위해 구체적인 조치 내용은 알려드리지 않습니다. / To protect the other member's privacy we cannot share what action was taken. | 상대방의 개인정보 보호를 위해 구체적인 조치 내용은 알려드리지 않습니다. / To protect the other member's privacy, we do not share what action was taken. | 상대방의 개인정보 보호를 위해 구체적인 조치 내용은 알려드리지 않습니다. / To protect the other member's privacy, we do not share what action was taken. | iOS default (comma, "do not share" is accurate). |
| `support.reports.statusDescription.canceled`<br>`iOS Support/support.reports.statusDescription.canceled` | 내가 철회한 신고입니다. 더 이상 검토하지 않습니다. / You withdrew this report, so we are no longer reviewing it. | 내가 철회한 신고입니다. 더 이상 검토하지 않습니다. / You withdrew this report. It is no longer reviewed. | 내가 철회한 신고입니다. 더 이상 검토하지 않습니다. / You withdrew this report, so we are no longer reviewing it. | Web en is natural; iOS "It is no longer reviewed." is stiff. |
| `support.reports.statusDescription.open`<br>`iOS Support/support.reports.statusDescription.open` | 접수되었습니다. 24시간 이내에 확인합니다. / We have received your report and will review it within 24 hours. | 접수되었습니다. 24시간 이내에 확인합니다. / Your report has been received. We review it within 24 hours. | 접수되었습니다. 24시간 이내에 확인합니다. / We have received your report and will review it within 24 hours. | Web en reads as a commitment; iOS "We review it" is the wrong tense. |
| `support.tabs.form`<br>`iOS Support/support.tab.form` | 문의하기 / Contact us | 문의하기 / Contact | 문의하기 / Contact us | "Contact" alone is vague as a tab label. |

### API errors (17)

| Key(s) | Old web | Old iOS | Chosen | Reason |
| --- | --- | --- | --- | --- |
| `apiErrors.auth.apple.configurationUnavailable`<br>`iOS Errors/auth.apple.configurationUnavailable` | Apple 로그인 설정이 완료되지 않았습니다. / Sign in with Apple is not configured. | Apple 로그인을 아직 사용할 수 없습니다. 다른 로그인 방법을 이용해 주세요. / Sign in with Apple is not available yet. Please try another sign-in method. | Apple 로그인을 아직 사용할 수 없습니다. 다른 로그인 방법을 이용해 주세요. / Sign in with Apple is not available yet. Please try another sign-in method. | User-facing and actionable; web exposes a config detail. |
| `apiErrors.auth.apple.credential.invalid`<br>`iOS Errors/auth.apple.credential.invalid` | Apple 인증 정보가 올바르지 않습니다. 다시 시도해 주세요. / The Apple authorization credentials are invalid. Please try again. | Apple 로그인 응답이 올바르지 않거나 만료되었습니다. 다시 시도해 주세요. / The Apple sign-in response is invalid or expired. Please try again. | Apple 로그인 응답이 올바르지 않거나 만료되었습니다. 다시 시도해 주세요. / The Apple sign-in response is invalid or expired. Please try again. | More accurate (covers expiry). |
| `apiErrors.auth.apple.provider.unavailable`<br>`iOS Errors/auth.apple.provider.unavailable` | Apple 로그인 서비스에 연결할 수 없습니다. 잠시 후 다시 시도해 주세요. / Sign in with Apple is temporarily unavailable. Please try again later. | Apple 로그인을 일시적으로 사용할 수 없습니다. 잠시 후 다시 시도해 주세요. / Apple sign-in is temporarily unavailable. Please try again later. | Apple 로그인을 일시적으로 사용할 수 없습니다. 잠시 후 다시 시도해 주세요. / Sign in with Apple is temporarily unavailable. Please try again later. | iOS ko; web en uses Apple's product name "Sign in with Apple". |
| `apiErrors.dday.title.length`<br>`iOS Errors/dday.title.length` | D-DAY 제목은 1자 이상 30자 이하로 입력해주세요. / D-Day titles must be between 1 and 30 characters. | D-DAY 제목은 1자 이상 30자 이하로 입력해 주세요. / D-Day titles must be between 1 and 30 characters. | D-DAY 제목은 1자 이상 30자 이하로 입력해 주세요. / D-Day titles must be between 1 and 30 characters. | "해 주세요" rule. |
| `apiErrors.duty.pattern.dutyType.invalid`<br>`iOS Errors/duty.pattern.dutyType.invalid` | 선택한 근무 유형을 사용할 수 없습니다. 팀 설정을 확인해주세요. / The selected duty type is unavailable. Check the team settings. | 선택한 근무 유형을 사용할 수 없습니다. 팀 설정을 확인해 주세요. / The selected duty type is unavailable. Check the team settings. | 선택한 근무 유형을 사용할 수 없습니다. 팀 설정을 확인해 주세요. / The selected duty type is unavailable. Check the team settings. | "해 주세요" rule. |
| `apiErrors.duty.pattern.weekdays.required`<br>`member.dutyPattern.validation.weekdayRequired`<br>`iOS Errors/duty.pattern.weekdays.required` | 근무 요일을 하나 이상 선택해주세요. / Select at least one workday.<br>근무 요일을 하나 이상 선택해 주세요. / Select at least one workday. | 근무 요일을 하나 이상 선택해 주세요. / Select at least one workday. | 근무 요일을 하나 이상 선택해 주세요. / Select at least one workday. | "해 주세요" rule. |
| `apiErrors.dutyType.abbreviation.invalid`<br>`iOS Errors/dutyType.abbreviation.invalid` | 단축어는 영어 알파벳 또는 완성형 한글을 1~3글자로 입력해 주세요. / Use one to three English letters or complete Hangul syllables for the abbreviation. | 영문 또는 완성형 한글을 1~3글자로 입력해 주세요. / Enter 1 to 3 English letters or complete Korean syllables. | 단축어는 영어 알파벳 또는 완성형 한글을 1~3글자로 입력해 주세요. / Use one to three English letters or complete Hangul syllables for the abbreviation. | Same as above. |
| `apiErrors.dutyType.abbreviation.length`<br>`iOS Errors/dutyType.abbreviation.length` | 단축어는 영어 알파벳 또는 완성형 한글을 1~3글자로 입력해 주세요. / Use one to three English letters or complete Hangul syllables for the abbreviation. | 영문 또는 완성형 한글을 1~3글자로 입력해 주세요. / Enter 1 to 3 English letters or complete Korean syllables. | 단축어는 영어 알파벳 또는 완성형 한글을 1~3글자로 입력해 주세요. / Use one to three English letters or complete Hangul syllables for the abbreviation. | Names the field; API errors can surface away from the field. |
| `apiErrors.dutyType.color.invalid`<br>`iOS Errors/dutyType.color.invalid` | 올바른 색상 형식이 아닙니다. / Invalid color format. | 선택할 수 없는 근무 색상입니다. / This duty color cannot be selected. | 올바른 색상 형식이 아닙니다. / Invalid color format. | Backend raises it for a non-#RRGGBB value (DutyColorPalette / DTO @Pattern), i.e. a format error, not a palette restriction. |
| `apiErrors.dutyType.name.length`<br>`iOS Errors/dutyType.name.length` | 근무명은 1자 이상 10자 이하로 입력해주세요. / Duty names must be between 1 and 10 characters. | 근무명은 1자 이상 10자 이하로 입력해 주세요. / Duty names must be between 1 and 10 characters. | 근무명은 1자 이상 10자 이하로 입력해 주세요. / Duty names must be between 1 and 10 characters. | "해 주세요" rule. |
| `apiErrors.friend.request.blocked`<br>`iOS Errors/friend.request.blocked` | 차단한 사용자이거나 나를 차단한 사용자입니다. / You cannot send a request to a member you blocked or who blocked you. | 차단된 사용자에게는 요청을 보낼 수 없습니다. / You cannot send a request to a blocked user. | 차단한 사용자이거나 나를 차단한 사용자입니다. / You cannot send a request to a member you blocked or who blocked you. | Backend raises it in both directions; web says so, iOS implies only "blocked by you". |
| `apiErrors.inquiry.rateLimit.exceeded`<br>`iOS Errors/inquiry.rateLimit.exceeded` | 문의가 너무 많습니다. 잠시 후 다시 시도해 주세요. / Too many inquiries. Please try again later. | 문의를 너무 많이 보냈습니다. 잠시 후 다시 시도해 주세요. / Too many inquiries were sent. Please try again later. | 문의를 너무 많이 보냈습니다. 잠시 후 다시 시도해 주세요. / Too many inquiries were sent. Please try again later. | iOS default; matches the support-form rate-limit copy. |
| `apiErrors.member.suspend.deletionPending`<br>`iOS Errors/member.suspend.deletionPending` | 삭제 대기 중인 계정은 이용 정지할 수 없습니다. / An account pending deletion cannot be suspended. | 삭제 대기 중인 계정은 이용 정지할 수 없습니다. / An account that is pending deletion cannot be suspended. | 삭제 대기 중인 계정은 이용 정지할 수 없습니다. / An account that is pending deletion cannot be suspended. | iOS default (en only differs). |
| `apiErrors.report.detail.required`<br>`iOS Errors/report.detail.required` | 기타 사유를 선택한 경우 상세 내용을 입력해 주세요. / Please describe the problem when you choose Other. | 사유가 기타이면 상세 내용을 입력해 주세요. / Please add details when the reason is Other. | 사유가 기타이면 상세 내용을 입력해 주세요. / Please add details when the reason is Other. | iOS default. |
| `apiErrors.report.self`<br>`iOS Errors/report.self` | 내가 올린 콘텐츠는 신고할 수 없습니다. / You cannot report your own content. | 자신의 콘텐츠는 신고할 수 없습니다. / You cannot report your own content. | 자신의 콘텐츠는 신고할 수 없습니다. / You cannot report your own content. | iOS default. |
| `apiErrors.report.target.notDeletable`<br>`iOS Errors/report.target.notDeletable` | 사용자 신고는 콘텐츠 삭제를 할 수 없습니다. / A member report has no content to delete. | 회원 신고는 삭제할 콘텐츠가 없습니다. / A member report has no content to delete. | 회원 신고는 삭제할 콘텐츠가 없습니다. / A member report has no content to delete. | Web ko is ungrammatical ("콘텐츠 삭제를 할 수 없습니다"). |
| `apiErrors.sso.username.length`<br>`iOS Errors/sso.username.length` | 사용자명은 1자 이상 20자 이하로 입력해주세요. / Usernames must be between 1 and 20 characters. | 사용자명은 1자 이상 20자 이하로 입력해 주세요. / Usernames must be between 1 and 20 characters. | 사용자명은 1자 이상 20자 이하로 입력해 주세요. / Usernames must be between 1 and 20 characters. | "해 주세요" rule. |

### Mechanical passes

Entries changed by each pass. One entry can be counted under several passes, and some of them are also choices above.

| Pass | Entries |
| --- | --- |
| en: rule 3 Couldn't | 210 |
| term: 연동 → 연결 | 32 |
| en: rule 2 To-do | 29 |
| term: 회원 탈퇴 → 계정 삭제 | 19 |
| en: optional task → to-do | 16 |
| style: {name}님 attached | 14 |
| style: spacing (보조 용언/의존 명사) | 12 |
| en: optional … failed → Couldn't | 10 |
| style: 해 주세요 | 7 |
| en: hand rewrite | 3 |
| style: straight quotes/apostrophes (en) | 2 |
| style: ~할까요? | 1 |
| style: straight quotes | 1 |

Optional English rewrites that were applied (only where the result reads naturally):

| Key | Before | After |
| --- | --- | --- |
| `auth.login.apple.generic` | Sign in with Apple failed. | Couldn't sign in with Apple. |
| `auth.oauthCallback.authFailed` | Authentication failed. | Couldn't verify your sign-in. |
| `auth.oauthCallback.title` | Sign-in failed | Couldn't sign in |
| `Calendar/calendar.error.search` | Search failed. | Couldn't complete the search. |
| `duty.todo.labels.taggedTodo` | Tagged task | Tagged to-do |
| `duty.todo.placeholders.content` | Add task details | Add to-do details |
| `duty.todo.placeholders.title` | Enter a task title | Enter a to-do title |
| `Errors/auth.oauth.mobile.pkce.invalid` | Social login security verification failed. Please start again. | Couldn't complete the social login security check. Please start again. |
| `intro.features.todo.title` | Task management | To-do management |
| `Localizable/auth.login.error.invalidCredentials` | Login failed. Check your email and password. | Couldn't sign in. Check your email and password. |
| `Localizable/auth.transition.failure.title` | Account switch failed | Couldn't switch accounts |
| `member.accountDeletion.errors.reauthentication` | Identity verification failed. Check your sign-in method and try again. | Couldn't verify your identity. Check your sign-in method and try again. |
| `member.sso.alreadyLinkedTitle` | Social account linking failed | Couldn't connect the social account |
| `OAuth/auth.oauth.error` | Social login failed. Please try again. | Couldn't sign in with your social account. Please try again. |
| `todoBoard.actions.addNew` | Add new task | Add new to-do |
| `todoBoard.actions.clickToAdd` | Click to add a task | Click to add a to-do |
| `todoBoard.messages.changeStatusSuccess` | Task status changed. | To-do status changed. |
| `todoBoard.messages.completeFailed` | Couldn't complete the task. | Couldn't complete the to-do. |
| `todoBoard.messages.completeSuccess` | Task completed. | To-do completed. |
| `todoBoard.messages.createFailed` | Couldn't add the task. | Couldn't add the to-do. |
| `todoBoard.messages.createSuccess` | Task added. | To-do added. |
| `todoBoard.messages.deleteFailed` | Couldn't delete the task. | Couldn't delete the to-do. |
| `todoBoard.messages.deleteSuccess` | Task deleted. | To-do deleted. |
| `todoBoard.messages.reopenFailed` | Couldn't reopen the task. | Couldn't reopen the to-do. |
| `todoBoard.messages.reopenSuccess` | Task reopened. | To-do reopened. |
| `todoBoard.messages.updateFailed` | Couldn't update the task. | Couldn't update the to-do. |

Not applied: "Upload failed", "Failed" and "Retry failed changes" stay, because a "Couldn't …" form does not read naturally as a short status or a button label.

### Terms applied across whole flows
- **Account deletion:** every string in the account-deletion flow says `계정 삭제`, not `회원 탈퇴` or `탈퇴`, on the web and iOS.
  - The admin strings `탈퇴한 회원` and `탈퇴 처리 중인 회원` describe a member's state, not the flow, and stay.
  - iOS `team.memberOnly` uses `팀에서 탈퇴`, which means leaving a team, and stays.
- **SSO:** every string in the social sign-in flow says `연결` / `연결 해제`, not `연동`, on the web and iOS. `공휴일 자동 연동` on the intro page is not part of that flow and stays.
- **Confirmation titles:** a trailing `계속할까요?` / `Continue?` was removed only where the dialog title already asks the question. The work-pattern save and disable dialogs and the sign-out-of-other-devices dialog were checked on both platforms.

### Kept separate
These pairs stay as separate entries. Most of them would change the arguments a call site passes if merged. The exceptions are noted.
- `notifications.items.scheduleUpdated.v1` (web) and iOS `Notifications/notifications.items.scheduleUpdated`. Only the iOS wording was aligned, to `{name}님이 일정을 수정했습니다.` / `{name} updated a schedule.`
- `notifications.list.deleteConfirmMessage`: the web and iOS messages take different arguments.
- `team.manage.messages.unassignManagerSuccess`: same reason.
- `team.view.schedule.createdBy`: only the web en changed, to `Created by:`.
- `member.accountDeletion.progress`: the web and iOS take different arguments.
- `friends.help.note`: the iOS string is VoiceOver-specific.
- Social block message: the iOS wording now matches the web. The entries stay separate because the arguments differ.
- `selectedDate` and the range-duration format strings: these are platform-specific format strings.
- `member.sessions.terminate` (web button label `접속 종료`) and iOS `settings.sessions.revokeTitle` (dialog title `접속 세션 종료`). An iOS test pins the title as distinct from the action label `settings.sessions.revoke`.
- `scope.auxiliary` takes the iOS sentence but keeps the `보조 계정` term: `다음 보조 계정도 함께 삭제됩니다:` / `The following auxiliary accounts will also be deleted:`.

### Web copy kept after review
In five places the web copy won. An existing web test pins a deliberate term in each one. The rows above already show the final copy.
- `friends.help.title`: `친구 순서 바꾸기` / `Reorder friends`.
- `friends.sections.list`: `Friends list`.
- `todoBoard.messages.deleteCompletedTitle` and `deleteCompletedConfirm`: `items` in English, matching `항목` in Korean, rather than `tasks` or `to-dos`.
- `todoBoard.messages.deleteCompletedFailed`: changed to `Couldn't clear completed items.` to match.
