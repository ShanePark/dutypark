"""Remove obsolete rollout image tags while holding the deployment lock."""

import re
import subprocess


def docker(*args):
    return subprocess.check_output(["docker", *args], timeout=30).decode().splitlines()


def clean(dep, candidates: set[str], *, dry_run: bool) -> set[str]:
    """Return releases that must remain because their images are in use or removal failed."""
    slots = dep.compose("config", "--images", "blue", "green").decode().splitlines()
    if len(slots) != 2 or slots[0] != slots[1] or not slots[0].endswith(f":{dep.sha}"):
        raise RuntimeError("Cannot identify a shared rollout image repository")
    repository = slots[0].rsplit(":", 1)[0]
    if not repository or repository.startswith("-") or "@" in repository:
        raise RuntimeError("Invalid rollout image repository")

    images = {}
    for row in docker("image", "ls", "--no-trunc", "--format", "{{.Repository}}:{{.Tag}} {{.ID}}", repository):
        tag, image = row.split()
        if not re.fullmatch(r"sha256:[a-f0-9]{64}", image) or tag in images:
            raise RuntimeError("Invalid Docker image inventory")
        images[tag] = image

    # A container can use an alias or still refer to a tag that has been moved.
    containers = docker("container", "ls", "--all", "--quiet", "--no-trunc")
    used = set()
    if containers:
        rows = docker("container", "inspect", "--format", "{{.Image}} {{.Config.Image}}", *containers)
        if len(rows) != len(containers):
            raise RuntimeError("Incomplete Docker container inventory")
        for row in rows:
            image, tag = row.split()
            if not re.fullmatch(r"sha256:[a-f0-9]{64}", image):
                raise RuntimeError("Invalid Docker container image")
            used.update((image, tag))

    # A web root can outlive its release directory, so references are not limited to candidates.
    referenced = used | {tag for tag, image in images.items() if image in used}
    release_tag = re.compile(re.escape(repository) + r":([a-f0-9]{40})")
    protected = {match[1] for tag in referenced if (match := release_tag.fullmatch(tag))}
    for sha in sorted(candidates - protected):
        tag = f"{repository}:{sha}"
        if tag not in images:
            continue
        if dry_run:
            print(f"Would remove rollout image {sha}")
            continue
        try:
            docker("image", "rm", "--no-prune", tag)
            print(f"Removed rollout image {sha}")
        except (OSError, subprocess.SubprocessError):
            print(f"::warning::Could not remove rollout image {sha}. Keeping release.")
            protected.add(sha)
    return protected
