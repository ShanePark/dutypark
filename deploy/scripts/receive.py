"""Install a staged Actions archive from releases/.incoming-* under the host deployment root."""

import json
import os
import re
import sys
from pathlib import Path
from zipfile import ZipFile


TOOLS = (
    "scripts/deploy/deploy.py", "scripts/deploy/bootstrap.py",
    "scripts/deploy/cleanup.py", "scripts/deploy/cleanup_images.py", "scripts/deploy/cleanup_web.py",
    "data/nginx.deploy.conf", "data/legacy-oauth.conf", "data/prometheus/prometheus.deploy.yml",
    "docker-compose.deploy.yml", "docker-compose.app.yml",
)


def active_sha(root):
    # Also runs over stdin on hosts where no blue-green tooling is installed yet.
    if (root / "routing/pending.json").exists():
        raise RuntimeError("Interrupted deployment. Run deploy.py recover before retrying.")
    state = root / "routing/state.json"
    if state.exists():
        sha = json.loads(state.read_text())["sha"]
    else:
        with ZipFile(root / "build/libs/dutypark.jar") as jar:
            lines = jar.read("BOOT-INF/classes/git.properties").decode().splitlines()
        sha, = (line.split("=", 1)[1] for line in lines if line.startswith("git.commit.id="))
        ready = root / "routing/legacy-ready"
        if ready.exists() and ready.read_text().strip() != sha:
            raise RuntimeError("Prepared router does not match the legacy JAR")
    if not re.fullmatch("[0-9a-f]{40}", sha):
        raise RuntimeError("Invalid active commit")
    return sha


def select_tools(releases, sha):
    pending = releases / ".next-tools"
    pending.unlink(missing_ok=True)
    pending.symlink_to(sha)
    pending.replace(releases / ".tools")


def install(root, stage, sha):
    from deploy import jar_sha

    releases = root / "releases"
    release = releases / sha
    if stage.parent != releases or not stage.name.startswith(".incoming-"):
        raise RuntimeError("Invalid staging location")

    # Retrying a SHA reuses the original archive, even if the CI build was repeated.
    source = release if release.exists() else stage
    for name in (*TOOLS, "dist/index.html", "Dockerfile", ".dockerignore", "build/libs/dutypark.jar"):
        if not (source / name).is_file() or (source / name).is_symlink():
            raise RuntimeError(f"Invalid release file: {name}")
    if jar_sha(source / "build/libs/dutypark.jar") != sha:
        raise RuntimeError("Release SHA does not match JAR")
    if source == stage:
        stage.rename(release)

    # Stable links follow a single pointer. No partial tool update can become active.
    current = releases / ".tools"
    for name in TOOLS:
        path = root / name
        target = os.path.relpath(current / name, path.parent)
        path.parent.mkdir(parents=True, exist_ok=True)
        if not path.is_symlink() or os.readlink(path) != target:
            path.symlink_to(target)  # Refuse to overwrite host-managed files.
    previous = os.readlink(current) if current.is_symlink() else None
    select_tools(releases, sha)
    return previous


def receive(sha, expected):
    import bootstrap
    import cleanup
    import deploy

    if not re.fullmatch("[0-9a-f]{40}", sha):
        raise RuntimeError("Expected full commit SHA")
    root = Path.cwd()
    # The runner just checked main. Do not wait behind another server operation.
    with deploy.lock(root, blocking=False):
        if active_sha(root) != expected:
            raise RuntimeError("The active commit changed after rehearsal. Retry the deployment.")
        dep = deploy.Deployment(root)
        if dep.state().get("legacy"):
            bootstrap.finalize(dep)
        old_state = dep.state()
        prepared = (root / "routing/legacy-ready").exists()
        if not old_state and prepared and bootstrap.legacy_sha(root) != expected:
            raise RuntimeError("Running legacy app changed after preparation")
        previous = install(root, Path(__file__).resolve().parents[2], sha)
        try:
            if not old_state and not prepared:
                bootstrap.prepare(dep, expected)
            dep.run(sha)
            if dep.state().get("legacy"):
                bootstrap.finalize(dep)
        except BaseException:
            # An interrupted switch needs the version that wrote its recovery journal.
            if previous and not (root / "routing/pending.json").exists() and dep.state() == old_state:
                select_tools(root / "releases", previous)
            raise

        try:
            cleanup.run(dep, dry_run=False)
        except Exception as error:
            print(f"::warning::Post-deployment cleanup failed ({type(error).__name__}).")


if __name__ == "__main__":
    if len(sys.argv) == 1:
        print(active_sha(Path.cwd()))
    else:
        receive(*sys.argv[1:])
