# Blue-green deployments

[CI/CD](../.github/workflows/gradle.yml) deploys only pushes to `main`. It serializes deployments and skips superseded commits. PRs and `stage` pushes run checks only. Eligible merged PRs get a [GitHub Release](../.github/workflows/release.yml) after deployment succeeds. Publishing one manually does not deploy it.

Follow the [release note guide](../frontend/src/releaseNotes/README.md) before marking a draft PR to `main` ready. A user-visible change requires exactly one entry. For a PR with no user-visible changes, apply `skip-release-note` to the draft and omit the entry. Dependabot-only dependency updates remain exempt. These exemptions skip the in-app note and GitHub Release, including manual retries. Builds and deployment still run.

On the production host, Caddy terminates HTTPS and forwards requests to `dutypark-router:80`. Nginx switches the web root and API slot together. Both versions share one host, MySQL instance and attachment store. Outages of those services still affect both versions.

The [infrastructure project](../deploy/docker-compose.infra.yml) (`dutypark`) runs MySQL and monitoring. The [rollout project](../deploy/docker-compose.deploy.yml) (`dutypark-rollout`) manages only `router`, `blue` and `green`. Install the infrastructure manifest manually after the legacy handoff. The [CI bundle](../deploy/scripts/package.sh) updates only rollout files. A migrated host needs neither a source checkout nor the [single-app configuration](../deploy/docker-compose.yml). Avoid blanket Compose `up`, `down` or `--remove-orphans` operations on production.

Each release stores the Python tools from `deploy/scripts/` under `scripts/deploy/` and the JAR from `backend/build/libs/` as `build/libs/dutypark.jar`. The host commands below use these release paths.

The uploader and `deploy.py` default to `$HOME/services/dutypark` on the production host. Run these examples as the SSH deployment account. For another location, set the GitHub Actions repository variable `DUTYPARK_DEPLOY_ROOT` to the absolute path and substitute that path in the examples. The repository variable applies only to CI. Pass `--root "$PWD"` from the deployment root for manual commands. The legacy bootstrap tool requires this flag.

## Before shipping a change

The candidate runs Flyway against the shared database **before** it receives traffic. Test the previous and candidate versions against the migrated schema. Add compatible columns first, migrate data and update readers and writers, then remove obsolete columns only after every rollback target can run without them. Schedule blocking DDL separately. Keep APIs compatible with installed iOS versions and open browser tabs.

PRs to `main` rehearse against the PR base. On a `main` push, the deploy job reads the active production SHA over SSH from `routing/state.json` or the legacy JAR. It builds that commit and rehearses the upgrade and rollback against the candidate bundle using disposable MySQL. The receiver checks the same SHA again under the host lock. If the active version changed, rerun the current deployment to rehearse against the new baseline.

For a [local rehearsal](../deploy/scripts/rehearse.sh), use a local Docker socket, Compose, Python 3.10+, curl and OpenSSL 1.1.1+. Run the following from the repository root. Omitting the previous JAR tests the switch using two copies of the current build.

```bash
(cd backend && ./gradlew bootJar)
(cd frontend && npm ci && npm run build)
python3 -m unittest discover -s deploy/tests

# Optional local copy of the CI bundle
bash deploy/scripts/package.sh dutypark.tar

# Routine rollout, induced verification failure and manual rollback
bash deploy/scripts/rehearse.sh backend/build/libs/*.jar frontend/dist /path/to/previous.jar

# Separate first-transition rehearsal with the full five-minute OAuth window
bash deploy/scripts/rehearse.sh --legacy backend/build/libs/*.jar frontend/dist /path/to/previous.jar
```

Both runs use the [rehearsal stack](../deploy/rehearsal/) and sample HTTPS requests for the API, HTML and a previous asset. The legacy run also exercises Caddy and Prometheus reloads, callback routing and the worker handoff.

## First transition from the single app

Skip this section for an existing blue-green deployment. During the transition keep the original Compose project running. It owns the database, monitoring and shared networks.

1. Verify [SSH host pinning and deployment secrets](deployment-security.md), current database and storage backups, console access and capacity for two apps.
2. In the deployment root, confirm the running `dutypark-app` matches `build/libs/dutypark.jar` and the live web root is `frontend/dist`. Check the existing `.env`, including `DOMAIN_NAME`, and HTTPS through Caddy on loopback. Both slots must use the same JWT secret and cookie settings.
3. Check Docker access, Python 3.10+, Compose and curl. Verify the external networks `dutypark_app`, `dutypark_db`, `dutypark_edge` and `dutypark_monitoring`. The application (UID 1000) must be able to write to `data/storage`, `data/logs/{blue,green}` and `coordination`.
4. Verify the deployment account can update the files mounted at `caddy:/etc/caddy/Caddyfile` and `dutypark-prometheus-1:/etc/prometheus/prometheus.yml` and write backups alongside them. Check the site's `reverse_proxy dutypark-nginx:80` and the `app:8080` Prometheus target. Keep the [receiver's](../deploy/scripts/receive.py) `TOOLS` paths free for symlinks. Leave `docker-compose.yml` and `.env` in place.
5. Push to `main` or retry the deployment of its current head. The first verified deployment starts the transition automatically.

