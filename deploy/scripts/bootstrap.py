"""One-time migration from the single application behind the existing Caddy."""

import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
import re
import subprocess
import time

if __package__:
    from .deploy import Deployment, atomic_write, check_policies, digest, jar_sha, lock, retry
else:
    from deploy import Deployment, atomic_write, check_policies, digest, jar_sha, lock, retry


LEGACY = os.environ.get("DUTYPARK_LEGACY_APP_CONTAINER", "dutypark-app")
CADDY = os.environ.get("DUTYPARK_CADDY_CONTAINER", "caddy")
PROMETHEUS = os.environ.get("DUTYPARK_PROMETHEUS_CONTAINER", "dutypark-prometheus-1")
OAUTH_TTL = 300  # WebOAuthService.STATE_TTL


def docker(*args):
    return subprocess.run(["docker", *args], capture_output=True, text=True,
                          check=True, timeout=210).stdout


def router_config(config, domain):
    """Only replace the verified site and directive. Fail closed on layout drift."""
    sites = list(re.finditer(rf"(?ms)^{re.escape(domain)}[ \t]+{{[ \t]*$.*?^}}", config))
    if len(sites) != 1:
        raise RuntimeError("Expected one Dutypark site block in Caddyfile")
    site = sites[0]
    replaced, count = re.subn(r"(?m)^([ \t]*reverse_proxy[ \t]+)dutypark-nginx:80([ \t]*)$",
                              r"\1dutypark-router:80\2", site.group())
    if count != 1:
        raise RuntimeError("Expected one legacy Dutypark upstream in Caddyfile")
    return config[:site.start()] + replaced + config[site.end():]


def prometheus_config(config, template):
    # Keep other server-local jobs, rules and settings intact.
    jobs = re.findall(r'(?m)^  - job_name: "spring-actuator"\n(?:^    .+\n)+', config)
    match = re.search(r"(?m)^    file_sd_configs:\n(?:^      .+\n)+", template)
    old = "    static_configs:\n      - targets: [ 'app:8080' ]\n"
    if (len(jobs) != 1 or jobs[0].count(old) != 1 or not match
            or "/etc/prometheus/rules/active.json" not in match.group()):
        raise RuntimeError("Unexpected Prometheus target configuration")
    return config.replace(jobs[0], jobs[0].replace(old, match.group()))


@contextmanager
def mounted_config(container, destination, transform, reload):
    mounts = json.loads(docker("inspect", "--format", "{{json .Mounts}}", container))
    source, = [Path(m["Source"]) for m in mounts
               if m["Destination"] == destination and m["Type"] == "bind"]
    backup = source.with_name(source.name + ".before-rollout")
    current = source.read_text()
    original = backup.read_text() if backup.exists() else current
    candidate = transform(original)
    if current not in (original, candidate) or docker("exec", container, "cat", destination) != current:
        raise RuntimeError(f"Unexpected {container} mount or config drift")
    if not backup.exists():
        with open(backup, "x", opener=lambda path, flags: os.open(path, flags, 0o600)) as f:
            f.write(original)
            f.flush()
            os.fsync(f.fileno())

    def write_and_reload(config):
        def check_mount():
            if docker("exec", container, "cat", destination) != config or source.read_text() != config:
                raise RuntimeError(f"{container} is not reading the updated mount")

        # Keep the bind mount's inode and allow file sharing to catch up before reload.
        if source.read_text() not in (original, candidate):
            raise RuntimeError(f"Unexpected {container} config drift")
        source.write_text(config)
        retry(check_mount, 10)
        reload()

    try:
        write_and_reload(candidate)
        yield
    except BaseException:
        write_and_reload(original)
        raise


def reload_caddy():
    for cmd in ("validate", "reload"):
        docker("exec", CADDY, "caddy", cmd, "--config", "/etc/caddy/Caddyfile")


def reload_prometheus():
    docker("exec", PROMETHEUS, "promtool", "check", "config", "/etc/prometheus/prometheus.yml")
    docker("kill", "--signal=HUP", PROMETHEUS)


def verify_monitoring():
    status = docker("exec", PROMETHEUS, "wget", "-qO-", "http://127.0.0.1:9090/api/v1/status/config")
    if "/etc/prometheus/rules/active.json" not in json.loads(status)["data"]["yaml"]:
        raise RuntimeError("Prometheus did not load the new scrape target")


def legacy_sha(root):
    jar = root / "build/libs/dutypark.jar"
    if digest(jar) != docker("exec", LEGACY, "sha256sum", "/app/app.jar").split()[0]:
        raise RuntimeError("Legacy JAR does not match the running application")
    return jar_sha(jar)


