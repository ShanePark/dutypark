# Server logging

Server logs serve two purposes: audit successful user actions and diagnose operational failures. Keep those records distinct so a failure message does not look like a completed action.

## Request correlation

`RequestLoggingFilter` generates a UUID for each request, exposes it in `X-Request-ID`, and places it in MDC while the request executes. Incoming request IDs are not trusted. `auditContext` includes the current request ID in JSON; after-commit helpers serialize it when the event is registered so later MDC changes cannot move an event to another request. Slack asynchronous diagnostics capture the originating ID explicitly. MDC is restored in `finally`.

Request logs use Spring's matched route pattern, never the raw URI or query string. If no route is available, the pattern is `<unmatched>`. Only the rejection warnings of `AdminAuthFilter` and `OriginCheckFilter` name the request path, without its query string. Handled REST failures expose only normalized application error codes and exception class names to the request logger. They do not alter the error response contract. Global unexpected-error diagnostics retain message-free stack frames and include request correlation.

The Nginx access log records the peer address, timestamp, method, status, response size, duration and upstream `X-Request-ID`. Use the ID to find the backend event. Keep request URLs and client headers out of this format. Nginx error logs and the external TLS proxy have separate settings.

## User actions

Use `Logger.auditEventAfterCommit` for completed actions and `Logger.auditChangeAfterCommit` for updates. Include the actor's ID and display name, target IDs and useful names, and the values that changed. If the actor is unknown, record it as `null`. For impersonation, include the effective actor ID/name and original actor ID when available. Derive audit context from values already needed or loaded by the business operation; never add database queries, transaction boundaries, external calls, filesystem metadata probes, eager/lazy relation traversal, or repeated collection traversal solely to enrich logs. Use IDs when names are unavailable. Change records omit unchanged and sensitive fields. When a transaction is active, success records are written only after commit.

Do not use email to identify an actor. Do not log passwords, tokens, provider credentials, cookies, authorization headers, API keys, proof/receipt credentials, social account identifiers, raw OAuth state/authorization codes, or other authentication secrets. Use `auditContext(fields)` for immediate warning and error context. It produces a single-line JSON object and filters exact sensitive field names after normalizing case and punctuation. Pass scalar values and explicit IDs. Never pass raw headers or embed secrets in free text.

## Operational diagnostics

Include the operation, relevant resource or task IDs, outcome, and exception type or cause type. Include provider status or allowlisted error codes when available. Avoid exception messages and stack traces when they can echo request or credential data.

AI time parsing logs include user-entered schedule text and the AI parser's response only when parsing fails, because they are needed to investigate the failure. A successful parse logs only the schedule ID, parsing generation, owner ID, date, parsed time, `hasTime`, and `result`. Serialize the context through `auditContext` so embedded newlines and control characters cannot create extra log records. Keep failure diagnostics correlated with the same IDs.

Preserve useful cleanup counts, API duration/status, and global request exception diagnostics. `ErrorDetectAdvisor` records the route pattern, exception types, and message-free stack frames. Keep those focused records rather than adding request bodies or generic entity dumps.
