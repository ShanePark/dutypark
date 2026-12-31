"""Preview cleanup of old rollout releases. Only the receiver applies cleanup."""

import argparse
import os
import re
import shutil
import sys
from pathlib import Path
from zipfile import BadZipFile

if __package__:
    from . import cleanup_images, cleanup_web, deploy, receive
else:
    import cleanup_images
    import cleanup_web
    import deploy
    import receive


SHA = re.compile("[0-9a-f]{40}")
JAR = "build/libs/dutypark.jar"


def regular(path):
    return path.is_file() and path.resolve() == path


def protected(dep, releases):
    # is_mount() misses bind mounts on the same filesystem.
    if sys.platform == "linux":
        for row in Path("/proc/self/mountinfo").read_bytes().splitlines():
            raw = re.sub(rb"\\([0-7]{3})", lambda m: bytes([int(m[1], 8)]), row.split()[4])
            mount = Path(os.fsdecode(raw))
            if mount.is_relative_to(releases) or mount.is_relative_to(dep.web):
                raise RuntimeError("Unexpected mount in deployment tree")
    if (releases.is_symlink() or releases.is_mount() or not releases.is_dir() or dep.web.is_mount()
            or not regular(dep.state_path) or not regular(dep.slot_file)
            or any(os.path.lexists(path) for path in (
                dep.pending, dep.routing / "legacy-ready", dep.routing / "legacy-oauth.conf"))):
        raise RuntimeError("Unsafe or unfinished deployment")
    state = dep.state()
    if (not isinstance(state, dict) or state.get("legacy") is not False or "previous" not in state
            or state.get("slot") not in ("blue", "green") or state["slot"] != dep.slot_file.read_text().strip()
            or not isinstance(dep.sha, str) or not SHA.fullmatch(dep.sha) or state.get("sha") != dep.sha
            or state["previous"] == dep.sha):
        raise RuntimeError("Inconsistent deployment state")

    tools = releases / ".tools"
    target = os.readlink(tools) if tools.is_symlink() else ""
    if not SHA.fullmatch(target) or not regular(releases / target / "scripts/deploy/deploy.py"):
        raise RuntimeError("Invalid deployment tools pointer")
    for name in receive.TOOLS:
        link = dep.root / name
        tool = releases / target / name
        if name.startswith("scripts/deploy/cleanup") and not os.path.lexists(tool) and not os.path.lexists(link):
            continue  # Previewing a host that predates cleanup.
        if not link.is_symlink() or not regular(tool) or link.resolve() != tool:
            raise RuntimeError("Unexpected deployment tool link")

    keep = {target}
    other = "green" if state["slot"] == "blue" else "blue"
    for sha, route, slot in ((dep.sha, dep.active, state["slot"]), (state["previous"], dep.previous, other)):
        if sha is None and not os.path.lexists(route):
            continue
        if (not isinstance(sha, str) or not SHA.fullmatch(sha) or not regular(route)
                or not regular(dep.web / sha / "index.html") or not regular(releases / sha / JAR)):
            raise RuntimeError("Invalid active or rollback release")
        config = route.read_text()
        if f'return 200 "{sha}";' not in config or f"default {slot}:8080;" not in config:
            raise RuntimeError("Route disagrees with deployment state")
        keep.add(sha)
    if dep.get("/__release").strip() != dep.sha.encode():
        raise RuntimeError("Live release differs from deployment state")
    return keep


def recognized(path):
    if path.is_symlink() or not path.is_dir() or path.is_mount():
        return False
    # Older archives shipped the standalone Compose file and predate cleanup tools.
    allowed = {*receive.TOOLS, "scripts/deploy/receive.py", ".dockerignore", "Dockerfile", JAR,
               "docker-compose.yml"}

    def check(folder):
        for entry in folder.iterdir():
            if entry.is_symlink() or entry.is_mount():
                return False
            relative = entry.relative_to(path)
            if entry.is_dir():
                if relative.parts[0] != "dist" and not any(relative in Path(f).parents for f in allowed):
                    return False
                if not check(entry):
                    return False
            elif not entry.is_file() or (relative.parts[0] != "dist" and str(relative) not in allowed):
                return False
        return True

    if not check(path) or not all((path / name).is_file() for name in (
            "Dockerfile", "dist/index.html", "scripts/deploy/receive.py")):
        return False
    try:
        return deploy.jar_sha(path / JAR) == path.name
    except (BadZipFile, FileNotFoundError, KeyError, RuntimeError):
        return False


def run(dep, *, dry_run: bool):
    """Called under the deployment lock after a successful handoff."""
    releases = dep.root / "releases"
    keep = protected(dep, releases)
    candidates = set()
    for path in releases.iterdir():
        if SHA.fullmatch(path.name) and path.name not in keep:
            if recognized(path):
                candidates.add(path.name)
            else:
                keep.add(path.name)
    keep.update(cleanup_images.clean(dep, candidates, dry_run=dry_run))
    for sha in sorted(candidates - keep):
        path = releases / sha
        if dry_run:
            print(f"Would remove {path}")
        else:
            shutil.rmtree(path)
            print(f"Removed {path}")
    cleanup_web.clean(dep, keep, dry_run=dry_run)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    root = parser.parse_args().root.resolve()
    if not all(regular(root / name) for name in (".deploy.lock", "routing/state.json", "coordination/active-slot")):
        raise RuntimeError("Expected an existing blue-green deployment")
    with deploy.lock(root, blocking=False):
        dep = deploy.Deployment(root)
        dep.sha = dep.state()["sha"]
        run(dep, dry_run=True)


if __name__ == "__main__":
    main()
