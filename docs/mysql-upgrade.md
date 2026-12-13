# MySQL 8.0 to 9.7 LTS upgrade

MySQL 8.0 reached end of life in April 2026. Production moved from 8.0.43 to 9.7 LTS in place on
2026-12-13, following these steps; keep them for the next LTS upgrade and for rollback. An LTS series
cannot be skipped, so the data directory goes 8.0 → 8.4.13 → 9.7.4. Once a hop finishes, the data
directory cannot go back to an older version; rollback means restoring the backup from step 2.

A rehearsal on a copy of the local development database (8.0.45) passed both hops:

- the upgrade checker reported 0 errors per hop (only new-default warnings);
- each upgrade took a few seconds and row counts and `CHECK TABLE` were unchanged;
- Flyway validated every migration, and sign-in and the main API reads and writes worked.

On production (223 MB of data) each hop took about 15 seconds and the app was down for about two
minutes, backups included.

## Deploy order

Every push to `main` or `stage` overwrites `/dutypark/docker-compose.yml` with the repository copy
and runs `docker compose up -d app nginx`. That command also recreates the database container
when its configuration changed, and it did so on the 2026-12-13 deploy.

- Do not merge the compose change to `mysql:9.7.4` before the server is upgraded: the deploy would
  recreate the database container on the new image without a backup, and 8.0 cannot skip to 9.7.
- Merge it right after the server is upgraded: a deploy that still carries `mysql:8.0` would try to
  start 8.0 on the upgraded data directory, which fails.
- Do not push to `main` or `stage` during the window.

## 1. Check the server (no downtime)

Run on the server, in `/dutypark`. `docker compose` there picks up `/dutypark/.env`.

```bash
cd /dutypark
docker exec -it dutypark-db mysql -uroot -p -e "SELECT VERSION(); SELECT user, host, plugin FROM mysql.user;"
du -sh data/db
df -h /dutypark
cat data/my.cnf
docker network ls | grep db
docker pull mysql:8.4.13
docker pull mysql:9.7.4
```

- Every account should use `caching_sha2_password`. 9.x removed `mysql_native_password`; switch any
  account that still uses it before the upgrade.
- `data/my.cnf` should match the repository copy (character set settings only).
- The free disk space must hold a second copy of `data/db` plus the dump.
- Note the database network name (expected `dutypark_db`) for the checker commands below.

## 2. Back up (downtime starts)

```bash
cd /dutypark
mkdir -p backup
docker compose stop app
docker exec dutypark-db sh -c 'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --routines --triggers --events --set-gtid-purged=OFF --databases dutypark' > backup/dutypark-8.0-$(date +%F).sql
tail -1 backup/dutypark-8.0-$(date +%F).sql
```

The last line must be `-- Dump completed on …`. Then stop the server cleanly and copy its data
directory while it is stopped:

```bash
docker exec -it dutypark-db mysql -uroot -p -e "SET GLOBAL innodb_fast_shutdown = 0;"
docker compose stop -t 300 mysql
docker run --rm -v /dutypark/data:/src:ro -v /dutypark/backup:/dst mysql:8.4.13 cp -a /src/db /dst/db-8.0-$(date +%F)
```

`data/db` belongs to the container's `mysql` user, so the copy runs as root inside a container
instead of with `sudo`.

## 3. Upgrade checker for 8.4

Start 8.0 again for the checker, then run MySQL Shell from the 8.4 image on the database network:

```bash
docker compose start mysql
docker run --rm -it --network dutypark_db mysql:8.4.13 mysqlsh root@mysql:3306 -- util check-for-server-upgrade --target-version=8.4
```

Continue only with `Errors: 0`. The rehearsal had about 20 warnings, all `sysVarsNewDefaults`
(new default values), and a notice that root's `SET_USER_ID` privilege goes away; none need action.

## 4. 8.0 → 8.4.13

```bash
docker exec -it dutypark-db mysql -uroot -p -e "SET GLOBAL innodb_fast_shutdown = 0;"
docker compose stop -t 300 mysql
sed -i 's#image: mysql:8.0#image: mysql:8.4.13#' docker-compose.yml
docker compose up -d mysql
docker logs -f dutypark-db
```

Wait for `Server upgrade from '800xx' to '80413' completed` and `ready for connections`, then press
Ctrl-C and check:

```bash
docker exec -it dutypark-db mysql -uroot -p -e "SELECT VERSION(); CHECK TABLE dutypark.member, dutypark.duty, dutypark.schedule;"
```

## 5. Upgrade checker for 9.7, then 8.4.13 → 9.7.4

```bash
docker run --rm -it --network dutypark_db mysql:9.7.4 mysqlsh root@mysql:3306 -- util check-for-server-upgrade --target-version=9.7.4
docker exec -it dutypark-db mysql -uroot -p -e "SET GLOBAL innodb_fast_shutdown = 0;"
docker compose stop -t 300 mysql
sed -i 's#image: mysql:8.4.13#image: mysql:9.7.4#' docker-compose.yml
docker compose up -d mysql
docker logs -f dutypark-db
```

Wait for `Server upgrade from '80413' to '90704' completed` and `ready for connections`, then check
`SELECT VERSION();` as in step 4.

## 6. Start the app (downtime ends)

```bash
docker compose up -d app
docker logs -f dutypark-app
```

- Flyway should report `Schema \`dutypark\` is up to date`.
- Flyway also logs `Using MySQL 9.7 which is newer than the version Flyway has been verified with`.
  That warning is expected and harmless.
- Sign in on the site and open the calendar.

Then merge the repository change that pins `mysql:9.7.4` and adds the database healthcheck. Its
deploy restarts the database container once to add the healthcheck.

## Behavior changes to expect

- 9.7 turns on `gtid_mode` and `enforce_gtid_consistency` by default. New migrations must be
  GTID-safe: do not mix transactional and non-transactional tables in one statement or transaction.
- 8.4 and 9.7 change InnoDB defaults, such as `innodb_io_capacity`, change buffering and the
  adaptive hash index. `data/my.cnf` sets only the character set, so the new defaults apply. Watch
  memory use and response times after the upgrade.

## Rollback

On a failure in steps 4 to 6:

```bash
cd /dutypark
docker compose stop app mysql
docker run --rm -v /dutypark/data:/data -v /dutypark/backup:/backup mysql:8.4.13 sh -c 'mv /data/db /backup/db-failed && cp -a /backup/db-8.0-<date> /data/db'
sed -i 's#image: mysql:[0-9.]*#image: mysql:8.0#' docker-compose.yml
docker compose up -d mysql app
```

The dump from step 2 is a second fallback: restore it into a fresh 8.0 data directory with
`mysql -uroot -p < backup/dutypark-8.0-<date>.sql`.

## Local development database

`dutypark_dev_db/docker-compose.yml` pins `mysql:9.7.4` as well. An existing 8.0 data directory in
`dutypark_dev_db/data` must take the same two hops. Run `SET GLOBAL innodb_fast_shutdown = 0;`, stop
the container, then start it once on `mysql:8.4.13` and wait for `ready for connections`. Repeat the
same steps on `mysql:9.7.4`. A fresh data directory needs no steps.
