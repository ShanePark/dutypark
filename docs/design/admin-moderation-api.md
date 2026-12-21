# Admin moderation API contract

This is the backend contract for `admin-moderation.md` (R1–R7 and M1–M7). Web and iOS code against it. Any later change is recorded in the [Changelog](#changelog).

Everything here is implemented. The labels `(new)`, `(changed)` and `(unchanged)` compare with the API before this rework (2026-11-29).

## Conventions

- **Paths.** Every admin path is under `/admin/api` and requires a service admin (`AdminAuthFilter`).
- **Times.** `LocalDateTime` values are ISO-8601 server local time without an offset, for example `"2026-11-29T14:03:12.123456"`. This matches the existing APIs.
- **Pages.** Responses use `PageResponse`, which has the main fields of the Spring `Page` JSON:

  ```json
  { "content": [ ... ], "totalElements": 42, "totalPages": 3, "number": 0, "size": 20, ... }
  ```

  `page` is 0-based. On the paged admin endpoints in this document, a negative `page` or a `size` outside 1–100 is a 400 `common.badRequest`.
- **Errors.** Error responses use the existing `{ "status": 409, "code": "report.alreadyClosed", "details"?: {}, "fieldErrors"?: [] }` body.
  - Generic codes: `common.notFound` (404), `common.badRequest` (400), `common.validation.failed` (400), `common.concurrentUpdate` (409).

## Enums

### `ReportStatus` (unchanged)

| Value | Admin label | Reporter label |
|---|---|---|
| `OPEN` | 대기 | 접수됨 |
| `RESOLVED` | 조치 완료 | 조치 완료 |
| `DISMISSED` | 조치 없음 | 조치 없음 |
| `CANCELED` | 신고자 철회 | 철회됨 |

### `ReportAction` (new): actions for "조치 후 종결"

| Value | Applies to | Effect |
|---|---|---|
| `DELETE_CONTENT` | `SCHEDULE`, `TODO` | Deletes the reported schedule or todo. This is the former `DELETE /target`. |
| `REMOVE_PROFILE_PHOTO` | `MEMBER` | Deletes the member's current profile photo, which resets it to the default. `profilePhotoVersion` is incremented. |
| `RESET_NAME` | `MEMBER` | Sets the name to the placeholder `회원{memberId}`, for example `회원42`. The member receives a `PROFILE_NAME_RESET` notification. |
| `SUSPEND_MEMBER` | any target with a `reportedMember` | Suspends the reported member, with the same effect as `POST /members/{id}/suspension`. The report's memo, cut to 500 characters, or "신고 조치" when there is none, is used as the suspension reason. If the member is already suspended, nothing changes and no `SUSPEND_MEMBER` row is written. |
| `RECORD_ONLY` | any target | 경고/기록. Changes nothing and only records the decision. It cannot be combined with other actions. |

### `ReportDismissReason` (new): reasons for "조치 없이 종결"

`NOT_VIOLATION`, `DUPLICATE`, `INSUFFICIENT_INFO`, `OTHER`

### `ReportReason` and `ReportTargetType` (unchanged)

- `ReportReason`: `SPAM`, `HARASSMENT`, `INAPPROPRIATE_CONTENT`, `IMPERSONATION`, `OTHER`
- `ReportTargetType`: `MEMBER`, `SCHEDULE`, `TODO`

### `AdminActionType` (new): `admin_action_log.action`

| Value | Written when | `reportId` | `details` |
|---|---|---|---|
| `SUSPEND_MEMBER` | Suspension directly, or through the report action | set when from a report | `{ "previousStatus": "ACTIVE" }` |
| `UNSUSPEND_MEMBER` | `DELETE /members/{id}/suspension` | — | `{ "previousStatus": "SUSPENDED" }` |
| `END_SESSION` | `DELETE /members/{id}/sessions/{sessionId}` | — | `{ "sessionId": 12, "clientType": "BROWSER" }` |
| `END_ALL_SESSIONS` | `DELETE /members/{id}/sessions` | — | `{ "deletedCount": 3 }` |
| `CHANGE_PASSWORD` | An admin changes another member's password (`PUT /api/auth/password`) | — | `{ "revokedSessions": true }` |
| `REMOVE_PROFILE_PHOTO` | Report action `REMOVE_PROFILE_PHOTO` | set | `{ "previousProfilePhotoVersion": 3 }` |
| `RESET_NAME` | Report action `RESET_NAME` | set | `{ "previousName": "...", "newName": "회원42" }` |
| `CLOSE_REPORT` | Each report closed by resolve or dismiss, including those closed together | set | `{ "status": "RESOLVED", "actions": ["DELETE_CONTENT"], "dismissReason": null, "primaryReportId": "<uuid>" }` |
| `CHANGE_REPORT_DECISION` | `POST /reports/{id}/decision` | set | `{ "fromStatus": "DISMISSED", "toStatus": "RESOLVED", "fromDismissReason": "NOT_VIOLATION", "toDismissReason": null }` |

- **`reason`** holds the admin's text: the suspension reason, the decision-change reason, or the report memo at close. It is cut to 500 characters.
- **`details`** is a JSON object. Clients must ignore unknown keys.
- **`primaryReportId`** is the report the admin acted on. For a report closed together with it, it differs from `reportId`.
- **Report actions.** When a report runs `SUSPEND_MEMBER`, `REMOVE_PROFILE_PHOTO` or `RESET_NAME`, each action gets its own row with `reportId`. A `CLOSE_REPORT` row is also written.
- **`DELETE_CONTENT`** has no separate row. It appears in `CLOSE_REPORT.details.actions`.

### Shared DTO: `AdminActionLogDto`

```json
{
  "id": 101,
  "action": "SUSPEND_MEMBER",
  "actor": { "id": 1, "name": "관리자" },
  "targetMember": { "id": 42, "name": "홍길동" },
  "reportId": "0190f3c2-....",
  "reason": "반복적인 스팸",
  "details": { "previousStatus": "ACTIVE" },
  "createdAt": "2026-11-29T14:03:12.123456"
}
```

- **`actor`** and **`targetMember`** are `{ id: Long | null, name: String }`.
  - `id` is `null` once that member has been deleted. `name` is the snapshot taken at action time.
  - `targetMember` is `null` for report-only rows without a reported member.
- **`reportId`** is `UUID | null`.
- **`reason`** is `String | null`.
- **`details`** is `object | null`.

## Reports

### `GET /admin/api/reports` (changed)

| Query | Type | Default | Notes |
|---|---|---|---|
| `status` | `ReportStatus` or `ALL` | all | Blank or `ALL` means no filter. |
| `reportedMemberId` | Long | — | New. Filters by `reportedMember.id`, for links from member management. |
| `page` | Int | 0 | |
| `size` | Int (1–100) | 10 | |

- **Fixed order.** `sort` is ignored.
  - First, every `OPEN` report, oldest `createdAt` first.
  - Then every other report, newest `createdAt` first.
- **Response:** `Page<AdminReportSummaryDto>`.

```json
{
  "id": "uuid",
  "targetType": "MEMBER",
  "targetId": "42",
  "reason": "SPAM",
  "status": "OPEN",
  "createdAt": "…",
  "resolvedAt": null,
  "elapsedMinutes": 1530,
  "reporter": { "id": 7, "name": "신고자", "status": "ACTIVE", "hasProfilePhoto": false, "profilePhotoVersion": 0 },
  "reportedMember": { "id": 42, "name": "현재 이름", "status": "ACTIVE", "hasProfilePhoto": true, "profilePhotoVersion": 3 },
  "reporterName": "신고자",
  "reportedMemberName": "신고 시점 이름",
  "snapshotPreview": "이름: …",
  "actions": [],
  "dismissReason": null
}
```

- **New fields:**
  - `resolvedAt` (LocalDateTime | null).
  - `elapsedMinutes` (Long). For `OPEN` reports it counts from `createdAt` to now. For closed reports it counts from `createdAt` to `resolvedAt`.
  - `actions` (`ReportAction[]`, empty unless `RESOLVED`).
  - `dismissReason` (`ReportDismissReason | null`).
- **`ReportPartyDto`** gains `hasProfilePhoto` (Boolean) and `profilePhotoVersion` (Long). Both describe the current photo. The current photo is served by the existing `/api/members/{id}/profile-photo`.
- **`reportedMember` is `null`** in two cases:
  - the member has deleted the account;
  - the reported schedule had been created or edited by someone other than its owner, so no single author can be named. `reportedMemberName` is then an empty string.

### `GET /admin/api/reports/{id}` (changed)

The response is `AdminReportDetailDto`. It has every existing field:

- `id`, `targetType`, `targetId`, `reason`, `status`, `createdAt`;
- `reporter`, `reportedMember`, `reporterName`, `reportedMemberName`;
- `snapshotPreview`, `detail`, `contentSnapshot`, `targetExists`, `adminMemo`;
- `resolvedAt`, `resolvedByName`;
- `scheduleVersion`, `scheduleEvidence`, `targetVersionChanged`, `currentScheduleVersion`, `currentScheduleSnapshot`.

It also has these new fields:

```json
{
  "elapsedMinutes": 1530,
  "actions": ["REMOVE_PROFILE_PHOTO", "RESET_NAME"],
  "dismissReason": null,
  "resolvedById": 1,
  "snapshotPhotoAvailable": true,
  "snapshotPhotoPurgedAt": null,
  "sameTargetReports": [
    { "id": "uuid", "status": "OPEN", "reason": "SPAM", "reporterName": "다른 신고자", "createdAt": "…" }
  ],
  "sameTargetOpenCount": 1,
  "history": [ /* AdminActionLogDto[], rows whose reportId = this report, oldest first */ ]
}
```

- **Snapshot name.** For `MEMBER` targets, `reportedMemberName` is the name at report time. Compare it with `reportedMember.name`, the current name.
- **Snapshot photo.**
  - `snapshotPhotoAvailable` is true only when a snapshot file exists and has not been purged. Fetch it with `GET /admin/api/reports/{id}/snapshot-photo`.
  - When the reported member had no photo at report time, `snapshotPhotoAvailable` is false and `snapshotPhotoPurgedAt` is null.
  - `snapshotPhotoPurgedAt` (LocalDateTime | null) is set once the retention job deleted the file.
- **Same-target reports.**
  - `sameTargetReports` lists the other reports with the same `targetType` and `targetId`, excluding this one, newest first.
  - `sameTargetOpenCount` is the number of those that are `OPEN`.
  - Each entry has `{ id: UUID, status, reason, reporterName, createdAt }`.

### `POST /admin/api/reports/{id}/resolve` (new): 조치 후 종결

```json
{
  "actions": ["DELETE_CONTENT"],
  "memo": "optional internal note, max 1000",
  "includeSameTargetOpen": true,
  "expectedScheduleVersion": 5
}
```

| Field | Type | Required | Notes |
|---|---|---|---|
| `actions` | `ReportAction[]` | yes, non-empty | Duplicates are ignored. |
| `memo` | String | no | Max 1000. When present it replaces `adminMemo` on this report only. Blank leaves the memo unchanged. |
| `includeSameTargetOpen` | Boolean | no, default `true` | Also closes the other `OPEN` reports for the same target with the same outcome. Their memos are not changed. |
| `expectedScheduleVersion` | Long | no | For `SCHEDULE` and `DELETE_CONTENT` only. The schedule version the admin reviewed. If it differs from the current version, the request fails with 409. When it is omitted, the reported version (`scheduleVersion`) must still be the current one. This is the former `expectedCurrentVersion`. |

- **Response 200:** `AdminReportDetailDto` for the primary report, after the close.
- **Single transaction.** All actions and every report status change run in one transaction. Any failure rolls back everything.
- **Content already gone.** If the content of a `DELETE_CONTENT` target is already gone, that action is a no-op and the close still succeeds.
- **Reporter notification.** Every closed report with a non-null reporter sends `REPORT_REVIEWED` with outcome `RESOLVED` to that reporter, after commit.

| Status | Code | When |
|---|---|---|
| 404 | `common.notFound` | The report does not exist. |
| 409 | `report.canceled` | The report is `CANCELED`. |
| 409 | `report.alreadyClosed` | The report is already `RESOLVED` or `DISMISSED`. This also covers a duplicate or double submit. |
| 400 | `report.actions.required` | `actions` is empty. |
| 400 | `report.actions.recordOnlyExclusive` | `RECORD_ONLY` is combined with another action. |
| 400 | `report.actions.notApplicable` | An action does not fit the target type, or a member action was requested and `reportedMember` is `null`. |
| 400 | `common.validation.failed` | `memo` is longer than 1000 characters. |
| 409 | `report.target.versionChanged` | The current schedule version is not `expectedScheduleVersion`, or, when that is omitted, not the reported version. |
| 409 | `member.suspend.deletionPending` | `SUSPEND_MEMBER` was requested but the member is `DELETION_PENDING`. |
| 403 | `admin.suspend.admin` | `SUSPEND_MEMBER` targets a service admin. |
| 403 | `admin.suspend.self` | `SUSPEND_MEMBER` targets the acting admin. |

### `POST /admin/api/reports/{id}/dismiss` (new): 조치 없이 종결

```json
{ "reason": "NOT_VIOLATION", "memo": "optional, max 1000", "includeSameTargetOpen": true }
```

| Field | Type | Required | Notes |
|---|---|---|---|
| `reason` | `ReportDismissReason` | yes | |
| `memo` | String | no | Max 1000. Handled the same way as in resolve. |
| `includeSameTargetOpen` | Boolean | no, default `true` | |

- **Response 200:** `AdminReportDetailDto`.
- **Errors:** `common.notFound`, `report.canceled`, `report.alreadyClosed`, and `common.validation.failed` when `reason` is missing or `memo` is too long.
- **Reporter notification.** Each closed report sends `REPORT_REVIEWED` with outcome `DISMISSED`.

### `POST /admin/api/reports/{id}/decision` (new): 결정 변경

```json
{ "status": "RESOLVED", "dismissReason": null, "reason": "required, max 500" }
```

| Field | Type | Required | Notes |
|---|---|---|---|
| `status` | `RESOLVED` or `DISMISSED` | yes | Must differ from the current status. |
| `dismissReason` | `ReportDismissReason` | when `status` is `DISMISSED` | Ignored when `status` is `RESOLVED`. |
| `reason` | String | yes, not blank, max 500 | Why the decision changed. Stored in the history. |

- **Allowed only on `RESOLVED` and `DISMISSED` reports.** It applies to this report only.
- **No side effects.** No actions are run or undone. Content stays deleted, and suspensions, photos and names are not reverted. No notification is sent.
- **Changing to `RESOLVED`.** `actions` is set to `["RECORD_ONLY"]` and `dismissReason` is cleared.
- **Changing to `DISMISSED`.** `actions` is cleared and `dismissReason` is set.
- **Other fields.** `resolvedAt` and `resolvedBy` are set to now and the acting admin. A `CHANGE_REPORT_DECISION` row is written.
- **Response 200:** `AdminReportDetailDto`.

| Status | Code | When |
|---|---|---|
| 404 | `common.notFound` | |
| 409 | `report.canceled` | The report is `CANCELED`. |
| 409 | `report.notClosed` | The report is `OPEN`. Use resolve or dismiss instead. |
| 409 | `report.decision.unchanged` | `status` equals the current status. |
| 400 | `report.decision.dismissReasonRequired` | `status` is `DISMISSED` and `dismissReason` is missing. |
| 400 | `report.decision.reasonRequired` | `reason` is missing or blank. |
| 400 | `common.validation.failed` | `status` is missing, or `reason` is longer than 500 characters. |
| 400 | `common.badRequest` | `status` is `OPEN` or `CANCELED`. |

### `PATCH /admin/api/reports/{id}/memo` (new): note only

- **Request:** `{ "memo": "max 1000" }`. A blank value or `null` clears the memo.
- **Behaviour.** This is allowed in every status, including `CANCELED`. It does not change the status and writes no log row.
- **Response 200:** `AdminReportDetailDto`.
- **Errors:** `common.notFound`, and `common.validation.failed` when the memo is too long.

### `GET /admin/api/reports/{id}/snapshot-photo` (new)

- **Response 200:** the profile photo copied when the report was created, with `Cache-Control: private, no-store`. The content type is detected from the file and falls back to `image/png`.
- **404** `common.notFound` when there is no snapshot, it was purged, or the file is missing.

### Removed

- `PATCH /admin/api/reports/{id}/status`: replaced by resolve, dismiss and decision.
- `DELETE /admin/api/reports/{id}/target`: replaced by `resolve` with `DELETE_CONTENT`.

### Reporter side (unchanged API)

- `GET /api/reports/me` keeps `MyReportDto`. No admin actions or reasons are exposed to the reporter.
- `POST /api/reports/{reportId}/cancel` withdraws the reporter's own `OPEN` report. Any other status is a 400 `report.cancel.notOpen`.

### Snapshot retention

- **When the copy is made.** When a `MEMBER` report is created and the member has a profile photo, the original photo file is copied to `{storageRoot}/REPORT_EVIDENCE/{reportId}/photo.png`. The copy keeps the original extension, so an older photo may not be a `.png`. A failed copy does not block the report.
- **Scheduler.** It runs daily at 03:10.
  - It selects reports whose status is not `OPEN`, whose `resolvedAt` is more than 180 days ago, and whose snapshot path is set.
  - It deletes the directory, clears the path and sets `snapshotPhotoPurgedAt`. The row and the text snapshot are kept.

## Notifications

These follow the `INQUIRY_ANSWERED` precedent: there is no actor, the payload is versioned, and unknown types fall back gracefully.

### `REPORT_REVIEWED` (new type)

- **Fields.** `referenceType` is `REPORT`, a new `NotificationReferenceType`. `referenceId` is the report UUID. `actorId` is `null`.
- **Payload, version 1:**

  ```json
  { "version": 1, "outcome": "RESOLVED" }
  ```

  `outcome` is `RESOLVED` or `DISMISSED`.
- **Click target:** `/support?tab=reports`. It is sent as the push `url`, and web and iOS should route there.
- **Copy:**

  | Outcome | Copy | APNs `loc-key` |
  |---|---|---|
  | `RESOLVED` | 신고하신 내용을 검토해 조치했습니다. | `notifications.items.reportReviewedResolved` |
  | `DISMISSED` | 검토했지만 조치할 사항을 찾지 못했습니다. | `notifications.items.reportReviewedDismissed` |
  | missing or unknown outcome | 신고하신 내용을 검토했습니다. | `notifications.items.reportReviewedFallback` |

  None of these keys has `loc-args`.
- **Frequency.** Each closed report sends one notification to its reporter. A deleted reporter, where `reporter` is null, gets none. Decision changes send none.

### `PROFILE_NAME_RESET` (new type)

- **Fields.** It is sent to the reported member when `RESET_NAME` runs. `referenceType` is `PROFILE`, a new `NotificationReferenceType`, so clients route it to the profile page and not to `/duty/{id}` as `MEMBER` would. `referenceId` is the member's own id, and `actorId` is `null`.
- **Payload, version 1:** `{ "version": 1 }`.
- **Click target:** `/member`, where the member can rename. It is sent as the push `url`.
- **APNs `loc-key`:** `notifications.items.profileNameReset`, with no args.
- **Copy:** "운영 정책에 따라 이름이 초기화되었습니다. 새 이름을 설정해 주세요."

## Members

### `GET /admin/api/members` (changed)

| Query | Type | Default | Notes |
|---|---|---|---|
| `q` | String | — | This replaces `keyword`, which is still accepted as an alias. It matches a name or email containing the text, case-insensitive. A numeric `q` also matches an exact `id`. |
| `sort` | `LAST_ACTIVE`, `JOINED` or `NAME` | `LAST_ACTIVE` | `JOINED` sorts by `id`. With `LAST_ACTIVE`, nulls always come last. |
| `direction` | `ASC` or `DESC` | `DESC` for `LAST_ACTIVE` and `JOINED`, `ASC` for `NAME` | The tie-breaker is `id DESC`. |
| `status` | `MemberStatus` | — | `ACTIVE`, `SUSPENDED` or `DELETION_PENDING`. |
| `loginMethod` | `EMAIL`, `KAKAO`, `NAVER` or `APPLE` | — | `EMAIL` means the member has an email and a password. SSO values mean a linked social account. |
| `hasTeam` | Boolean | — | |
| `activeWithinDays` | Int (1–365) | — | Matches `lastActiveAt >= now - N days`. Used by the 7일 and 30일 활성 stats. |
| `joinedSince` | LocalDate (`yyyy-MM-dd`) | — | Matches `createdDate >= that day 00:00` in Asia/Seoul. Used by 이번 주 신규. |
| `page` | Int | 0 | |
| `size` | Int (1–100) | 20 | |

**Response:** `Page<AdminMemberDto>`. The `tokens[]` array has been removed.

```json
{
  "id": 42,
  "name": "홍길동",
  "email": "a@b.c",
  "status": "ACTIVE",
  "teamId": 3,
  "teamName": "팀",
  "hasProfilePhoto": true,
  "profilePhotoVersion": 3,
  "loginMethods": ["EMAIL", "KAKAO"],
  "auxiliaryAccount": false,
  "serviceAdmin": false,
  "createdDate": "2026-03-10T09:00:00",
  "joinedBeforeSignupTracking": false,
  "lastLoginAt": "…",
  "lastActiveAt": "…",
  "activeSessionCount": 2
}
```

- **`loginMethods`.**
  - `EMAIL` is listed when the member has both an email and a password, followed by the linked SSO providers sorted by name.
  - It is empty for auxiliary accounts.
- **`joinedBeforeSignupTracking`.**
  - It is true when `createdDate` is the backfilled `V2.2.8` timestamp, meaning the member existed before signup dates were recorded.
  - Show "2026-03 이전 가입" instead of the date.
- **`lastLoginAt`** and **`lastActiveAt`** are `LocalDateTime | null`. Null is shown as "기록 없음".
- **`activeSessionCount`** is the number of valid, unexpired refresh tokens.

### `GET /admin/api/members/summary` (new)

```json
{
  "totalMembers": 120,
  "newThisWeek": 4,
  "newThisWeekSince": "2026-11-23",
  "active7Days": 50,
  "active30Days": 80,
  "suspended": 1,
  "deletionPending": 2
}
```

- **The week** starts on Monday 00:00 in Asia/Seoul. `newThisWeekSince` is that Monday, as a LocalDate.
- **`totalMembers`** counts every status.
- **Stat filters.** Each stat maps to a list filter:
  - `newThisWeek` → `joinedSince=newThisWeekSince`;
  - `active7Days` → `activeWithinDays=7`;
  - `active30Days` → `activeWithinDays=30`;
  - `suspended` → `status=SUSPENDED`;
  - `deletionPending` → `status=DELETION_PENDING`.

### `GET /admin/api/members/{id}` (changed): `AdminMemberDetailDto`

These fields are **kept**:

- `id`, `name`, `email`, `teamId`, `teamName`, `status`, `calendarVisibility`;
- `hasProfilePhoto`, `profilePhotoVersion`, `serviceAdmin`, `teamAdmin`, `teamManager`, `auxiliaryAccount`, `hasPassword`;
- `authProviders`, `createdDate`, `activeSessionCount`, `pushEnabledSessionCount`, `lastActiveAt`;
- `totalScheduleCount`, `totalTodoCount`, `friendCount`, `familyCount`.

`lastActiveAt` now comes from the `member.last_active_at` column.

These fields are **added**:

```json
{
  "loginMethods": ["EMAIL"],
  "canChangePassword": true,
  "joinedBeforeSignupTracking": false,
  "lastLoginAt": "…",
  "deletionRequestedAt": null,
  "deletionJob": { "id": 9, "status": "RETRY_WAIT", "attemptCount": 2, "createdAt": "2026-11-29T05:00:00Z", "completedAt": null },
  "reportsAgainst": { "totalCount": 3, "openCount": 1 },
  "managers": [ { "id": 5, "name": "관리자 회원" } ],
  "managedMembers": [ { "id": 6, "name": "피관리 회원" } ]
}
```

- **`deletionRequestedAt`** is a UTC `Instant` string, or `null`.
- **`canChangePassword`** is true when `email != null && password != null`. Hide the password action otherwise, which covers auxiliary and SSO-only accounts.
- **`deletionJob`** is `null` when no job exists.
  - `status` is one of `PENDING`, `PROCESSING`, `RETRY_WAIT`, `COMPLETED` or `FAILED`.
  - `createdAt` and `completedAt` are UTC `Instant` strings.
  - The existing retry endpoint is `POST /admin/api/account-deletions/{jobId}/retry`.
- **`reportsAgainst`** counts the reports whose `reportedMember` is this member. Link to `/admin/reports?reportedMemberId={id}`.

These fields are **removed**:

- `lastModifiedDate`, `upcomingScheduleCount`, `taggedScheduleCount`;
- `todoCount`, `inProgressTodoCount`, `doneTodoCount`, `overdueTodoCount`, `dueTodayTodoCount`, `dDays`;
- `pendingReceivedFriendRequestCount`, `pendingSentFriendRequestCount`;
- `managerCount`, `managedMemberCount`, `managerNames`, `managedMemberNames`: use `managers.length` and `managedMembers.length` instead;
- `totalNotificationCount`, `unreadNotificationCount`.

### `GET /admin/api/members/{id}/sessions` (new)

- **Query:** `page` (default 0) and `size` (default 5, max 100).
- **Response:** `Page<RefreshTokenDto>`, using the same DTO as the user-side session list. It includes only valid sessions, ordered by `lastUsed` descending with nulls last.

  ```json
  {
    "id": 12,
    "memberId": 42,
    "memberName": "홍길동",
    "validUntil": "…",
    "createdDate": "…",
    "lastUsed": "…",
    "remoteAddr": "1.2.3.4",
    "userAgent": { "os": "...", "browser": "...", "device": "..." },
    "clientType": "BROWSER",
    "isCurrentLogin": false
  }
  ```

- **`isCurrentLogin`** is true only for the acting admin's own current session. That session is protected.
- **404** when the member does not exist.

### `DELETE /admin/api/members/{id}/sessions/{sessionId}` (new)

- **Response:** `204 No Content`. It writes an `END_SESSION` row.

| Status | Code | When |
|---|---|---|
| 404 | `common.notFound` | The member or session does not exist, or the session belongs to another member. |
| 409 | `admin.session.current` | The session is the acting admin's current session. |

### `DELETE /admin/api/members/{id}/sessions` (new)

- **Response 200:** `{ "deletedCount": 3 }`.
- **Behaviour.** It ends every session of the member except the acting admin's current one. It writes one `END_ALL_SESSIONS` row, even when `deletedCount` is 0.

### `POST /admin/api/members/{id}/suspension` (changed)

- **Request:** `{ "reason": "required, not blank, max 500" }`.
- **Response:** `200` with an empty body, as before.
- **Logging.** It writes a `SUSPEND_MEMBER` row with the reason.
- **Already suspended.** It stays idempotent: it returns 200 and writes no new row.

| Status | Code | When |
|---|---|---|
| 400 | `admin.suspend.reasonRequired` | The body or reason is missing or blank. |
| 400 | `admin.suspend.reasonTooLong` | The trimmed reason is longer than 500 characters. |
| 403 | `admin.suspend.self` | The target is the acting admin. |
| 403 | `admin.suspend.admin` | The target is another service admin. |
| 409 | `member.suspend.deletionPending` | The member is `DELETION_PENDING`. This is unchanged. |
| 404 | `common.notFound` | |

### `DELETE /admin/api/members/{id}/suspension` (changed)

- **Behaviour.** It reinstates the member as before. It writes an `UNSUSPEND_MEMBER` row only when the member was `SUSPENDED`.
- **Response:** `200` with an empty body, as before.

### `GET /admin/api/members/{id}/actions` (new): 조치 이력

- **Query:** `page` (default 0) and `size` (default 20, max 100).
- **Response:** `Page<AdminActionLogDto>`, with rows whose `targetMember` is this member, newest first.

### `PUT /api/auth/password` (unchanged API)

- When an admin changes another member's password, a `CHANGE_PASSWORD` row is now written. All of that member's sessions still end.

### `GET /admin/api/refresh-tokens` (unchanged)

- It lists the valid refresh tokens of every member, most recently used first. It was kept for dev tooling; neither the web nor the iOS client calls it.

## Activity timestamps (M3)

- **`member.last_login_at`** is set on every successful login: password login and SSO login or signup. Impersonation and its restore are not logins.
- **`member.last_active_at`.**
  - It is set on login.
  - On token refresh, it is updated only when it is null or more than 1 hour older than now.
- **Writes.** Both columns are written with `UPDATE` statements that set only these columns, not by saving the member entity. A stale member row therefore cannot overwrite a concurrent change such as a suspension.
- **Backfill.** Existing rows were backfilled from refresh tokens: `last_active_at` is the latest `last_used` or `created_date`, and `last_login_at = MAX(created_date)`. Members with no tokens stay null.

## Schema notes (for reviewers)

- **`V2.2.60`** adds:
  - the `admin_action_log` table, with indexes on `(target_member_id, created_at)` and `(report_id, created_at)`;
  - the `content_report` columns `actions`, `dismiss_reason`, `snapshot_photo_path` and `snapshot_photo_purged_at`;
  - the `idx_content_report_target_status` index. `reported_member_id` is already indexed by its foreign key.
- **`V2.2.61`** adds `member.last_login_at` and `member.last_active_at`, the backfill, and an index on each column.
- **Deviation from `admin-moderation.md` R3.** There is no separate "snapshot name" column. `content_report.reported_member_name` already stores the member's name at report time, and the API exposes it as `reportedMemberName`.

## Changelog

- **2026-11-29:** Initial contract.
- **2026-11-29 (implementation pass):**
  - `POST /members/{id}/suspension` keeps returning `200` with an empty body, not `204`, so existing clients keep working.
  - Added `400 admin.suspend.reasonTooLong` for a trimmed reason longer than 500 characters.
  - `DELETE /members/{id}/sessions/{sessionId}` returns `204 No Content`.
  - `PROFILE_NAME_RESET` uses the new `NotificationReferenceType.PROFILE`, so clients route it to `/member` and not `/duty/{id}`.
  - `loginMethod=EMAIL` and the `EMAIL` entry in `loginMethods` mean the member has both an email and a password.
  - Activity timestamps: login means password or SSO login and signup; impersonation and restore are not logins. Both columns are written with column updates (see Activity timestamps).
  - Schema notes: `reported_member_id` is already indexed by its foreign key, so V2.2.60 adds only `idx_content_report_target_status`.
- **2026-12-22 (documentation corrections, no API change):**
  - The reporter's list is `GET /api/reports/me`, not `/api/reports/mine`.
  - Documented when `DELETE_CONTENT` checks the reported schedule version, when `reportedMember` is `null`, the paging limits, and the remaining validation errors.
