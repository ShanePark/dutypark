import fcntl
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

if __package__:
    from . import deploy
else:
    import deploy


OLD, NEW = "a" * 40, "b" * 40
POLICIES = b'{"terms":null,"privacy":null}'


class DeploymentTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = root = Path(temp.name)
        (root / ".env").write_text('DOMAIN_NAME="test.local"\n')
        (root / "data").mkdir()
        (root / "data/nginx.deploy.conf").write_text("${DOMAIN_NAME} ${SLOT} ${RELEASE_SHA}")
        self.router = root / "routing/active.conf"
        self.slot = root / "coordination/active-slot"
        self.state = root / "routing/state.json"
        self.metrics = root / "data/prometheus/rules/active.json"
        for sha in (OLD, NEW):
            release = root / "releases" / sha
            (release / "build/libs").mkdir(parents=True)
            with ZipFile(release / "build/libs/dutypark.jar", "w") as jar:
                jar.writestr("BOOT-INF/classes/git.properties", f"git.commit.id={sha}\n")
            (release / "dist/assets").mkdir(parents=True)
            (release / "dist/assets" / f"{sha}.js").write_text(sha)
            (release / "dist/index.html").write_text(f'<script src="/assets/{sha}.js"></script>')
        self.ops = []
        self.workers = 1
        self.live = None
        self.bad_api = self.bad_slot = self.bad_reload = None
        self.invalid_config = False
        self.exit_code = 143
        self.command = patch.object(deploy.Deployment, "compose", side_effect=self.compose)
        self.request = patch.object(deploy.Deployment, "get", side_effect=self.get)
        self.command.start()
        self.request.start()
        self.addCleanup(self.command.stop)
        self.addCleanup(self.request.stop)
        self.retry = patch.object(deploy, "retry", side_effect=lambda f, *a, **kw: f())
        self.retry.start()
        self.addCleanup(self.retry.stop)

    def compose(self, *args):
        self.ops.append(args)
        if args[0] == "ps":
            return json.dumps({"State": "exited", "ExitCode": self.exit_code}).encode()
        if args[:2] == ("exec", "-T"):
            if args[2] in ("blue", "green"):
                if args[3] == "sha256sum":
                    sha = OLD if args[2] == "blue" else NEW
                    jar = self.root / "releases" / sha / "build/libs/dutypark.jar"
                    return hashlib.sha256(jar.read_bytes()).hexdigest().encode()
                if args[2] == self.bad_slot:
                    return b'{"status":"DOWN"}'
                return POLICIES if args[-1].endswith("current") else b'{"status":"UP"}'
            if args[3] == "sh":
                return str(self.workers).encode()
            if "-t" in args and self.invalid_config:
                self.assertEqual(self.router.read_text(), f"test.local blue {OLD}")
                raise RuntimeError("invalid config")
        if (args[0] == "up" and args[-1] == "router") or "reload" in args:
            self.live = self.router.read_text().split()[-1]
            self.workers += 1
            if self.live == self.bad_reload:
                raise RuntimeError("reload failed")
        return b""

    def get(self, path):
        if path == "/__release":
            return self.live.encode()
        if path == "/api/policies/current":
            return b"{}" if self.bad_api == self.live else POLICIES
        if path.startswith("/assets/"):
            return (self.root / "web" / path[1:]).read_bytes()
        return (self.root / "web" / self.live / "index.html").read_bytes()

    def run_release(self, sha=None):
        deploy.Deployment(self.root).run(sha)

    def assert_active(self, slot, sha):
        self.assertEqual(self.slot.read_text(), slot + "\n")
        self.assertEqual(self.live, sha)
        self.assertEqual(self.router.read_text(), f"test.local {slot} {sha}")
        self.assertEqual(json.loads(self.state.read_text())["sha"], sha)
        self.assertEqual(json.loads(self.metrics.read_text())[0]["targets"], [f"{slot}:8080"])

    def test_fresh_deploy_switch_and_manual_rollback_preserve_both_asset_sets(self):
        self.run_release(OLD)
        self.assert_active("blue", OLD)
        self.ops.clear()
        self.run_release(NEW)
        self.assert_active("green", NEW)
        self.assertIn(("stop", "blue"), self.ops)
        self.assertFalse(any(op[0] == "up" and op[-1] != "green" for op in self.ops))
        (self.root / "data/nginx.deploy.conf").write_text("changed template")
        self.run_release()
        self.assert_active("blue", OLD)
        for sha in (OLD, NEW):
            self.assertEqual(self.get(f"/assets/{sha}.js"), sha.encode())

    def test_failed_readiness_stops_candidate_without_touching_route(self):
        self.run_release(OLD)
        self.ops.clear()
        self.bad_slot = "green"
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assert_active("blue", OLD)
        self.assertIn(("stop", "green"), self.ops)
        self.assertFalse(any("reload" in op for op in self.ops))

    def test_wrong_running_jar_never_receives_traffic(self):
        self.run_release(OLD)
        with patch.object(deploy, "digest", return_value="bad"), self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assert_active("blue", OLD)
        self.assertNotIn(("stop", "blue"), self.ops)

    def test_stale_live_route_cannot_recreate_an_active_slot(self):
        self.run_release(OLD)
        self.live = NEW
        self.ops.clear()
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assertFalse(self.ops)

    def test_invalid_config_rejected_before_active_file_changes(self):
        self.run_release(OLD)
        self.ops.clear()
        self.invalid_config = True
        with self.assertRaisesRegex(RuntimeError, "invalid config"):
            self.run_release(NEW)
        self.assert_active("blue", OLD)
        self.assertFalse(any(op[0] in ("build", "up", "stop") for op in self.ops))

    def test_recover_after_commit_finishes_worker_handoff(self):
        self.run_release(OLD)
        with patch.object(deploy.Deployment, "finish", side_effect=RuntimeError), self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assertEqual(self.slot.read_text(), "blue\n")
        deploy.Deployment(self.root).recover()
        self.assert_active("green", NEW)
        self.assertIn(("stop", "blue"), self.ops)

    def test_failed_committed_release_restores_stopped_slot_and_previous_rollback(self):
        self.run_release(OLD)
        self.run_release(NEW)
        with patch.object(Path, "unlink", side_effect=RuntimeError("interrupted")), self.assertRaises(RuntimeError):
            self.run_release()
        self.assert_active("blue", OLD)
        self.assertIn(("stop", "green"), self.ops)
        self.ops.clear()
        self.bad_api = OLD
        self.run_release()
        self.assertTrue(any(op[0] == "up" and "--no-recreate" in op and op[-1] == "green" for op in self.ops))
        self.assert_active("green", NEW)
        self.assertEqual(json.loads(self.state.read_text())["previous"], OLD)
        self.bad_api = None
        self.run_release()
        self.assert_active("blue", OLD)

    def test_forced_stop_warns_but_does_not_block_next_release(self):
        self.run_release(OLD)
        self.exit_code = 137
        with patch("builtins.print") as output:
            self.run_release(NEW)
        self.assertTrue(any("::warning::" in str(call) and "137" in str(call) for call in output.call_args_list))
        self.assert_active("green", NEW)
        self.assertFalse((self.router.parent / "pending.json").exists())

    def test_blank_sha_does_not_trigger_rollback(self):
        self.run_release(OLD)
        self.run_release(NEW)
        with self.assertRaisesRegex(RuntimeError, "SHA"):
            self.run_release("")
        self.assert_active("green", NEW)

    def test_invalid_public_json_after_switch_rolls_back_before_candidate_stop(self):
        self.run_release(OLD)
        self.bad_api = NEW
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assert_active("blue", OLD)
        self.assertEqual(self.ops[-1], ("stop", "green"))
        self.assertNotIn(("stop", "blue"), self.ops)

    def test_failed_restoration_retains_both_slots_until_recovery_on_next_run(self):
        self.run_release(OLD)
        self.bad_api = NEW
        self.bad_reload = OLD
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assertFalse(any(op[0] == "stop" for op in self.ops))
        self.bad_reload = None
        self.run_release(OLD)
        self.assert_active("blue", OLD)
        self.assertIn(("stop", "green"), self.ops)

    def prepare_legacy(self):
        self.router.parent.mkdir()
        self.router.write_text(f"test.local app {NEW}")
        (self.router.parent / "legacy-ready").write_text(NEW + "\n")
        (self.router.parent / "legacy-oauth.conf").touch()
        self.live = NEW
        deploy.Deployment(self.root).publish(self.root / "releases" / NEW / "dist", sha=NEW)

    def test_legacy_requires_explicit_handoff_before_next_deploy(self):
        self.prepare_legacy()
        self.run_release(OLD)
        self.assertFalse(self.slot.exists())
        self.assertTrue(json.loads(self.state.read_text())["legacy"])
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assertEqual(self.live, OLD)

    def test_failure_after_first_commit_returns_to_legacy_without_worker_handoff(self):
        self.prepare_legacy()
        with patch.object(deploy.Deployment, "finish", side_effect=RuntimeError), self.assertRaises(RuntimeError):
            self.run_release(OLD)
        self.bad_api = OLD
        deploy.Deployment(self.root).recover()
        self.assertFalse(self.slot.exists())
        self.assertFalse(self.state.exists())
        self.assertEqual(self.live, NEW)
        self.assertEqual(self.router.read_text(), f"test.local app {NEW}")
        self.assertTrue((self.router.parent / "legacy-ready").exists())
        self.assertIn(("stop", "blue"), self.ops)

    def test_missing_legacy_bootstrap_does_not_start_a_second_stack(self):
        (self.root / "build/libs").mkdir(parents=True)
        (self.root / "build/libs/dutypark.jar").touch()
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assertFalse(self.ops)

    def test_reject_wrong_jar_before_build(self):
        with ZipFile(self.root / "releases" / OLD / "build/libs/dutypark.jar", "w") as jar:
            jar.writestr("BOOT-INF/classes/git.properties", f"git.commit.id={NEW}\n")
        with self.assertRaises(RuntimeError):
            self.run_release(OLD)
        self.assertFalse(self.ops)

    def test_refuse_asset_name_collision(self):
        self.run_release(OLD)
        (self.root / "releases" / NEW / "dist/assets" / f"{OLD}.js").write_text("different")
        with self.assertRaises(RuntimeError):
            self.run_release(NEW)
        self.assert_active("blue", OLD)
        self.assertEqual(self.get(f"/assets/{OLD}.js"), OLD.encode())

    def test_lock_excludes_concurrent_releases(self):
        with deploy.lock(self.root), (self.root / ".deploy.lock").open() as other:
            with self.assertRaises(BlockingIOError):
                fcntl.flock(other, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaises(BlockingIOError), deploy.lock(self.root, blocking=False):
                self.fail("second lease acquired")


if __name__ == "__main__":
    unittest.main()
