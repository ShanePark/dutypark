"""Switch the web release and API together on one Compose host."""

import argparse
import fcntl
import hashlib
import http.client
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from contextlib import closing, contextmanager
from pathlib import Path
from zipfile import ZipFile


@contextmanager
def lock(root, blocking=True):
    with (root / ".deploy.lock").open("a") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX | (0 if blocking else fcntl.LOCK_NB))
        yield


def atomic_write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as tmp:
        tmp.write(text)
        tmp.flush()
        os.fchmod(tmp.fileno(), 0o644)
        os.fsync(tmp.fileno())
    os.replace(tmp.name, path)


def retry(check, timeout):
    deadline = time.monotonic() + timeout
    while True:
        try:
            return check()
        except (RuntimeError, ValueError, subprocess.SubprocessError):
            if time.monotonic() >= deadline:
                raise
            time.sleep(1)


def jar_sha(path):
    with ZipFile(path) as jar:
        properties = jar.read("BOOT-INF/classes/git.properties")
    match = re.search(rb"^git\.commit\.id=([0-9a-f]{40})\r?$", properties, re.M)
    if not match:
        raise RuntimeError("Missing git.commit.id in JAR")
    return match[1].decode()


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(chunk)
    return result.hexdigest()


def check_policies(body):
    response = json.loads(body)
    if not isinstance(response, dict) or not {"terms", "privacy"} <= response.keys():
        raise RuntimeError("Unexpected response from policies API")


def valid_target(slot, sha):
    return slot in ("blue", "green") and isinstance(sha, str) and re.fullmatch("[0-9a-f]{40}", sha) is not None


def commit_link(sha):
    return f"<https://github.com/ShanePark/dutypark/commit/{sha}|{sha[:7]}>"