[Bootstrap](../deploy/scripts/bootstrap.py) verifies the running JAR and points the new router at the existing app. It backs up the Caddy and Prometheus configs as sibling `.before-rollout` files, updates their bind mounts in place and reloads both services. The Grafana route stays intact. Successful preparation records `routing/legacy-ready`.

After the first switch, allow at least five minutes for Kakao and Naver callbacks with only the old `JSESSIONID` cookie. New flows use the shared JDBC `SESSION` cookie. If a browser starts another flow during this window and sends both cookies, the older callback can fail. Retry the sign-in or account link from the beginning. Both slots share new sessions on subsequent deployments.

During this window, bootstrap rechecks HTTPS every 15 seconds. On persistent failure it attempts to restore the legacy app after verifying its JAR and database access. On success it removes the temporary callback rule, disables restarts for the old app and stops it before handing off background work. Once this finishes, manual rollback becomes available only after a second successful rollout.

AI time parsing for schedules added through the new app stays in `WAIT` during the first five-minute handoff. The new worker picks up pending rows after activation. If the legacy app resumes serving requests, those rows may wait until the next successful deployment or legacy restart. Check the queue after recovery.

## Move a blue-green installation

1. Pause deployments and wait for uploads to finish. Hold an exclusive `flock` on `.deploy.lock` throughout the move. Preserve the lock inode on a local move or lock both roots. Resolve any `routing/pending.json` or legacy handoff [before moving](#recover-or-roll-back). Check the serving SHA and slot, the previous release and the target of `releases/.tools`.
2. Record running image IDs and save both app images outside the root. For the default image names, set `active` and `previous` from `routing/state.json` (`sha` and `previous`) and run `docker image save -o "$backup/apps.tar" "dutypark-app:$active" "dutypark-app:$previous"`. Omit the second image if no rollback target exists. Save or provision the matching infrastructure and router images too. Check compatibility with the destination architecture.
3. Drain traffic, stop the router and active app gracefully, then take a database dump and stop MySQL and monitoring. Keep the source offline. Back up the stopped database and attachments together. Copy the runtime tree with numeric owners, modes, timestamps, hard links and symlinks intact (for example, `rsync -aHAX --numeric-ids`). Include `.env`, `data`, `coordination`, `routing`, `web`, `releases` including hidden files, and all [tool links](../deploy/scripts/receive.py). Verify the copy and keep a protected backup. Preserve the separate Caddy configuration and TLS state, and account for scheduled backups outside the tree.
4. Copy [`deploy/docker-compose.infra.yml`](../deploy/docker-compose.infra.yml) to the restored root as `docker-compose.infra.yml`. When converting from the single-app manifest, copy the stopped Prometheus and Alertmanager volumes mounted at `/prometheus` and `/alertmanager` into `data/prometheus/storage` and `data/alertmanager/storage` respectively, preserving directory ownership. Keep the live Prometheus configuration and rules. Check every bind source before starting, especially `data/db`, `data/storage` and `data/grafana`. Restore a cold MySQL directory only with a compatible server and configuration.
5. On a new host, run `docker image load -i "$backup/apps.tar"` and create `dutypark_app` with `docker network create dutypark_app` if absent. Infrastructure creates `dutypark_db`, `dutypark_monitoring` and `dutypark_edge`. Use the restored root and the saved active SHA and slot. Start infrastructure first and verify the expected database contents before starting any worker.

```bash
root="$HOME/services/dutypark"
infra() {
  docker compose --project-directory "$root" --env-file "$root/.env" -f "$root/docker-compose.infra.yml" "$@"
}
rollout() {
  RELEASE_SHA="${active:?}" docker compose --project-directory "$root" --env-file "$root/.env" -f "$root/docker-compose.deploy.yml" "$@"
}
infra up -d --pull never --wait
# After verifying MySQL and coordination/active-slot, start only the recorded slot.
rollout up -d --no-build --pull never --wait "${slot:?}"
rollout exec -T "$slot" wget -qO- http://127.0.0.1:8080/actuator/health/readiness
# After readiness reports UP, restore the router.
rollout up -d --no-build --pull never router
```

Ensure Caddy joins `dutypark_edge` and routes to `dutypark-router:80`. [Verify locally](#verify-a-rollout) before opening traffic and resuming deployments. Confirm the previous image and web files are available for rollback. If the move fails, stop the destination workers before restarting the source. Reconcile any new writes, including background jobs, before switching back. Application rollback alone cannot reverse a data migration.

## Verify a rollout

The [deployment script](../deploy/scripts/deploy.py) checks the JAR identity, readiness and database-backed policy response before routing traffic. It validates the Nginx configuration, reloads the router and verifies HTTPS before retiring the previous slot. A failed post-switch check triggers restoration of the previous route.

Compare `/__release` and `routing/state.json` with the expected SHA. Use the host's `DOMAIN_NAME` for `domain`.

```bash
cd "$HOME/services/dutypark"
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

### Slack notifications

- Restarting the active slot sends shutdown and ready messages. Candidate readiness and normal retirement of the old slot are silent. The previous app may send one last shutdown message on the first rollout with this change.
- After verification, worker handoff and shutdown of the old slot, the host sends one success message showing the slot transition and a link to the deployed commit. Elapsed time covers slot preparation on the host through shutdown of the old slot, excluding CI and file transfer.
- A failed switch sends one alert, including any automatic recovery. Orange means the previous slot is active. Red means recovery is uncertain and needs investigation. CI, upload and preflight failures are outside this scope. Manual `rollback` and `recover` report their outcomes when they perform work.
- The deployment script uses the existing `SLACK_TOKEN` in the host’s `.env`. Rehearsals leave it blank and send nothing. Webhook failures produce a warning without changing the deployment result.

## Recover or roll back

- **Preparation failed.** Confirm the old application still serves HTTPS. If automatic restoration failed, compare both backups with the mounted files before restoring them in place. Preserve each bind mount's inode. Validate and reload the affected service before retrying CI. Manual preparation with installed tools requires `python3 scripts/deploy/bootstrap.py --root "$PWD" prepare --expected-sha "$ACTIVE_SHA"` from the deployment root, using the full 40-character SHA of the rehearsed legacy app.
- **A switch was interrupted.** CI stops if `routing/pending.json` exists. Keep both slots and the journal intact. From the deployment root, run `python3 scripts/deploy/deploy.py --root "$PWD" recover`. Before the `state.json` update this restores the previous route. After that update it finishes the handoff if HTTPS checks pass. If those checks fail, it attempts to restore the previous release. Verify the result before retrying CI or requesting another rollback.
- **Preparation succeeded but the candidate failed.** Check `routing/legacy-ready` and verify `/__release` still reports the legacy SHA. Retry the current deployment after addressing the error. The receiver reuses a staged SHA, so ship a new commit to change the bundle.
- **The first switch succeeded but `routing/state.json` still shows `legacy: true`.** Resolve shutdown or routing errors. If no switch is pending, run `python3 scripts/deploy/bootstrap.py --root "$PWD" finalize` from the deployment root.
- **The legacy container exited with code 137.** Automatic handoff remains blocked.
  1. Check for memory pressure or shutdown timeouts, review the legacy logs and reconcile unfinished jobs and external side effects.
  2. Verify the new release as above, confirm the OAuth window ended and check that `routing/legacy-oauth.conf` and `routing/pending.json` are absent.
  3. Run `docker inspect --format '{{.State.Status}} {{.State.ExitCode}} {{.HostConfig.RestartPolicy.Name}}' dutypark-app`. Proceed only if it prints `exited 137 no`.
  4. From the deployment root, run `python3 scripts/deploy/bootstrap.py --root "$PWD" finalize --acknowledge-exit-137`. Confirm `legacy` is now false and `coordination/active-slot` matches the serving slot. Retry CI for the current head.
- **A verified release later regressed.** Check that `previous` is set, its JAR, image, web files and `routing/previous.conf` are present, and the migrated database still supports that version. With no rollout in progress, run the command below, then repeat the verification against the previous SHA.

```bash
cd "$HOME/services/dutypark"
python3 scripts/deploy/deploy.py --root "$PWD" rollback
```

**Rollback reuses the previous local image and web build.** It cannot undo schema changes, writes, notifications or external API calls. If the previous release is incompatible, ship a compatible fix instead.

## Release cleanup

After a successful CI rollout and any legacy handoff, the receiver runs cleanup under the deployment lock. It skips cleanup if deployment fails, a switch is pending or state is inconsistent. Manual `rollback` and `recover` never run cleanup. Cleanup errors produce warnings and leave the deployment in place.

Cleanup keeps the active and previous releases and the target of `releases/.tools`. It removes older `releases/<sha>` directories only if the bundle is recognized and the directory name is a full 40-character hexadecimal SHA. For each candidate it targets only the matching `<repository>:<sha>` tag in the Compose app repository. If a running or stopped container uses the image, or tag removal fails, cleanup keeps the release.

Cleanup removes obsolete `web/<sha>` directories. It removes their shared files from `web/assets` only when no retained build needs them. Tabs left open across two or more deployments may need a refresh.

To preview cleanup without deleting anything, run `python3 -B scripts/deploy/cleanup.py --root "$PWD"` from the deployment root.