def prepare(dep, expected_sha):
    root = dep.root
    ready = root / "routing/legacy-ready"
    if dep.state_path.exists() or dep.pending.exists() or dep.slot_file.exists() or ready.exists():
        raise RuntimeError("First rollout requires no active or pending deployment")
    if not expected_sha or legacy_sha(root) != expected_sha:
        raise RuntimeError("Running legacy SHA does not match the rehearsed SHA")
    dep.sha = expected_sha
    dep.publish(root / "frontend/dist")
    atomic_write(root / "routing/legacy-oauth.conf", (root / "data/legacy-oauth.conf").read_text())
    dep.write_route("app")
    dep.monitor("app")
    dep.compose("up", "-d", "--no-deps", "--no-recreate", "router")

    def check_router():
        def get(path):
            return dep.compose("exec", "-T", "router", "wget", "-qO-", "http://127.0.0.1" + path)

        if get("/__release").decode().strip() != dep.sha:
            raise RuntimeError("The router is not serving the legacy application")
        check_policies(get("/api/policies/current"))

    retry(check_router, 30)
    template = (root / "data/prometheus/prometheus.deploy.yml").read_text()
    with mounted_config(PROMETHEUS, "/etc/prometheus/prometheus.yml",
                        lambda s: prometheus_config(s, template), reload_prometheus):
        retry(verify_monitoring, 15)
        with mounted_config(CADDY, "/etc/caddy/Caddyfile",
                            lambda s: router_config(s, dep.domain), reload_caddy):
            retry(lambda: dep.verify(dep.sha), 15)
            atomic_write(ready, dep.sha + "\n")


def restore_legacy(dep, old_sha, failed_slot):
    if dep.slot_file.exists() or legacy_sha(dep.root) != old_sha:
        raise RuntimeError("Legacy deployment changed during handoff")
    check_policies(docker("exec", LEGACY, "wget", "-qO-", "-T", "5",
                          "http://127.0.0.1:8080/api/policies/current"))
    routing = dep.root / "routing"
    atomic_write(routing / "legacy-oauth.conf", (dep.root / "data/legacy-oauth.conf").read_text())
    atomic_write(dep.active, (routing / "legacy.conf").read_text())
    dep.reload(old_sha)
    dep.monitor("app")
    dep.compose("stop", failed_slot)
    # Keep legacy-ready so the next push can deploy without changing Caddy again.
    dep.state_path.unlink()


def finalize(dep, *, acknowledge_exit_137=False):
    root = dep.root
    ready = root / "routing/legacy-ready"
    state = json.loads(dep.state_path.read_text())
    if (dep.pending.exists() or not ready.exists() or state.get("legacy") is not True
            or state.get("slot") not in ("blue", "green")):
        raise RuntimeError("Expected a completed first deployment awaiting legacy handoff")
    if dep.slot_file.exists() and dep.slot_file.read_text().strip() != state["slot"]:
        raise RuntimeError("Unexpected active worker slot")
    dep.sha = state["sha"]
    # The deployment commits its state only after old nginx workers drain.
    # Sessions created by those workers may still return from the OAuth provider.
    remaining = min(OAUTH_TTL, dep.state_path.stat().st_mtime + OAUTH_TTL - time.time())
    if acknowledge_exit_137:
        # Acknowledgement only applies to a previous stop. Never stop or reconfigure
        # a running container under an operator's acknowledgement of an earlier exit.
        if remaining > 0 or (root / "routing/legacy-oauth.conf").exists():
            raise RuntimeError("Legacy OAuth handoff is incomplete")
        dep.verify(dep.sha)
        status = docker("inspect", "--format",
                        "{{.State.Status}} {{.State.ExitCode}} {{.HostConfig.RestartPolicy.Name}}", LEGACY).strip()
        if status != "exited 137 no":
            raise RuntimeError(f"Expected legacy exit 137 with restarts disabled ({status})")
        return _enable_workers(dep, state, ready)
    try:
        while True:
            retry(lambda: dep.verify(dep.sha), 15)
            if remaining <= 0:
                break
            delay = min(remaining, 15)
            time.sleep(delay)
            remaining -= delay
        (root / "routing/legacy-oauth.conf").unlink(missing_ok=True)
        dep.reload()
        retry(lambda: dep.verify(dep.sha), 15)
    except (RuntimeError, OSError, ValueError, subprocess.SubprocessError):
        restore_legacy(dep, ready.read_text().strip(), state["slot"])
        raise
    docker("update", "--restart=no", LEGACY)
    docker("stop", "--time", "180", LEGACY)
    status = docker("inspect", "--format", "{{.State.Status}} {{.State.ExitCode}}", LEGACY).strip()
    if status not in ("exited 0", "exited 143"):
        raise RuntimeError(f"Check legacy worker termination before handing off jobs ({status})")
    _enable_workers(dep, state, ready)


def _enable_workers(dep, state, ready):
    atomic_write(dep.slot_file, state["slot"] + "\n")
    state["legacy"] = False
    atomic_write(dep.state_path, json.dumps(state) + "\n")
    ready.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", required=True, type=Path)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("prepare").add_argument("--expected-sha", required=True)
    commands.add_parser("finalize", allow_abbrev=False).add_argument(
        "--acknowledge-exit-137", action="store_true",
        help="Resume worker handoff after investigating a forced legacy stop and unfinished jobs",
    )
    args = parser.parse_args()
    with lock(args.root):
        deployment = Deployment(args.root)
        if args.action == "prepare":
            prepare(deployment, args.expected_sha)
        else:
            finalize(deployment, acknowledge_exit_137=args.acknowledge_exit_137)
