import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

if __package__:
    from . import cleanup_web, deploy
else:
    import cleanup_web
    import deploy


OLD, ACTIVE, PREVIOUS, EXTRA = (c * 40 for c in "abcd")


class CleanupWebTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / ".env").write_text("DOMAIN_NAME=test.local")
        self.dep = deploy.Deployment(self.root)
        self.web = self.dep.web
        self.assets = self.web / "assets"
        self.keep = {ACTIVE, PREVIOUS}
        self.publish(OLD, "old.js", "chunks/common.js", "rollback.css")
        self.publish(ACTIVE, "new.js", "chunks/common.js")
        self.publish(PREVIOUS, "previous.js", "rollback.css")

    def publish(self, sha, *files):
        dist = self.root / sha
        dist.mkdir()
        (dist / "index.html").write_text(sha)
        for name in files:
            asset = dist / "assets" / name
            asset.parent.mkdir(parents=True, exist_ok=True)
            asset.write_text(name)
        self.dep.publish(dist, sha)

    def test_removes_web_only_release_and_its_exclusive_assets(self):
        common = self.assets / "chunks/common.js"
        self.assertTrue(common.samefile(self.web / OLD / "assets/chunks/common.js"))
        self.assertFalse(common.samefile(self.web / ACTIVE / "assets/chunks/common.js"))
        (self.assets / "manual.txt").write_text("other")
        cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertFalse((self.web / OLD).exists())
        self.assertFalse((self.assets / "old.js").exists())
        for sha in self.keep:
            self.assertEqual(sha, (self.web / sha / "index.html").read_text())
        for name in ("chunks/common.js", "rollback.css", "new.js", "previous.js"):
            self.assertEqual(name, (self.assets / name).read_text())
        self.assertEqual("other", (self.assets / "manual.txt").read_text())

    def test_extra_protected_release_keeps_shared_paths_until_it_expires(self):
        self.publish(EXTRA, "tools.js", "old.js")
        cleanup_web.clean(self.dep, self.keep | {EXTRA}, dry_run=False)
        self.assertTrue((self.web / EXTRA).is_dir())
        self.assertEqual("old.js", (self.assets / "old.js").read_text())
        cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertFalse((self.web / EXTRA).exists())
        self.assertFalse((self.assets / "old.js").exists())

    def test_preserves_unrecognized_trees_and_replaced_shared_files(self):
        for name in (OLD[:12], OLD + "0", "z" * 40, "notes"):
            self.publish(name, "manual.js")
        (self.assets / "old.js").unlink()
        (self.assets / "old.js").write_text("other")
        cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertEqual("other", (self.assets / "old.js").read_text())
        self.assertFalse((self.web / OLD).exists())
        for name in (OLD[:12], OLD + "0", "z" * 40, "notes"):
            self.assertEqual(name, (self.web / name / "index.html").read_text())

    def test_dry_run_reports_candidates_without_changes(self):
        with patch("builtins.print") as output:
            cleanup_web.clean(self.dep, self.keep, dry_run=True)
        self.assertIn(OLD, str(output.call_args_list))
        self.assertTrue((self.web / OLD / "index.html").exists())
        self.assertTrue((self.assets / "old.js").is_file())

    def test_incomplete_build_is_not_removed_and_its_assets_are_protected(self):
        self.publish(EXTRA, "old.js")
        (self.web / EXTRA / "index.html").unlink()
        cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertTrue((self.web / EXTRA / "assets/old.js").is_file())
        self.assertTrue((self.assets / "old.js").is_file())

    def test_rejects_symlink_before_any_removal(self):
        for path in (self.web, self.assets, self.assets / "chunks", self.web / OLD,
                     self.web / OLD / "index.html", self.web / ACTIVE / "assets"):
            with self.subTest(path=path):
                target = self.root / "outside"
                path.rename(target)
                path.symlink_to(target)
                try:
                    with self.assertRaises(RuntimeError):
                        cleanup_web.clean(self.dep, self.keep, dry_run=False)
                finally:
                    path.unlink()
                    target.rename(path)
                self.assertTrue((self.web / OLD / "index.html").is_file())
                self.assertTrue((self.assets / "old.js").is_file())

    def test_failed_scan_leaves_builds_and_shared_files_untouched(self):
        iterdir = Path.iterdir

        def fail(path):
            if path == self.web / ACTIVE / "assets/chunks":
                raise PermissionError()
            return iterdir(path)

        with patch.object(Path, "iterdir", fail), self.assertRaises(PermissionError):
            cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertTrue((self.web / OLD).is_dir())
        self.assertTrue((self.assets / "old.js").exists())

    def test_mounts_are_not_traversed(self):
        for mount in (self.web / OLD, self.web / OLD / "assets/chunks", self.assets, self.web):
            with self.subTest(mount=mount):
                with patch.object(Path, "is_mount", lambda path: path == mount), self.assertRaises(RuntimeError):
                    cleanup_web.clean(self.dep, self.keep, dry_run=False)
                self.assertTrue((self.web / OLD / "assets/chunks/common.js").exists())
                self.assertTrue((self.assets / "old.js").exists())

    def test_nonstandard_build_can_still_protect_an_asset(self):
        self.publish("legacy", "old.js")
        cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertFalse((self.web / OLD).exists())
        self.assertTrue((self.assets / "old.js").exists())

    def test_failed_asset_cleanup_can_be_retried(self):
        with patch.object(Path, "unlink", side_effect=PermissionError), self.assertRaises(PermissionError):
            cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertTrue((self.web / OLD / "index.html").exists())
        cleanup_web.clean(self.dep, self.keep, dry_run=False)
        self.assertFalse((self.assets / "old.js").exists())
        self.assertFalse((self.web / OLD).exists())
