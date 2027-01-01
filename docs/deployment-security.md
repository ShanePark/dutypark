# Deployment security

## Before the first production push to main

The deploy job requires the `SSH_KNOWN_HOSTS` [GitHub Actions secret](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets). A missing entry or an unexpected server key stops deployment before any files are copied. Pull request builds do not need deployment secrets.

1. Use the hosting provider's trusted console to read the server's SSH **public host key**, for example `/etc/ssh/ssh_host_ed25519_key.pub`. Verify the host and key independently of the deployment connection. [OpenSSH explains why a live key scan alone cannot establish trust](https://man.openbsd.org/ssh-keyscan).
2. Store the verified public key in `SSH_KNOWN_HOSTS` under the fixed OpenSSH alias `dutypark-deploy`. For an Ed25519 key, replace `PUBLIC_KEY_BASE64` with its public key data.

   ```text
   dutypark-deploy ssh-ed25519 PUBLIC_KEY_BASE64
   ```

   CI runs [`bash deploy/scripts/upload.sh`](../deploy/scripts/upload.sh) from the repository root for both inspection and deployment. It uses this alias for every port. Set `SSH_IP`, `SSH_PORT`, `SSH_USER` and `SSH_PRIVATE_KEY` for the deployment account.

3. For a planned host key rotation, add the independently verified replacement on a separate line, deploy after the switch, then remove the old entry. Investigate unexpected mismatches before changing the secret.

## Production files

Review the [blue-green runbook](blue-green-deployment.md) before the first push to `main`. On a single-app host the deploy job reads the active production SHA, rehearses the upgrade and starts the one-time transition automatically. This changes the live Caddy and Prometheus configuration. Restrict write access to the deployment root, its parent directories, the proxy configuration and the deployment account to trusted operators.

- The GitHub Actions repository variable `DUTYPARK_DEPLOY_ROOT` defaults to the remote SSH account’s `$HOME/services/dutypark` when unset or empty. For an override, use a literal absolute path with no trailing slash. Each component may contain ASCII letters, digits, underscores, hyphens and dots but cannot start with a dot. See the [migration procedure](blue-green-deployment.md#move-a-blue-green-installation) before changing the path.
- Each release includes its own [Dockerfile](../backend/Dockerfile) and [`.dockerignore`](../backend/.dockerignore). Only the JAR enters the image. Keep the root `.env`, database files, logs, backups and keys outside the release and web directories. Limit `.env` to the deployment account (mode `0600`) and protect backup copies equally. Avoid printing interpolated Compose configuration in logs.
- The production router uses [`deploy/data/nginx.deploy.conf`](../deploy/data/nginx.deploy.conf). Preserve [request logging](logging.md), the public Actuator block and the framing and MIME protections for both `/index.html` and direct SPA routes. The original [single-app template](../deploy/data/nginx.conf) and [local template](../deploy/data/nginx.local.conf) serve the separate single-app configuration.

## Local configuration

For local backend development, start [development MySQL](../deploy/dev-db/docker-compose.yml) with `(cd deploy/dev-db && docker compose up -d)` from the repository root. From `backend/`, run `./gradlew bootRun --args='--spring.profiles.active=dev'` to load `backend/src/main/resources/application-dev.yml`. The development database uses port 3307 and stores its files in `deploy/dev-db/data/`.

Use [`deploy/.env.sample`](../deploy/.env.sample) for the separate application Compose stack. The deployment JAR excludes `application-*.yml`, `application-*.yaml`, `application-*.properties` and `spy.properties` from the resource root. Supply deployment settings through the environment or external configuration. Keep secrets out of the tracked web environment files and examples.

Git ignore rules do not remove previous commits or published artifacts. Enable [GitHub push protection](https://docs.github.com/en/code-security/concepts/secret-security/push-protection) for supported secret patterns. If a credential has been shared, revoke or rotate it and review access to the affected artifacts.
