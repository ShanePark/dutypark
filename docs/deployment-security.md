# Deployment security

## Before the next push to stage or main

The deploy job requires the `SSH_KNOWN_HOSTS` [GitHub Actions secret](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets). A missing entry or an unexpected server key stops deployment before any files are copied. Pull request builds do not need deployment secrets.

1. Use the hosting provider's trusted console to read the server's SSH **public host key**, for example `/etc/ssh/ssh_host_ed25519_key.pub`. Verify the host and key independently of the deployment connection. [OpenSSH explains why a live key scan alone cannot establish trust](https://man.openbsd.org/ssh-keyscan).
2. Store the verified public key in `SSH_KNOWN_HOSTS` under the fixed OpenSSH alias `dutypark-deploy`. For an Ed25519 key, replace `PUBLIC_KEY_BASE64` with its public key data.

   ```text
   dutypark-deploy ssh-ed25519 PUBLIC_KEY_BASE64
   ```

   SSH and SCP use this same alias for every port. Keep the destination hostname or IP address in `SSH_IP`, the port in `SSH_PORT` and the deployment login key in `SSH_PRIVATE_KEY`.

3. For a planned host key rotation, add the independently verified replacement on a separate line, deploy after the switch, then remove the old entry. Investigate unexpected mismatches before changing the secret.

## Server-managed files

The workflow transfers the application JAR, web build and Compose file. It leaves server-managed configuration in place. Before rollout, compare the following files with the copies under `/dutypark` and apply the changes while preserving local overrides.

- [`.dockerignore`](../.dockerignore) limits the Docker build context to `build/libs/*.jar`. Check that the server's Dockerfile uses the same input as the [repository Dockerfile](../Dockerfile).
- [`data/nginx.conf`](../data/nginx.conf) and [`data/nginx.local.conf`](../data/nginx.local.conf) define the [access log format](logging.md) and restrict framing of the web app to its own origin. Update the template selected by `NGINX_CONF_NAME` (default `nginx.conf`). Validate the rendered configuration with `nginx -t` on the Compose network. Recreate the Nginx container during rollout so it renders the updated template. Check both `/index.html` and a direct SPA route such as `/auth/login` for the framing and MIME headers.

## Local configuration

`bootRun` can load local profile files. The deployment JAR excludes `application-*.yml`, `application-*.yaml`, `application-*.properties` and `spy.properties` from the resource root. Supply deployment settings through the environment or external configuration. Keep secrets out of the tracked web environment files and examples.

Git ignore rules do not remove previous commits or published artifacts. Enable [GitHub push protection](https://docs.github.com/en/code-security/concepts/secret-security/push-protection) for supported secret patterns. If a credential has been shared, revoke or rotate it and review access to the affected artifacts.
