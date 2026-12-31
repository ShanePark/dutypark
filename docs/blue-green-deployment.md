# Blue-green deployments

[CI/CD](../.github/workflows/gradle.yml) deploys only pushes to `main`. It serializes deployments and skips superseded commits. PRs and `stage` pushes run checks only. Eligible merged PRs get a [GitHub Release](../.github/workflows/release.yml) after deployment succeeds. Publishing one manually does not deploy it.

On the production host, Caddy terminates HTTPS and forwards requests to `dutypark-router:80`. Nginx switches the web root and API slot together. Both versions share one host, MySQL instance and attachment store. Outages of those services still affect both versions.

**Keep the original Compose project running.** It owns MySQL, monitoring and the shared networks. On the production host, avoid blanket `docker compose up` or `down` commands. They can restart the old application and its background jobs or interrupt the database. The [rollout project](../docker-compose.deploy.yml) manages only `router`, `blue` and `green`. Local development keeps the [single-app configuration](../docker-compose.yml).

## Before shipping a change

The candidate runs Flyway against the shared database **before** it receives traffic. Test the previous and candidate versions against the migrated schema. Add compatible columns first, migrate data and update readers and writers, then remove obsolete columns only after every rollback target can run without them. Schedule blocking DDL separately. Keep APIs compatible with installed iOS versions and open browser tabs.

PRs to `main` rehearse against the PR base. On a `main` push, the deploy job reads the active production SHA over SSH from `routing/state.json` or the legacy JAR. It builds that commit and rehearses the upgrade and rollback against the candidate bundle using disposable MySQL. The receiver checks the same SHA again under the host lock. If the active version changed, rerun the current deployment to rehearse against the new baseline.

For a [local rehearsal](../scripts/deploy/rehearse.sh), use a built checkout, local Docker socket, Compose, Python 3.10+, curl and OpenSSL 1.1.1+. Omitting the previous JAR tests the switch using two copies of the current build.

```bash
# Routine rollout, induced verification failure and manual rollback
bash scripts/deploy/rehearse.sh build/libs/*.jar frontend/dist /path/to/previous.jar

# Separate first-transition rehearsal with the full five-minute OAuth window
bash scripts/deploy/rehearse.sh --legacy build/libs/*.jar frontend/dist /path/to/previous.jar
```

Both runs sample HTTPS requests for the API, HTML and a previous asset. The legacy run also exercises Caddy and Prometheus reloads, callback routing and the worker handoff.

## First transition from the single app

1. Verify [SSH host pinning and deployment secrets](deployment-security.md), current database and storage backups, console access and capacity for two apps.
2. In `/dutypark`, confirm the running `dutypark-app` matches `build/libs/dutypark.jar` and the live web root is `frontend/dist`. Check the existing `.env`, including `DOMAIN_NAME`, and HTTPS through Caddy on loopback. Both slots must use the same JWT secret and cookie settings.
3. Check Docker access, Python 3.10+, Compose and curl. Verify the external networks `dutypark_app`, `dutypark_db`, `dutypark_edge` and `dutypark_monitoring`. The application (UID 1000) must be able to write to `data/storage`, `data/logs/{blue,green}` and `coordination`.
4. Verify the deployment account can update the files mounted at `caddy:/etc/caddy/Caddyfile` and `dutypark-prometheus-1:/etc/prometheus/prometheus.yml` and write backups alongside them. Check the site's `reverse_proxy dutypark-nginx:80` and the `app:8080` Prometheus target. Keep the [receiver's](../scripts/deploy/receive.py) `TOOLS` paths free for symlinks. Leave `/dutypark/docker-compose.yml` and `.env` in place.
5. Push to `main` or retry the deployment of its current head. The first verified deployment starts the transition automatically.

[Bootstrap](../scripts/deploy/bootstrap.py) verifies the running JAR and points the new router at the existing app. It backs up the Caddy and Prometheus configs as sibling `.before-rollout` files, updates their bind mounts in place and reloads both services. The Grafana route stays intact. Successful preparation records `routing/legacy-ready`.

After the first switch, allow at least five minutes for Kakao and Naver callbacks with only the old `JSESSIONID` cookie. New flows use the shared JDBC `SESSION` cookie. If a browser starts another flow during this window and sends both cookies, the older callback can fail. Retry the sign-in or account link from the beginning. Both slots share new sessions on subsequent deployments.

During this window, bootstrap rechecks HTTPS every 15 seconds. On persistent failure it attempts to restore the legacy app after verifying its JAR and database access. On success it removes the temporary callback rule, disables restarts for the old app and stops it before handing off background work. Once this finishes, manual rollback becomes available only after a second successful rollout.

