# Admin report and member management

This document records the decisions made on 2026-11-29. All of them are implemented. The API is described in [`admin-moderation-api.md`](admin-moderation-api.md), and [Where it lives](#where-it-lives) lists the code.

## Scope
- The admin screens are **web only**: responsive, so they also work on phones.
- iOS only gets the reporter-side changes: status copy, the "철회" wording, and the result notification.
- Admin views are outside the mobile-web parity streams. They follow the same foundations: `confirmAction`, the `m-btn` classes, `LoadingState`, `ErrorState`, `EmptyState`, and the copy style in `shared-i18n.md`.

## Reports

### R1. Status model and actions
- **Statuses.** Keep the four statuses `OPEN`, `RESOLVED`, `DISMISSED` and `CANCELED`.
- **OPEN reports** show exactly two primary actions:
  - **조치 후 종결.** The admin picks at least one action from R2, then confirms. Ending as `RESOLVED` is then automatic.
  - **조치 없이 종결.** A reason code is required: `NOT_VIOLATION`, `DUPLICATE`, `INSUFFICIENT_INFO` or `OTHER`. An optional internal note can be added. This ends as `DISMISSED`.
- **Closed reports** (`RESOLVED`, `DISMISSED` or `CANCELED`) show the outcome as read-only, with no action buttons. That outcome is the status, the actions taken, the reason, who handled it and when, and the history.
- **결정 변경** is a separate secondary action, available on `RESOLVED` and `DISMISSED` only.
  - It requires a reason.
  - It is recorded in the history; the previous decision is never overwritten silently.
  - Reverting does not undo content deletion.
  - It sends no new reporter notification. The earlier notice stays as it was, and only the my-reports status changes (decided 2026-11-29).
- **Server-side guards.** These come with tests:
  - A `CANCELED` report cannot be acted on.
  - A closed report changes only through 결정 변경.
  - Duplicate submissions are rejected with a conflict.
- **Notes.** The internal note can be saved on its own, without changing the status.

### R2. Actions for "조치 후 종결"
All selected actions run in one transaction together with the close.
- **Schedule and todo:** delete the content. This is the existing behaviour, now tied to the close.
- **Member:**
  - **프로필 사진 제거** (new): reset the photo to the default.
  - **이름 초기화** (new): replace the name with a neutral placeholder. The member is notified so they can rename.
  - **계정 정지:** the existing action.
- **Other targets:** any target can also be closed with only **경고/기록**, which means no content change and only a note.

### R3. Snapshot
- **When a member is reported,** copy the current profile photo file into a report-only storage path, and store the name at that moment.
- **Admin view.** The admin detail shows the snapshot photo next to the current one, through an admin-only endpoint.
- **Retention.** 180 days after the report closes, a scheduled job deletes the snapshot files and keeps the row.
- Schedules and todos keep the text snapshots they have today.

### R4. Reporter notification
- When a report closes, the reporter gets an in-app notification and a push.
  - **Resolved:** "신고하신 내용을 검토해 조치했습니다."
  - **Dismissed:** "검토했지만 조치할 사항을 찾지 못했습니다."
- The specific actions are not disclosed.
- On phones, the web notification list shows up to three lines. Long user-entered titles or names may still be cut off (decided 2026-11-29).
- Follow the `INQUIRY_ANSWERED` precedent for the notification type, the payload and both clients' renderers.
- **System icons (decided 2026-11-29).** Notifications with no actor show a type-specific icon in a tinted circle on web and iOS, instead of the default profile silhouette:
  - `REPORT_REVIEWED`: a shield, tinted green.
  - `PROFILE_NAME_RESET`: a person with a pencil, tinted amber. SF Symbols has no such glyph, so iOS shows a name card.
  - `INQUIRY_ANSWERED`: a chat bubble, tinted blue.
  - Web uses lucide icons and iOS uses SF Symbols. Notifications from members keep their profile avatar.
- **Read on close while acting as a managed account (decided 2026-11-29).** While the admin is acting as a managed account, closing the notification dropdown does not mark its notifications read, on web and iOS. Tapping a notification still marks that one read, and the explicit "전체 읽음" button still marks all read. In the member's own session, closing still marks all read.

### R5. Duplicate reports
- The list stays one row per report.
- The detail shows "같은 대상 신고 N건", linked to them.
- When other reports for the target are still open, both close actions offer "같은 대상의 대기 중 신고도 함께 종결", checked by default.
  - Each linked report gets the same outcome.
  - Each reporter gets notified.

### R6. Terms
- **Admin statuses:** 대기 / 조치 완료 / 조치 없음 / 신고자 철회.
- **Reporter statuses:** 접수됨 / 조치 완료 / 조치 없음 / 철회됨.
- **Dismissed copy for the reporter.** It must not claim "이용약관 위반이 확인되지 않아" for every dismissal. Use neutral copy.
- **Reporter withdrawal.** The action is "신고 철회" on both web and iOS.

### R7. List and detail
- The list shows the elapsed time since the report, so the 24-hour promise is visible.
  - The default sort is oldest open first, so the reports waiting longest are at the top.
- **States:**
  - Load failure shows `ErrorState`, never "표시할 신고가 없습니다".
  - Use the correct filtered count copy.
- A member target links to that member in member management, and a schedule target links to the owner's calendar. A todo has no link, because a member's to-dos show only on their own screens. There is also no link when the report has no reported member.
- The list accepts a `reportedMemberId` filter, for links from member management.
- **Phones:** destructive actions are visually separated from the close actions.
- **Accessibility:** add labels to pagination and inputs, and keep visible focus.

## Members

### M1. Layout
- **Desktop:** a sortable table with columns 이름, 이메일, 상태, 로그인 방식, 가입일, 마지막 활동, 세션 수. A row opens a right-side detail drawer.
- **Phones:** cards, with a full-screen detail.
- **URL state.** Search, sort, filters, page, page size and the open member are kept in the URL query.

### M2. Sorting, filtering and search
- **Sort:**
  - 마지막 활동 (default)
  - 가입순, by `member.id`
  - 이름
- **Filters:**
  - 상태: 정상, 이용 정지, 삭제 대기
  - 로그인 방식: email, Kakao, Naver, Apple
  - 팀 유무
- **Search:** by name, email or id.
- **Pagination:** numbered pages, a page size selector (20, 50 or 100), and stale-response protection.

### M3. Last login and last activity
- New columns on `member`:
  - `last_login_at`, set on each successful login;
  - `last_active_at`, also set on login, and updated on token refresh only when the stored value is empty or more than 1 hour old.
- Backfill both from the existing refresh tokens. Members with none stay `NULL`, which is shown as "기록 없음".
- Add indexes for the sorts.

### M4. Sessions
- The list shows only the session count. The `tokens[]` array is removed from the list API.
- The detail drawer shows the 5 most recent sessions plus "모두 보기 (N)", backed by a paged endpoint.
- The admin can end one session or all of them.
- The admin's own current session is marked "현재" and protected.
- Reuse the user-side session list presentation (B6): IP formatting and the device line.

### M5. Summary stats
- Server-side aggregates:
  - 전체 회원
  - 이번 주 신규
  - 7일 활성
  - 30일 활성
  - 정지
  - 삭제 대기
- Clicking a stat replaces the search and filters with the matching filter.
- These replaced the earlier client-side stats, which were wrong.

### M6. Admin action log
- A new `admin_action_log` table records actions. Each entry holds the actor, the target member, the action, the reason, extra details as JSON, and the time.
  - Logged actions: suspend, unsuspend, end session, end all sessions, password change, photo removal, name reset, report close, and report decision change.
- Suspending requires a reason.
- The member detail shows "조치 이력". Report history reads from the same log.
- **Server guards:** an admin cannot suspend themselves or another admin.

### M7. Smaller decisions (recommended defaults, no objection raised)
- **Mobile.** Responsive web supports viewing and the core actions. There is no iOS admin.
- **Signup date.** Members whose `created_date` equals the `V2.2.8` migration timestamp show "2026-03 이전 가입". Sorting by signup uses `id`.
- **Password action.**
  - Hidden for auxiliary and SSO-only accounts.
  - Its confirmation warns that all sessions will end.
- **Detail content.**
  - Add the reports filed against the member, linked to the report list; the deletion request date and job status; and the action history.
  - Trim the low-value counts.
- **Small fixes:**
  - Translate the APPLE provider label.
  - Use IPv6 compression.

## Where it lives
- **Backend:** the `report` and `admin` packages, with migrations `V2.2.60` (the action log, report outcome columns and snapshot columns) and `V2.2.61` (member activity columns, backfill and indexes).
- **Web admin reports:**
  - `views/admin/AdminReportListView.vue` and `moderationListState.ts`.
  - `components/admin/AdminReportDetailModal.vue`, `ReportPhotoComparison.vue`, `reportModeration.ts` and `adminModerationLabels.ts`.
  - `types/adminModeration.ts` and `api/admin.ts`.
- **Web admin members:**
  - `views/admin/AdminDashboardView.vue` and `adminDashboardStats.ts`.
  - `components/admin/AdminMemberDetailModal.vue` (the drawer), the other `AdminMember*.vue` components, `adminMemberListQuery.ts` and `adminMemberPresentation.ts`.
  - `types/adminMembers.ts` and `api/adminMembers.ts`.
- **Web reporter side:** `views/support/MyReportList.vue`, `views/support/supportHistory.ts`, and `notifications/` (the renderers and `systemIcon.ts`).
- **iOS reporter side:** `Features/Support/MyReportListView.swift`, `SupportViewModel.swift`, `Domain/Models/NotificationModels.swift` and `Features/Notifications/NotificationPresentation.swift`.
- **Copy:** `shared/i18n/messages/` (`admin.json`, `support.json` and `notifications.json`).
