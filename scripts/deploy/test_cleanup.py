import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

if __package__:
    from . import cleanup, deploy, receive
else:
    import cleanup
    import deploy
    import receive


ACTIVE, PREVIOUS, TOOLS, OLD, IN_USE = (letter * 40 for letter in "abcde")


class CleanupTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        (self.root / ".deploy.lock").touch()
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\n")
        self.dep = deploy.Deployment(self.root)
        self.dep.sha = ACTIVE
        self.dep.slot_file.write_text("blue\n")
        self.dep.active.write_text(f'default blue:8080; return 200 "{ACTIVE}";')
        self.dep.previous.write_text(f'default green:8080; return 200 "{PREVIOUS}";')
        self.state = dict(slot="blue", sha=ACTIVE, previous=PREVIOUS, legacy=False)
        self.dep.state_path.write_text(json.dumps(self.state))
        self.releases = self.root / "releases"
        for sha in (ACTIVE, PREVIOUS, TOOLS, OLD, IN_USE):
            self.release(sha)
        receive.select_tools(self.releases, TOOLS)
        for name in receive.TOOLS:
            link = self.root / name
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(self.releases / ".tools" / name)
        self.live = self.mock(deploy.Deployment, "get", ACTIVE.encode())
        self.images = self.mock(cleanup.cleanup_images, "clean", {IN_USE})
        self.web = self.mock(cleanup.cleanup_web, "clean", None)

    def mock(self, obj, name, value):
        p = patch.object(obj, name, return_value=value)
        self.addCleanup(p.stop)
        return p.start()

    def release(self, sha):
        path = self.releases / sha
        for name in (*receive.TOOLS, "scripts/deploy/receive.py", ".dockerignore", "Dockerfile", "dist/index.html"):
            file = path / name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.touch()
        (path / "build/libs").mkdir(parents=True)
        with ZipFile(path / "build/libs/dutypark.jar", "w") as jar:
            jar.writestr("BOOT-INF/classes/git.properties", f"git.commit.id={sha}\n")
        self.dep.publish(path / "dist", sha)
        return path

    def test_keeps_active_previous_tools_and_container_references(self):
        cleanup.run(self.dep, dry_run=False)
        self.images.assert_called_once_with(self.dep, {OLD, IN_USE}, dry_run=False)
        self.assertFalse((self.releases / OLD).exists())
        keep = {ACTIVE, PREVIOUS, TOOLS, IN_USE}
        for sha in keep:
            self.assertTrue((self.releases / sha).is_dir())
        self.web.assert_called_once_with(self.dep, keep, dry_run=False)

    def assert_blocked(self):
        with self.assertRaises(RuntimeError):
            cleanup.run(self.dep, dry_run=False)
        self.images.assert_not_called()
        self.web.assert_not_called()
        self.assertTrue((self.releases / OLD).is_dir())

    def test_blocks_pending_or_legacy_transition_and_state_drift(self):
        for file in (self.dep.pending, self.dep.routing / "legacy-ready", self.dep.routing / "legacy-oauth.conf"):
            with self.subTest(file=file):
                file.touch()
                self.assert_blocked()
                file.unlink()
        for overrides in (dict(legacy=True), dict(previous="bad"), dict(previous=ACTIVE),
                          dict(sha=OLD), dict(slot="green")):
            with self.subTest(overrides=overrides):
                self.dep.state_path.write_text(json.dumps({**self.state, **overrides}))
                self.assert_blocked()
        self.dep.state_path.write_text(json.dumps(self.state))
        self.live.return_value = OLD.encode()
        self.assert_blocked()

    def test_blocks_missing_or_redirected_tool_release(self):
        tools = self.releases / ".tools"
        tools.unlink()
        self.assert_blocked()
        tools.symlink_to("f" * 40)
        self.assert_blocked()
        tools.unlink()
        (self.releases / TOOLS).rename(self.root / TOOLS)
        (self.releases / TOOLS).symlink_to(self.root / TOOLS)
        tools.symlink_to(TOOLS)
        self.assert_blocked()

    def test_blocks_redirected_release_root(self):
        self.releases.rename(self.root / "elsewhere")
        self.releases.symlink_to("elsewhere")
        self.assert_blocked()

    def test_blocks_stale_tool_link_and_mismatched_slot_configuration(self):
        self.dep.active.write_text(f'default green:8080; return 200 "{ACTIVE}";')
        self.assert_blocked()
        self.dep.active.write_text(f'default blue:8080; return 200 "{ACTIVE}";')
        tool = self.root / "docker-compose.deploy.yml"
        tool.unlink()
        self.assert_blocked()
        tool.symlink_to(self.releases / OLD / tool.name)
        self.assert_blocked()

    def test_blocks_linux_bind_mount_inside_release_or_web(self):
        for mount in (self.releases / OLD / "dist", self.dep.web / "assets"):
            with self.subTest(mount=mount), patch("sys.platform", "linux"), patch.object(
                    Path, "read_bytes", return_value=f"1 2 3:4 / {mount} rw - ext4 /disk rw".encode()):
                self.assert_blocked()

    def test_blocks_missing_or_redirected_rollback_web_root(self):
        rollback = self.dep.web / PREVIOUS
        rollback.rename(self.root / "elsewhere")
        self.assert_blocked()
        rollback.symlink_to(self.root / "elsewhere")
        self.assert_blocked()

    def test_docker_error_prevents_file_removal(self):
        self.images.side_effect = OSError("Docker unavailable")
        with self.assertRaises(OSError):
            cleanup.run(self.dep, dry_run=False)
        self.assertTrue((self.releases / OLD).is_dir())
        self.web.assert_not_called()

    def test_first_deploy_and_web_only_cleanup(self):
        self.dep.state_path.write_text(json.dumps({**self.state, "previous": None}))
        self.dep.previous.unlink()
        for sha in (PREVIOUS, IN_USE, OLD):
            (self.releases / sha).rename(self.root / sha)
        self.images.return_value = set()
        cleanup.run(self.dep, dry_run=False)
        self.web.assert_called_once_with(self.dep, {ACTIVE, TOOLS}, dry_run=False)

    def test_cli_wrong_root_does_not_create_files(self):
        target = self.root / "wrong"
        target.mkdir()
        with patch("sys.argv", ["cleanup.py", "--root", str(target)]), self.assertRaises(RuntimeError):
            cleanup.main()
        self.assertFalse(list(target.iterdir()))

    def test_only_deletes_recognized_real_releases_including_older_format(self):
        old = self.releases / OLD
        for script in old.glob("scripts/deploy/cleanup*.py"):
            script.unlink()
        (old / "docker-compose.yml").touch()
        for name in ("F" * 40, "f" * 39, ".incoming-test", "local"):
            (self.releases / name).mkdir()
        link = self.releases / ("1" * 40)
        link.symlink_to(self.releases / PREVIOUS)
        (self.releases / ("2" * 40)).touch()
        (self.release("3" * 40) / "backup").touch()
        (self.release("4" * 40) / "dist/extra").symlink_to(self.root)
        (self.release("5" * 40) / "build/libs/dutypark.jar").write_text("invalid")
        (self.release("6" * 40) / "dist/index.html").unlink()
        mounted = self.release("7" * 40) / "dist"
        before = set(self.releases.iterdir())
        with patch.object(Path, "is_mount", lambda path: path == mounted):
            cleanup.run(self.dep, dry_run=False)
        self.images.assert_called_once_with(self.dep, {OLD, IN_USE}, dry_run=False)
        self.assertEqual(set(self.releases.iterdir()), before - {old})
        self.assertTrue({str(i) * 40 for i in range(1, 8)} <= self.web.call_args.args[1])

    def test_cli_only_previews_under_lock(self):
        def check_lock(dep, candidates, *, dry_run):
            with self.assertRaises(BlockingIOError), deploy.lock(dep.root, blocking=False):
                self.fail("lock missing")
            self.assertTrue(dry_run)
            return {IN_USE}

        self.images.side_effect = check_lock
        with patch("sys.argv", ["cleanup.py", "--root", str(self.root)]), patch("builtins.print") as output:
            cleanup.main()
        self.assertIn(str(self.releases / OLD), str(output.call_args_list))
        self.assertTrue((self.releases / OLD).is_dir())
        self.assertTrue(self.web.call_args.kwargs["dry_run"])
        with patch("sys.argv", ["cleanup.py", "--root", str(self.root), "--apply"]), \
                patch("sys.stderr"), self.assertRaises(SystemExit):
            cleanup.main()
