import fcntl
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import ANY, patch
from zipfile import ZipFile

from deploy.scripts import deploy


OLD, NEW = "a" * 40, "b" * 40
OLD_LINK = f"<https://github.com/ShanePark/dutypark/commit/{OLD}|aaaaaaa>"
NEW_LINK = f"<https://github.com/ShanePark/dutypark/commit/{NEW}|bbbbbbb>"
POLICIES = b'{"terms":null,"privacy":null}'


class SlackNotificationTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        https = patch("http.client.HTTPSConnection")
        self.https = https.start()
        self.addCleanup(https.stop)
        self.connection = self.https.return_value
        self.response = self.connection.getresponse.return_value
        self.response.status = 200
        self.response.read.return_value = b"ok"

    def send(self, setting='SLACK_TOKEN="team/channel/key" # webhook'):
        (self.root / ".env").write_text(f"DOMAIN_NAME=test.local\n{setting}\n")
        with patch.object(deploy.time, "monotonic", return_value=42):
            deploy.Deployment(self.root).notify("Deployment", "green", NEW, 10)

    def test_initial_deployment_posts_only_one_slot_and_commit_link(self):
        with patch("builtins.print") as output:
            self.send()
        output.assert_not_called()
        self.https.assert_called_once_with("hooks.slack.com", timeout=3)
        method, path, body, headers = self.connection.request.call_args.args
        self.assertEqual((method, path), ("POST", "/services/team/channel/key"))
        self.assertEqual(headers["Content-Type"], "application/json")
        payload = json.loads(body)
        self.assertIs(payload["unfurl_links"], False)
        self.assertIs(payload["unfurl_media"], False)
        attachment, = payload["attachments"]
        self.assertEqual(attachment["title"], "🟢 Deployment complete")
        self.assertEqual(attachment["text"], f"`green`  {NEW_LINK}\n⏱ 32s · Health check passed")
        self.assertEqual(attachment["color"], "#2eb886")
        self.assertNotIn("team/channel/key", str(body))
        self.assertNotIn("test.local", str(body))
        self.connection.close.assert_called_once()

    def test_missing_blank_or_unsafe_webhooks_do_not_send(self):
        with patch.dict("os.environ", SLACK_TOKEN="ignored/ambient/token"):
            for setting in ("", "SLACK_TOKEN=", "SLACK_TOKEN='  '", "# SLACK_TOKEN=x/y/z",
                            "SLACK_TOKEN=https://invalid.example/a/b/c", "SLACK_TOKEN=a/../b"):
                self.send(setting)
        self.https.assert_not_called()

    def test_untrusted_state_cannot_reach_slack(self):
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\nSLACK_TOKEN=team/channel/key\n")
        dep = deploy.Deployment(self.root)
        dep.notify("Deployment", "green", NEW, 10, previous=["invalid"])
        dep.notify("<!channel>", "green", NEW, 10)
        for slot, sha in (("<!channel>", NEW), ("green", "bad"), ("blue", None), ("blue", OLD + "\n")):
            dep.notify("Recovery", slot, sha, 10)
            dep.notify("Deployment", "green", NEW, 10, previous={"slot": slot, "sha": sha}, failed=True)
        self.https.assert_not_called()

    def test_failure_identifies_the_attempted_target(self):
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\nSLACK_TOKEN=team/channel/key\n")
        dep = deploy.Deployment(self.root)
        with patch.object(deploy.time, "monotonic", return_value=42):
            dep.notify("Deployment", "green", NEW, 10, previous={"slot": "blue", "sha": OLD}, failed=True)
        attachment, = json.loads(self.connection.request.call_args.args[2])["attachments"]
        self.assertEqual(attachment["title"], "🟠 Deployment failed · previous version active")
        self.assertEqual(attachment["color"], "#e8a33d")
        self.assertEqual(attachment["text"], f"Target  `green`  {NEW_LINK}\nActive  `blue`  {OLD_LINK}\n⏱ 32s")

    def test_uncertain_failure_never_claims_an_active_slot(self):
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\nSLACK_TOKEN=team/channel/key\n")
        with patch.object(deploy.time, "monotonic", return_value=14):
            deploy.Deployment(self.root).notify("Recovery", "green", NEW, 10, failed=True)
        attachment, = json.loads(self.connection.request.call_args.args[2])["attachments"]
        self.assertEqual(attachment["title"], "🔴 Recovery failed · check required")
        self.assertEqual(attachment["color"], "#d64545")
        self.assertEqual(attachment["text"], f"Target  `green`  {NEW_LINK}\n⏱ 4s")

    def test_no_redirect_or_retry_and_no_secrets_in_warnings(self):
        for status, body in [(302, b"ok"), (403, b"team/channel/key"), (200, b"error"), (204, b"")]:
            with self.subTest(status=status), patch("builtins.print") as output:
                self.response.status = status
                self.response.read.return_value = body
                self.send()
                self.assertEqual(self.connection.request.call_count, 1)
                self.connection.reset_mock()
                output.assert_called_once()
                self.assertIn("::warning::", str(output.call_args))
                self.assertNotIn("team/channel/key", str(output.call_args))
        self.connection.request.side_effect = TimeoutError("team/channel/key")
        with patch("builtins.print") as output:
            self.send()
        output.assert_called_once()
        self.assertNotIn("team/channel/key", str(output.call_args))
        self.connection.close.assert_called_once()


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
        with patch.object(deploy.Deployment, "notify") as notify:
            self.run_release()
        notify.assert_called_once_with("Rollback", "blue", OLD, ANY, previous=ANY)
        self.assert_active("blue", OLD)
        for sha in (OLD, NEW):
            self.assertEqual(self.get(f"/assets/{sha}.js"), sha.encode())

    def test_switch_and_rollback_send_once_after_worker_handoff(self):
        self.run_release(OLD)
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\nSLACK_TOKEN=team/channel/key\n")
        for requested, title, transition in (
                (NEW, "🟢 Deployment complete", f"`blue` → `green`  {NEW_LINK}"),
                (None, "🟠 Rollback complete", f"`green` → `blue`  {OLD_LINK}")):
            with self.subTest(title=title), patch("http.client.HTTPSConnection") as https:
                connection = https.return_value
                response = connection.getresponse.return_value
                response.status = 200
                response.read.return_value = b"ok"
                snapshots = []
                connection.request.side_effect = lambda *args: snapshots.append(
                    (self.slot.read_text().strip(), (self.router.parent / "pending.json").exists()))
                with patch.object(deploy.time, "monotonic", side_effect=[10, 42]):
                    self.run_release(requested)
                connection.request.assert_called_once()
                self.assertEqual(snapshots, [("green" if requested else "blue", False)])
                attachment, = json.loads(connection.request.call_args.args[2])["attachments"]
                self.assertEqual(attachment["title"], title)
                self.assertEqual(attachment["text"], transition + "\n⏱ 32s · Health check passed")

    def test_webhook_failure_after_handoff_keeps_successful_deployment(self):
        self.run_release(OLD)
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\nSLACK_TOKEN=team/channel/key\n")
        with patch("http.client.HTTPSConnection", side_effect=TimeoutError("team/channel/key")) as https:
            with patch("builtins.print") as output:
                self.run_release(NEW)
        https.assert_called_once()
        self.assertNotIn("team/channel/key", str(output.call_args_list))
        self.assert_active("green", NEW)
        self.assertFalse((self.router.parent / "pending.json").exists())

    def test_failed_readiness_stops_candidate_without_touching_route(self):
        self.run_release(OLD)
        self.ops.clear()
        self.bad_slot = "green"
        with patch.object(deploy.Deployment, "notify") as notify, self.assertRaisesRegex(RuntimeError, "not ready"):
            self.run_release(NEW)
        notify.assert_called_once_with("Deployment", "green", NEW, ANY, previous=ANY, failed=True)
        self.assertEqual(notify.call_args.kwargs["previous"], json.loads(self.state.read_text()))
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
        with patch.object(deploy.Deployment, "notify") as notify, self.assertRaisesRegex(RuntimeError, "invalid config"):
            self.run_release(NEW)
        notify.assert_not_called()
        self.assert_active("blue", OLD)
        self.assertFalse(any(op[0] in ("build", "up", "stop") for op in self.ops))

    def test_recover_after_commit_finishes_worker_handoff(self):
        self.run_release(OLD)
        with patch.object(deploy.Deployment, "notify") as notify:
            with patch.object(deploy.Deployment, "finish", side_effect=RuntimeError), self.assertRaises(RuntimeError):
                self.run_release(NEW)
            notify.assert_called_once_with("Deployment", "green", NEW, ANY, previous=None, failed=True)
        self.assertEqual(self.slot.read_text(), "blue\n")
        with patch.object(deploy.Deployment, "notify") as notify:
            deploy.Deployment(self.root).recover()
        notify.assert_called_once_with("Recovery", "green", NEW, ANY)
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
        with patch.object(deploy.Deployment, "notify") as notify, self.assertRaises(RuntimeError):
            self.run_release(NEW)
        notify.assert_called_once_with("Deployment", "green", NEW, ANY, previous=ANY, failed=True)
        self.assertEqual(notify.call_args.kwargs["previous"], json.loads(self.state.read_text()))
        self.assert_active("blue", OLD)
        self.assertEqual(self.ops[-1], ("stop", "green"))
        self.assertNotIn(("stop", "blue"), self.ops)

    def test_failed_restoration_retains_both_slots_until_recovery_on_next_run(self):
        self.run_release(OLD)
        self.bad_api = NEW
        self.bad_reload = OLD
        with patch.object(deploy.Deployment, "notify") as notify, self.assertRaises(RuntimeError):
            self.run_release(NEW)
        notify.assert_called_once_with("Deployment", "green", NEW, ANY, previous=None, failed=True)
        self.assertFalse(any(op[0] == "stop" for op in self.ops))
        with patch.object(deploy.Deployment, "notify") as notify, self.assertRaises(RuntimeError):
            deploy.Deployment(self.root).recover()
        notify.assert_called_once_with("Recovery", "green", NEW, ANY, failed=True)
        self.bad_reload = None
        with patch.object(deploy.Deployment, "notify") as notify:
            self.run_release(OLD)
        notify.assert_called_once_with("Recovery", "blue", OLD, ANY)
        self.assert_active("blue", OLD)
        self.assertIn(("stop", "green"), self.ops)

    def test_no_notification_for_empty_recovery_same_version_or_invalid_sha(self):
        self.run_release(OLD)
        with patch.object(deploy.Deployment, "notify") as notify:
            deploy.Deployment(self.root).recover()
            self.run_release(OLD)
            with self.assertRaises(RuntimeError):
                self.run_release("invalid")
        notify.assert_not_called()

    def test_malformed_journal_does_not_mask_recovery_failure(self):
        dep = deploy.Deployment(self.root)
        dep.pending.write_text("{}")
        with patch.object(deploy.Deployment, "notify") as notify, self.assertRaisesRegex(KeyError, "sha"):
            dep.recover()
        notify.assert_not_called()
        self.assertEqual(dep.pending.read_text(), "{}")

    def test_webhook_timeout_does_not_mask_failed_switch(self):
        self.run_release(OLD)
        (self.root / ".env").write_text("DOMAIN_NAME=test.local\nSLACK_TOKEN=team/channel/key\n")
        self.bad_slot = "green"
        with patch("http.client.HTTPSConnection", side_effect=TimeoutError("team/channel/key")) as https:
            with self.assertRaisesRegex(RuntimeError, "not ready"), patch("builtins.print") as output:
                self.run_release(NEW)
        https.assert_called_once()
        output.assert_called_once()
        self.assertNotIn("team/channel/key", str(output.call_args))
        self.assert_active("blue", OLD)

    def prepare_legacy(self):
        self.router.parent.mkdir()
        self.router.write_text(f"test.local app {NEW}")
        (self.router.parent / "legacy-ready").write_text(NEW + "\n")
        (self.router.parent / "legacy-oauth.conf").touch()
        self.live = NEW
        deploy.Deployment(self.root).publish(self.root / "releases" / NEW / "dist", sha=NEW)

    def test_legacy_requires_explicit_handoff_before_next_deploy(self):
        self.prepare_legacy()
        with patch.object(deploy.Deployment, "notify") as notify:
            self.run_release(OLD)
        notify.assert_not_called()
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