AI time parsing for schedules added through the new app stays in `WAIT` during the first five-minute handoff. The new worker picks up pending rows after activation. If the legacy app resumes serving requests, those rows may wait until the next successful deployment or legacy restart. Check the queue after recovery.

## Verify a rollout

The [deployment script](../scripts/deploy/deploy.py) checks the JAR identity, readiness and database-backed policy response before routing traffic. It validates the Nginx configuration, reloads the router and verifies HTTPS before retiring the previous slot. A failed post-switch check triggers restoration of the previous route.

Compare `/__release` and `routing/state.json` with the expected SHA. The host checkout can lag behind the delivered bundle. Use the host's `DOMAIN_NAME` for `domain`.

```bash
cd /dutypark
cat routing/state.json coordination/active-slot data/prometheus/rules/active.json
docker ps --filter label=com.docker.compose.project=dutypark-rollout
domain=dutypark.o-r.kr
check_dutypark() {
  curl -fsS --noproxy '*' --resolve "$domain:443:127.0.0.1" "https://$domain$1" "${@:2}"
}
check_dutypark /__release -w '\n'
check_dutypark /api/policies/current | python3 -c 'import json,sys; assert {"terms","privacy"} <= json.load(sys.stdin).keys()'
check_dutypark /auth/login -I
check_dutypark /.well-known/apple-app-site-association -I
```

Check that the active slot agrees with the Prometheus target and that `up{job="spring-actuator"}` recovers to 1. Inspect `data/logs/<slot>/` for startup and shutdown errors. Investigate any job warning about the retired slot's exit code for unfinished work. Confirm the public `/actuator/health/readiness` returns 404. Test a previously open tab and a sign-in spanning the switch.

The active slot uses shared file locks for scheduled work and rereads pending AI jobs. Keep the coordination directory on the same local filesystem and leave its lock files in place.

## Recover or roll back

- **Preparation failed.** Confirm the old application still serves HTTPS. If automatic restoration failed, compare both backups with the mounted files before restoring them in place. Preserve each bind mount's inode. Validate and reload the affected service before retrying CI. Manual preparation with installed tools requires `python3 scripts/deploy/bootstrap.py --root /dutypark prepare --expected-sha "$ACTIVE_SHA"` from `/dutypark`, using the full 40-character SHA of the rehearsed legacy app.
- **A switch was interrupted.** CI stops if `routing/pending.json` exists. Keep both slots and the journal intact. From `/dutypark`, run `python3 scripts/deploy/deploy.py --root /dutypark recover`. Before the `state.json` update this restores the previous route. After that update it finishes the handoff if HTTPS checks pass. If those checks fail, it attempts to restore the previous release. Verify the result before retrying CI or requesting another rollback.
- **Preparation succeeded but the candidate failed.** Check `routing/legacy-ready` and verify `/__release` still reports the legacy SHA. Retry the current deployment after addressing the error. The receiver reuses a staged SHA, so ship a new commit to change the bundle.
- **The first switch succeeded but `routing/state.json` still shows `legacy: true`.** Resolve shutdown or routing errors. If no switch is pending, run `python3 scripts/deploy/bootstrap.py --root /dutypark finalize` from `/dutypark`.
- **The legacy container exited with code 137.** Automatic handoff remains blocked.
  1. Check for memory pressure or shutdown timeouts, review the legacy logs and reconcile unfinished jobs and external side effects.
  2. Verify the new release as above, confirm the OAuth window ended and check that `routing/legacy-oauth.conf` and `routing/pending.json` are absent.
  3. Run `docker inspect --format '{{.State.Status}} {{.State.ExitCode}} {{.HostConfig.RestartPolicy.Name}}' dutypark-app`. Proceed only if it prints `exited 137 no`.
  4. From `/dutypark`, run `python3 scripts/deploy/bootstrap.py --root /dutypark finalize --acknowledge-exit-137`. Confirm `legacy` is now false and `coordination/active-slot` matches the serving slot. Retry CI for the current head.
- **A verified release later regressed.** Check that `previous` is set, its JAR, image, web files and `routing/previous.conf` are present, and the migrated database still supports that version. With no rollout in progress, run the command below, then repeat the verification against the previous SHA.

```bash
cd /dutypark
python3 scripts/deploy/deploy.py --root /dutypark rollback
```

**Rollback reuses the previous local image and web build.** It cannot undo schema changes, writes, notifications or external API calls. If the previous release is incompatible, ship a compatible fix instead.

Monitor disk space. Keep the release directory (`releases/<sha>`), web root (`web/<sha>`) and image (`dutypark-app:<sha>`) for the active, previous and pending releases. Preserve the `releases/.tools` target too. Remove older versions only when unreferenced and no deployment is running. Keep shared `web/assets` files long enough for old tabs and rollbacks in either direction. Avoid broad Docker pruning.
