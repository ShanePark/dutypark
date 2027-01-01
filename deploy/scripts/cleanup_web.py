"""Retire published web builds and their exclusive assets under the deployment lock."""

import re
import shutil
import stat


def files(directory):
    if directory.is_mount():
        raise RuntimeError("Unexpected mount inside web directory")
    # Unlike a recursive glob, a failed scan must not hide a retained chunk.
    for path in directory.iterdir():
        mode = path.lstat().st_mode
        if stat.S_ISDIR(mode):
            yield from files(path)
        elif stat.S_ISREG(mode):
            yield path
        else:
            raise RuntimeError("Unexpected link or special file in a web build")


def clean(dep, keep: set[str], *, dry_run: bool):
    web = dep.web
    if not stat.S_ISDIR(web.lstat().st_mode) or web.is_mount():
        raise RuntimeError("Expected a real web directory")

    builds = []
    protected = set()
    candidates = {}
    shared = set()
    for path in web.iterdir():
        release = re.fullmatch("[0-9a-f]{40}", path.name)
        if not stat.S_ISDIR(path.lstat().st_mode):
            if release or path.name == "assets":
                raise RuntimeError("Unexpected web directory entry")
            continue
        if path.name == "assets":
            shared = {file.relative_to(path) for file in files(path)}
            continue
        contents = set(files(path))
        assets = path / "assets"
        chunks = {file.relative_to(assets): file for file in contents if file.is_relative_to(assets)}
        if not release or path.name in keep or path / "index.html" not in contents:
            protected.update(chunks)
        else:
            builds.append(path)
            candidates.update(chunks)

    # publish() only links the first copy. Later builds can share the URL but not the inode.
    obsolete = []
    for name in (shared & candidates.keys()) - protected:
        target = web / "assets" / name
        source = candidates[name]
        if target.samefile(source) or target.read_bytes() == source.read_bytes():
            obsolete.append(target)

    # Leave the source build available to identify assets on retry if unlink fails.
    action = "Would remove" if dry_run else "Removed"
    if obsolete:
        if not dry_run:
            for path in obsolete:
                path.unlink()
        print(f"{action} {len(obsolete)} shared web assets")
    for path in sorted(builds):
        if not dry_run:
            shutil.rmtree(path)
        print(f"{action} web release {path}")
