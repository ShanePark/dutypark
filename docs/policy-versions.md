# Policy versions

Terms of Service (`TERMS`), the Privacy Policy (`PRIVACY`) and the AI schedule parsing consent notice
(`AI_SCHEDULE_PARSING`) live in the `policy_version` table and are published only through Flyway migrations.

- Publish a change as a new row with a new `version` and `effective_date`. Never change the `content`, `version`
  or `effective_date` of a published row, and never delete one: `version` is the consent key (sign-up rejects outdated versions, and AI consent is recorded per version).
- Every new version must set both `content` (Korean) and `content_en` (English) in the same insert.
  `EnglishPolicyContentGuardTest` fails CI when a migration after `V2.2.64` inserts a policy version without
  `content_en`, or when the latest version of any policy type has no English body.
- The English body is a translation of the Korean body with the same markdown structure (title, headings, lists,
  tables, dates), plus this paragraph right after the title:
  "This English version is provided for convenience. If it differs from the Korean version, the Korean version prevails."
- Clients request `?locale=ko|en` on `GET /api/policies/current`, `GET /api/policies/{type}` and
  `GET|PUT /api/consents/ai-schedule-parsing`. A missing locale means Korean, and English falls back to Korean
  for versions without `content_en` (versions already superseded when `V2.2.64` translated the then-current ones).
