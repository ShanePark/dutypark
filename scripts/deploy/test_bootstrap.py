import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch
from zipfile import ZipFile

if __package__:
    from . import bootstrap
else:
    import bootstrap


OLD, NEW = "a" * 40, "b" * 40
CADDY = """# Test config
test.local {
    handle_path /grafana/* {
        reverse_proxy grafana:3000
    }
    reverse_proxy dutypark-nginx:80
}
another.local {
    reverse_proxy dutypark-nginx:80
}
"""


class BootstrapTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = root = Path(temp.name)
        for path in ("routing", "coordination", "build/libs", "data/prometheus", "frontend/dist"):
            (root / path).mkdir(parents=True)
        self.dep = Mock(root=root, domain="test.local", active=root / "routing/active.conf",
                        state_path=root / "routing/state.json",
                        pending=root / "routing/pending.json", slot_file=root / "coordination/active-slot")
        self.ready = root / "routing/legacy-ready"
        self.override = root / "routing/legacy-oauth.conf"
        self.old = root / "build/libs/dutypark.jar"
        with ZipFile(self.old, "w") as jar:
            jar.writestr("BOOT-INF/classes/git.properties", f"git.commit.id={OLD}\n")
        (root / "data/legacy-oauth.conf").write_text("~callback app:8080;\n")
        self.caddy = root / "Caddyfile"
        self.caddy.write_text(CADDY)
        self.prometheus = root / "data/prometheus/prometheus.yml"
        self.prometheus.write_text('  - job_name: "spring-actuator"\n    static_configs:\n      - targets: [ \'app:8080\' ]\n')
        self.new_prometheus = self.prometheus.with_name("prometheus.deploy.yml")
        self.new_prometheus.write_text('  - job_name: "spring-actuator"\n    file_sd_configs:\n      - files: ["/etc/prometheus/rules/active.json"]\n')
        self.dep.compose.side_effect = lambda *args: OLD.encode() if args[-1].endswith("/__release") else b'{"terms":null,"privacy":null}'
        self.commands = []
        self.real_retry = bootstrap.retry
        for name, method in (("docker", self.docker), ("retry", lambda f, *a: f())):
            p = patch.object(bootstrap, name, side_effect=method)
            p.start()
            self.addCleanup(p.stop)

    def docker(self, *args):
        self.commands.append(args)
        if args[0] == "inspect" and "Mounts" in " ".join(args):
            return json.dumps([{"Source": str(path), "Destination": dst, "Type": "bind"} for path, dst in (
                (self.caddy, "/etc/caddy/Caddyfile"), (self.prometheus, "/etc/prometheus/prometheus.yml"))])
        if "cat" in args:
            return (self.caddy if args[-1].endswith("Caddyfile") else self.prometheus).read_text()
        if "sha256sum" in args:
            return hashlib.sha256(self.old.read_bytes()).hexdigest() + "  /app/app.jar"
        if args[-1].endswith("/api/policies/current"):
            return '{"terms":null,"privacy":null}'
        if args[-1].endswith("/api/v1/status/config"):
            return json.dumps({"data": {"yaml": self.prometheus.read_text()}})
        if args[0] == "inspect":
            return "exited 143"
        return ""

    def test_prepare_cli_requires_expected_sha_before_taking_lock(self):
        result = subprocess.run([sys.executable, bootstrap.__file__, "--root", self.root, "prepare"],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("--expected-sha", result.stderr)
        self.assertFalse((self.root / ".deploy.lock").exists())

    def test_prepare_refuses_a_missing_or_different_rehearsed_sha(self):
        for sha in (None, "", OLD[:7], NEW):
            with self.subTest(sha=sha), self.assertRaisesRegex(RuntimeError, "SHA"):
                bootstrap.prepare(self.dep, sha)
        self.dep.publish.assert_not_called()
        self.assertFalse(self.ready.exists())
        self.assertFalse(self.override.exists())

    def test_prepare_refuses_a_different_running_jar(self):
        with patch.object(bootstrap, "docker", return_value="different  /app/app.jar"):
            with self.assertRaisesRegex(RuntimeError, "running application"):
                bootstrap.prepare(self.dep, OLD)
        self.dep.publish.assert_not_called()

    def test_prepare_requires_no_live_rollout(self):
        for path in (self.dep.state_path, self.dep.pending, self.dep.slot_file, self.ready):
            path.touch()
            with self.subTest(path=path), self.assertRaises(RuntimeError):
                bootstrap.prepare(self.dep, OLD)
            path.unlink()
        self.assertFalse(self.commands)

    def test_unknown_caddy_target_is_rejected(self):
        with self.assertRaises(RuntimeError):
            bootstrap.router_config(CADDY.replace("dutypark-nginx", "custom", 1), "test.local")

    def test_unrelated_monitoring_job_cannot_be_retargeted(self):
        other_job = self.prometheus.read_text().replace("spring-actuator", "some-other-service")
        with self.assertRaises(RuntimeError):
            bootstrap.prometheus_config(other_job, self.new_prometheus.read_text())

    def test_server_local_prometheus_jobs_are_preserved(self):
        existing = Path(__file__).resolve().parents[2] / "data/prometheus/prometheus.yml"
        template = existing.with_name("prometheus.deploy.yml").read_text()
        extra = '  - job_name: "private"\n    static_configs:\n      - targets: [ "private:8080" ]\n'
        self.assertEqual(bootstrap.prometheus_config(existing.read_text() + extra, template), template + extra)

    def test_preparation_switches_only_one_site_in_place_without_stopping_legacy(self):
        inodes = [p.stat().st_ino for p in (self.caddy, self.prometheus)]
        bootstrap.prepare(self.dep, OLD)
        self.assertEqual(self.caddy.read_text(), CADDY.replace("dutypark-nginx", "dutypark-router", 1))
        self.assertEqual(self.prometheus.read_text(), self.new_prometheus.read_text())
        self.assertEqual(inodes, [p.stat().st_ino for p in (self.caddy, self.prometheus)])
        self.dep.verify.assert_called_with(OLD)
        self.assertTrue(self.override.exists())
        self.assertEqual(self.ready.read_text().strip(), OLD)
        self.assertFalse(self.dep.slot_file.exists())
        self.assertFalse(any(cmd[0] == "stop" for cmd in self.commands))

    def test_probe_failure_rolls_back_both_mounted_configs(self):
        old_prometheus = self.prometheus.read_text()
        self.dep.verify.side_effect = RuntimeError("bad response")
        with self.assertRaisesRegex(RuntimeError, "bad response"):
            bootstrap.prepare(self.dep, OLD)
        self.assertEqual(self.caddy.read_text(), CADDY)
        self.assertEqual(self.prometheus.read_text(), old_prometheus)
        self.assertFalse(self.ready.exists())
        self.assertTrue(any("reload" in cmd for cmd in self.commands))
        self.dep.verify.side_effect = None
        bootstrap.prepare(self.dep, OLD)
        self.assertTrue(self.ready.exists())
        self.assertEqual((self.root / "Caddyfile.before-rollout").read_text(), CADDY)

    def test_recovery_does_not_overwrite_an_operator_edit(self):
        (self.root / "Caddyfile.before-rollout").write_text(CADDY)
        edited = CADDY + "# operator edit\n"
        self.caddy.write_text(edited)
        with self.assertRaises(RuntimeError):
            bootstrap.prepare(self.dep, OLD)
        self.assertEqual(self.caddy.read_text(), edited)
        self.assertFalse(self.ready.exists())

    def test_bind_mount_waits_for_candidate_and_restored_content_before_reload(self):
        reads = iter([CADDY, CADDY, "new", "new", CADDY])
        observed, reloaded = [], []

        def docker(*args):
            if "cat" not in args:
                return self.docker(*args)
            observed.append(next(reads))
            return observed[-1]

        with patch.object(bootstrap, "docker", side_effect=docker), \
                patch.object(bootstrap, "retry", self.real_retry), patch.object(bootstrap.time, "sleep") as sleep:
            with self.assertRaisesRegex(RuntimeError, "failed probe"):
                with bootstrap.mounted_config("caddy", "/etc/caddy/Caddyfile", lambda _: "new",
                                              lambda: reloaded.append(observed[-1])):
                    raise RuntimeError("failed probe")
        self.assertEqual(reloaded, ["new", CADDY])
        self.assertEqual(sleep.call_count, 2)
        self.assertEqual(self.caddy.read_text(), CADDY)

    def test_permanent_mount_mismatch_prevents_reload_even_during_restore(self):
        reads = iter([CADDY, "stale", "stale", "stale", "stale"])
        reload = Mock()
        with patch.object(bootstrap, "docker", side_effect=lambda *a: next(reads) if "cat" in a else self.docker(*a)), \
                patch.object(bootstrap, "retry", self.real_retry), patch.object(bootstrap.time, "sleep"), \
                patch.object(bootstrap.time, "monotonic", side_effect=[0, 0, 60, 60, 60, 120]):
            with self.assertRaisesRegex(RuntimeError, "not reading the updated mount"):
                with bootstrap.mounted_config("caddy", "/etc/caddy/Caddyfile", lambda _: "new", reload):
                    self.fail("Unexpectedly applied unverified config")
        reload.assert_not_called()
        self.assertEqual(self.caddy.read_text(), CADDY)

    def test_restore_does_not_overwrite_an_operator_edit_during_rollout(self):
        reload = Mock()
        with self.assertRaisesRegex(RuntimeError, "config drift"):
            with bootstrap.mounted_config("caddy", "/etc/caddy/Caddyfile", lambda _: "new", reload):
                self.caddy.write_text("operator edit")
                raise RuntimeError("failed probe")
        self.assertEqual(self.caddy.read_text(), "operator edit")
        reload.assert_called_once()

    def first_switch(self):
        self.ready.write_text(OLD)
        self.override.write_text("~callback app:8080;\n")
        self.dep.active.write_text("new")
        (self.root / "routing/legacy.conf").write_text("legacy")
        self.dep.state_path.write_text(json.dumps({"slot": "blue", "sha": NEW, "previous": None, "legacy": True}))

    def test_finalize_waits_for_callbacks_and_stops_legacy_before_enabling_workers(self):
        self.first_switch()
        self.dep.reload.side_effect = lambda: self.assertFalse(self.override.exists())
        with patch.object(bootstrap.time, "sleep") as sleep:
            bootstrap.finalize(self.dep)
        self.assertGreaterEqual(sum(call.args[0] for call in sleep.call_args_list), 299)
        self.assertGreater(self.dep.verify.call_count, 2)
        self.dep.reload.assert_called_once()
        self.assertEqual(self.dep.slot_file.read_text(), "blue\n")
        self.assertFalse(json.loads(self.dep.state_path.read_text())["legacy"])
        self.assertFalse(self.ready.exists())
        self.assertLess([cmd[0] for cmd in self.commands].index("update"),
                        [cmd[0] for cmd in self.commands].index("stop"))

    def test_failed_rollout_during_oauth_window_returns_to_verified_legacy_and_allows_retry(self):
        self.first_switch()
        self.dep.verify.side_effect = [None, RuntimeError("slot unavailable")]
        with patch.object(bootstrap.time, "sleep"), self.assertRaisesRegex(RuntimeError, "slot unavailable"):
            bootstrap.finalize(self.dep)
        self.assertFalse(self.dep.state_path.exists())
        self.assertFalse(self.dep.slot_file.exists())
        self.assertTrue(self.ready.exists())
        self.assertTrue(self.override.exists())
        self.assertEqual(self.dep.active.read_text(), "legacy")
        self.dep.reload.assert_called_with(OLD)
        self.dep.monitor.assert_called_with("app")
        self.dep.compose.assert_called_with("stop", "blue")
        self.assertFalse(any(cmd[0] == "stop" for cmd in self.commands))

    def test_never_routes_to_an_unavailable_legacy_app_when_new_slot_fails(self):
        self.first_switch()
        self.dep.verify.side_effect = RuntimeError("slot unavailable")
        with patch.object(bootstrap.time, "sleep"), patch.object(bootstrap, "docker", side_effect=RuntimeError("legacy unavailable")):
            with self.assertRaisesRegex(RuntimeError, "legacy unavailable"):
                bootstrap.finalize(self.dep)
        self.assertEqual(self.dep.active.read_text(), "new")
        self.dep.reload.assert_not_called()
        self.assertTrue(self.dep.state_path.exists())

    def test_interrupted_switch_must_be_recovered_before_stopping_legacy(self):
        self.first_switch()
        self.dep.pending.touch()
        with self.assertRaises(RuntimeError):
            bootstrap.finalize(self.dep)
        self.assertTrue(self.override.exists())
        self.assertFalse(self.commands)

    def test_forced_stop_does_not_silently_pass_worker_ownership(self):
        self.first_switch()
        with patch.object(bootstrap.time, "sleep"), patch.object(bootstrap, "docker", return_value="exited 137"):
            with self.assertRaises(RuntimeError):
                bootstrap.finalize(self.dep)
        self.assertFalse(self.dep.slot_file.exists())
        self.assertTrue(json.loads(self.dep.state_path.read_text())["legacy"])

    def test_operator_can_acknowledge_an_investigated_exit_137_without_stopping_anything(self):
        self.first_switch()
        self.override.unlink()
        after_drain = self.dep.state_path.stat().st_mtime + bootstrap.OAUTH_TTL + 1
        with patch.object(bootstrap.time, "time", return_value=after_drain), \
                patch.object(bootstrap, "docker", return_value="exited 137 no\n") as docker:
            bootstrap.finalize(self.dep, acknowledge_exit_137=True)
        docker.assert_called_once_with("inspect", "--format",
                                       "{{.State.Status}} {{.State.ExitCode}} {{.HostConfig.RestartPolicy.Name}}",
                                       bootstrap.LEGACY)
        self.dep.verify.assert_called_with(NEW)
        self.dep.reload.assert_not_called()
        self.assertEqual(self.dep.slot_file.read_text(), "blue\n")
        self.assertFalse(json.loads(self.dep.state_path.read_text())["legacy"])
        self.assertFalse(self.ready.exists())

    def test_acknowledgement_requires_exit_137_with_restarts_disabled_and_healthy_release(self):
        self.first_switch()
        self.override.unlink()
        after_drain = self.dep.state_path.stat().st_mtime + bootstrap.OAUTH_TTL + 1
        with patch.object(bootstrap.time, "time", return_value=after_drain):
            for status in ("running 0 no", "exited 137 unless-stopped", "exited 1 no", "exited 143 no"):
                with self.subTest(status=status), patch.object(bootstrap, "docker", return_value=status):
                    with self.assertRaises(RuntimeError):
                        bootstrap.finalize(self.dep, acknowledge_exit_137=True)
            self.dep.verify.side_effect = RuntimeError("unhealthy")
            with patch.object(bootstrap, "docker", return_value="exited 137 no"), \
                    self.assertRaisesRegex(RuntimeError, "unhealthy"):
                bootstrap.finalize(self.dep, acknowledge_exit_137=True)
        self.assertFalse(self.dep.slot_file.exists())
        self.assertTrue(json.loads(self.dep.state_path.read_text())["legacy"])

    def test_acknowledgement_cannot_skip_oauth_drain_or_pending_switch(self):
        self.first_switch()
        with patch.object(bootstrap, "docker", return_value="exited 137 no"):
            self.override.unlink()
            with self.assertRaises(RuntimeError):
                bootstrap.finalize(self.dep, acknowledge_exit_137=True)
            after_drain = self.dep.state_path.stat().st_mtime + bootstrap.OAUTH_TTL + 1
            with patch.object(bootstrap.time, "time", return_value=after_drain):
                for marker in (self.override, self.dep.pending, self.dep.slot_file):
                    marker.touch()
                    with self.subTest(marker=marker), self.assertRaises(RuntimeError):
                        bootstrap.finalize(self.dep, acknowledge_exit_137=True)
                    marker.unlink()
        self.assertFalse(self.dep.slot_file.exists())
        self.assertTrue(self.ready.exists())