class Deployment:
    def __init__(self, root):
        self.root = root.resolve()
        self.routing = self.root / "routing"
        self.web = self.root / "web"
        self.slot_file = self.root / "coordination/active-slot"
        self.state_path = self.routing / "state.json"
        self.pending = self.routing / "pending.json"
        self.active = self.routing / "active.conf"
        self.previous = self.routing / "previous.conf"
        self.sha = None
        env = (self.root / ".env").read_text()
        match = re.search(r"""^DOMAIN_NAME=[ \t]*["']?([A-Za-z0-9.-]+)["']?[ \t]*(?:#.*)?$""", env, re.M)
        if not match:
            raise RuntimeError("Missing or invalid DOMAIN_NAME in .env")
        self.domain = match[1]
        token = re.search(r"""^SLACK_TOKEN=[ \t]*(["']?)((?:[A-Za-z0-9_-]+/){2}[A-Za-z0-9_-]+)\1[ \t]*(?:#.*)?$""",
                          env, re.M)
        self.slack_token = token[2] if token else None
        self.port = os.environ.get("DUTYPARK_HTTPS_PORT", "443")
        self.routing.mkdir(exist_ok=True)
        self.slot_file.parent.mkdir(exist_ok=True)

    def state(self):
        return json.loads(self.state_path.read_text()) if self.state_path.exists() else {}

    def notify(self, operation, slot, sha, started, *, previous=None, failed=False, stopped=False):
        if not self.slack_token or not valid_target(slot, sha) or operation not in ("Deployment", "Rollback", "Recovery"):
            return
        if previous is not None and (not isinstance(previous, dict)
                                     or not valid_target(previous.get("slot"), previous.get("sha"))):
            return
        try:
            elapsed = f"⏱ {time.monotonic() - started:.0f}s"
            detail = f"`{slot}`  {commit_link(sha)}"
            color = "#e8a33d"
            if failed:
                detail = f"Target  {detail}"
                if previous:
                    title = f"🟠 {operation} failed · previous version active"
                    detail += f"\nActive  `{previous['slot']}`  {commit_link(previous['sha'])}"
                else:
                    title = f"🔴 {operation} failed · check required"
                    color = "#d64545"
            else:
                title = f"🟠 {operation} complete"
                if operation == "Deployment":
                    title, color = "🟢 Deployment complete", "#2eb886"
                if previous:
                    detail = f"`{previous['slot']}` → {detail}"
                if stopped:
                    title += " · candidate stopped"
                elif operation != "Recovery":
                    elapsed += " · Health check passed"
            attachment = {"title": title, "fallback": title, "color": color, "mrkdwn_in": ["text"],
                          "text": f"{detail}\n{elapsed}"}
            body = json.dumps({"username": "DutyPark", "icon_emoji": ":calendar:", "attachments": [attachment],
                               "unfurl_links": False, "unfurl_media": False})
            with closing(http.client.HTTPSConnection("hooks.slack.com", timeout=3)) as connection:
                connection.request("POST", f"/services/{self.slack_token}", body, {"Content-Type": "application/json"})
                response = connection.getresponse()
                if response.status == 200 and response.read(3) == b"ok":
                    return
        except Exception:
            # Exceptions may include the webhook path. Never log them or affect the rollout.
            pass
        print("::warning::Could not send deployment notification to Slack.")

    def compose(self, *args):
        return subprocess.check_output(
            ["docker", "compose", "--project-directory", self.root, "--env-file", self.root / ".env",
             "-f", self.root / "docker-compose.deploy.yml", *args],
            env={**os.environ, "RELEASE_SHA": self.sha}, timeout=15 if args[0] == "exec" else 600,
        )

    def get(self, path):
        address = f"{self.domain}:{self.port}"
        response = subprocess.check_output([
            "curl", "-q", "-fsS", "--max-time", "6", "--noproxy", "*",
            "--resolve", f"{address}:127.0.0.1", "-w", "\n%{http_code}", f"https://{address}{path}",
        ])
        body, _, status = response.rpartition(b"\n")
        if status != b"200":
            raise RuntimeError(f"Unexpected HTTP status for {path}: {status!r}")
        return body

    def publish(self, dist, sha=None):
        # Never mount the release directory (JAR, deployment tools) in the public server.
        target = self.web / (sha or self.sha)
        assets = self.web / "assets"
        assets.mkdir(parents=True, exist_ok=True)
        if not (dist / "index.html").is_file() or any(p.is_symlink() for p in dist.rglob("*")):
            raise RuntimeError("Invalid web distribution")
        if not target.exists():
            with tempfile.TemporaryDirectory(dir=self.web) as tmp:
                shutil.copytree(dist, Path(tmp) / "dist").rename(target)
        for source in dist.rglob("*"):
            if source.is_file() and (target / source.relative_to(dist)).read_bytes() != source.read_bytes():
                raise RuntimeError(f"Existing web release differs at {source.name}")
        for source in (target / "assets").rglob("*"):
            if source.is_file():
                shared = assets / source.relative_to(target / "assets")
                shared.parent.mkdir(parents=True, exist_ok=True)
                try:
                    os.link(source, shared)
                except FileExistsError:
                    if shared.read_bytes() != source.read_bytes():
                        raise RuntimeError(f"Conflicting immutable asset {source.name}")

    def verify(self, sha):
        if self.get("/__release").strip() != sha.encode():
            raise RuntimeError(f"Router did not serve release {sha}")
        check_policies(self.get("/api/policies/current"))
        html = (self.web / sha / "index.html").read_bytes()
        if self.get("/index.html") != html or self.get("/auth/login") != html:
            raise RuntimeError("Unexpected web release")
        asset = re.search(r"""["'](/assets/[\w.-]+\.js)["']""", html.decode())
        if not asset or self.get(asset[1]) != (self.web / sha / asset[1][1:]).read_bytes():
            raise RuntimeError("Unexpected JavaScript asset")

    def monitor(self, slot):
        targets = [{"targets": [f"{slot}:8080"], "labels": {"slot": slot}}]
        atomic_write(self.root / "data/prometheus/rules/active.json", json.dumps(targets) + "\n")

    def write_route(self, slot, destination=None):
        config = (self.root / "data/nginx.deploy.conf").read_text()
        for name, value in (("DOMAIN_NAME", self.domain), ("SLOT", slot), ("RELEASE_SHA", self.sha)):
            config = config.replace("$" + "{" + name + "}", value)
        atomic_write(destination or self.active, config)

    def reload(self, expected=None):
        def workers():
            command = "p=$(cat /var/run/nginx.pid); cat /proc/$p/task/$p/children"
            return set(self.compose("exec", "-T", "router", "sh", "-ec", command).split())

        def drained():
            if previous & workers():
                raise RuntimeError("Previous nginx workers are still draining")

        router = ("exec", "-T", "router", "nginx", "-c", "/etc/dutypark/active.conf")
        self.compose(*router, "-t")
        previous = workers()
        if not previous:
            raise RuntimeError("Cannot identify current nginx workers")
        self.compose(*router, "-s", "reload")
        if expected:
            retry(lambda: self.verify(expected), 12)
        retry(drained, 150)

    def start_slot(self, slot, *options):
        def ready():
            def get(path):
                return self.compose("exec", "-T", slot, "wget", "-qO-", "-T", "5",
                                    f"http://127.0.0.1:8080{path}")

            if json.loads(get("/actuator/health/readiness")).get("status") != "UP":
                raise RuntimeError("Candidate not ready")
            check_policies(get("/api/policies/current"))

        jar = self.root / "releases" / self.sha / "build/libs/dutypark.jar"
        self.compose("up", "-d", "--no-deps", "--no-build", "--pull", "never", *options, slot)
        retry(ready, 120)
        checksum = self.compose("exec", "-T", slot, "sha256sum", "/app/app.jar")
        if checksum.split()[0].decode() != digest(jar):
            raise RuntimeError("Running JAR does not match release")

    def start(self, slot, release, rollback):
        jar = release / "build/libs/dutypark.jar"
        if jar_sha(jar) != self.sha:
            raise RuntimeError("Release SHA does not match JAR")
        self.publish(release / "dist")
        for path in (self.root / "data/logs" / slot, self.root / "data/storage"):
            path.mkdir(parents=True, exist_ok=True)
        if not rollback:
            self.compose("build", slot)
        atomic_write(self.pending, json.dumps({"sha": self.sha, "slot": slot}))
        self.start_slot(slot)

    def finish(self, state):
        if not state["legacy"]:
            atomic_write(self.slot_file, state["slot"] + "\n")
        self.monitor(state["slot"])
        if state["previous"]:
            previous = json.loads(self.pending.read_text())["config"]
            atomic_write(self.previous, previous)
            retired = "green" if state["slot"] == "blue" else "blue"
            self.compose("stop", retired)
            try:
                status = json.loads(self.compose("ps", "--all", "--format", "json", retired))
                if status["ExitCode"] not in (0, 143):
                    print(f"::warning::{retired} exited with {status['ExitCode']}. Check unfinished jobs.")
            except (KeyError, TypeError, ValueError, subprocess.SubprocessError):
                print(f"::warning::Check {retired} shutdown manually. Exit status unavailable.")
        self.pending.unlink()

    def recover(self, *, report=True):
        if not self.pending.exists():
            return
        change = json.loads(self.pending.read_text())
        state = self.state()
        report = report and isinstance(change, dict) and valid_target(change.get("slot"), change.get("sha"))
        started = time.monotonic() if report else None
        try:
            restored = self._recover(change, state)
        except BaseException:
            if report:
                self.notify("Recovery", change["slot"], change["sha"], started, failed=True)
            raise
        if report:
            active = change.get("state") if restored else state
            if active == {}:
                self.notify("Recovery", change["slot"], change["sha"], started, stopped=True)
            elif isinstance(active, dict) and not active.get("legacy"):
                self.notify("Recovery", active.get("slot"), active.get("sha"), started)
        return restored

    def _recover(self, change, state):
        self.sha = change["sha"]
        # A crash after committing state.json can leave either slot stopped.
        committed = state.get("slot") == change["slot"]
        if committed:
            try:
                retry(lambda: self.verify(self.sha), 12)
            except (RuntimeError, ValueError, OSError, subprocess.SubprocessError):
                if not change["old_sha"]:
                    raise
                self.sha = change["old_sha"]
                if change["state"]:
                    self.start_slot(change["state"]["slot"], "--no-recreate")
            else:
                self.finish(state)
                return
        if change.get("config") is not None:
            atomic_write(self.active, change["config"])
            self.reload(change["old_sha"])
            state = change["state"]
            self.monitor(state.get("slot", "app"))
            if committed and state:
                atomic_write(self.slot_file, state["slot"] + "\n")
                if change["previous"]:
                    atomic_write(self.previous, change["previous"])
                atomic_write(self.state_path, json.dumps(state) + "\n")
            elif committed:
                self.state_path.unlink()
        elif "config" in change:
            self.compose("stop", "router")
            self.active.unlink(missing_ok=True)
        self.compose("stop", change["slot"])
        self.pending.unlink()
        return committed

    def run(self, sha):
        if self.recover() and sha is None:
            return  # Recovery already rolled back the committed deployment.
        state = self.state()
        if state.get("legacy"):
            raise RuntimeError("Finish legacy handoff before further deployments")
        rollback = sha is None
        self.sha = state.get("previous") if rollback else sha
        if not self.sha or not re.fullmatch("[0-9a-f]{40}", self.sha):
            raise RuntimeError("Missing or invalid deployment or rollback SHA")
        old_sha = state.get("sha")
        if state:
            if (state["slot"] not in ("blue", "green") or self.slot_file.read_text().strip() != state["slot"]
                    or not self.active.is_file() or self.get("/__release").strip() != old_sha.encode()):
                raise RuntimeError("Deployment state is inconsistent")
            if self.sha == old_sha:
                self.verify(old_sha)
                return
        elif self.slot_file.exists():
            raise RuntimeError("An active slot exists without deployment state")
        elif self.active.exists():
            old_sha = (self.routing / "legacy-ready").read_text().strip()
            if not (self.routing / "legacy-oauth.conf").is_file():
                raise RuntimeError("Legacy OAuth route is not ready")
            self.verify(old_sha)
            atomic_write(self.routing / "legacy.conf", self.active.read_text())
        elif any((self.root / path).exists() for path in ("build/libs/dutypark.jar", "frontend/dist/index.html")):
            raise RuntimeError("Existing installation requires bootstrap first")

        slot = "green" if state.get("slot") == "blue" else "blue"
        candidate = self.routing / "candidate.conf"
        if rollback:
            atomic_write(candidate, self.previous.read_text())
        else:
            self.write_route(slot, candidate)
        if old_sha:
            self.compose("exec", "-T", "router", "nginx", "-t", "-c", "/etc/dutypark/candidate.conf")
        change = {"sha": self.sha, "slot": slot, "old_sha": old_sha,
                  "state": state, "previous": self.previous.read_text() if state.get("previous") else None,
                  "config": self.active.read_text() if old_sha else None}
        operation = "Rollback" if rollback else "Deployment"
        started = time.monotonic()
        try:
            self._switch(change, candidate, rollback)
        except BaseException:
            previous = state if state and not os.path.lexists(self.pending) else None
            self.notify(operation, slot, change["sha"], started, previous=previous, failed=True)
            raise
        if state or not old_sha:  # The first legacy handoff still needs bootstrap.finalize().
            self.notify(operation, slot, self.sha, started, previous=state or None)
        print(f"Serving {self.sha} on {slot}")

    def _switch(self, change, candidate, rollback):
        slot, old_sha, state = change["slot"], change["old_sha"], change["state"]
        new = {"sha": self.sha, "slot": slot, "previous": state.get("sha"),
               "legacy": bool(old_sha and not state)}
        try:
            self.start(slot, self.root / "releases" / self.sha, rollback)
            atomic_write(self.pending, json.dumps(change))
            candidate.replace(self.active)
            if old_sha:
                self.reload(self.sha)
            else:
                self.compose("up", "-d", "--no-deps", "router")
                retry(lambda: self.verify(self.sha), 30)
            self.verify(self.sha)
            atomic_write(self.state_path, json.dumps(new) + "\n")
        except BaseException:
            self.recover(report=False)
            raise
        self.finish(new)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.home() / "services/dutypark")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("deploy").add_argument("sha")
    commands.add_parser("rollback")
    commands.add_parser("recover")
    args = parser.parse_args()
    with lock(args.root):
        deployment = Deployment(args.root)
        if args.command == "recover":
            deployment.recover()
        else:
            deployment.run(getattr(args, "sha", None))


if __name__ == "__main__":
    main()
