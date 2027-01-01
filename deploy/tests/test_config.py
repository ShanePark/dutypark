"""Validate the rollout contract without creating containers or reading a real .env."""

import json
import os
from pathlib import Path
import re
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[1]
SHA = "0123456789" * 4
NETWORKS = {"edge": "EDGE", "app-network": "APP", "db": "DB", "monitoring": "MONITORING"}


def compose(*files, **env):
    result = subprocess.run(
        ["docker", "compose", "--env-file", ".env.sample",
         *(arg for name in files for arg in ("-f", name)), "config", "--format", "json"],
        cwd=ROOT,
        env={"PATH": os.environ["PATH"], "HOME": str(Path.home()), **env},
        text=True,
        capture_output=True,
    )
    if result.returncode:
        raise AssertionError(result.stderr)
    return json.loads(result.stdout)


class RolloutConfigTest(unittest.TestCase):
    def test_single_app_compose_uses_sibling_builds(self):
        for overrides in ((), ("docker-compose.local.yml",)):
            with self.subTest(overrides=overrides):
                config = compose("docker-compose.yml", *overrides)
                self.assertEqual("dutypark", config["name"])
                app = config["services"]["app"]
                self.assertEqual(ROOT.parent / "backend", Path(app["build"]["context"]))
                nginx = config["services"]["nginx"]
                web, = (v for v in nginx["volumes"] if v["target"] == "/usr/share/nginx/html")
                self.assertEqual(ROOT.parent / "frontend/dist", Path(web["source"]))
                self.assertTrue(web["read_only"])

    def test_production_infra_preserves_shared_services_without_legacy_app(self):
        original = compose("docker-compose.yml")
        infra = compose("docker-compose.infra.yml")
        self.assertEqual("dutypark", infra["name"])
        self.assertEqual({"mysql", "prometheus", "alertmanager", "node-exporter", "grafana"},
                         set(infra["services"]))
        for network in ("edge", "db", "monitoring"):
            self.assertEqual(original["networks"][network], infra["networks"][network])
        for name, service in infra["services"].items():
            expected = original["services"][name]
            if name in ("prometheus", "alertmanager"):
                expected["volumes"].append({
                    "type": "bind", "source": str(ROOT / "data" / name / "storage"),
                    "target": f"/{name}",
                })
            # Compose versions differ in whether they serialize false bind options.
            for model in (expected, service):
                for mount in model["volumes"]:
                    if Path(mount["source"]).is_relative_to(ROOT / "data"):
                        bind = mount.pop("bind", {})
                        if model is service:
                            self.assertFalse(bind.get("create_host_path"), mount["source"])
                model["volumes"].sort(key=lambda mount: mount["target"])
            self.assertEqual(expected, service, name)

    def test_deploy_does_not_require_overwriting_the_legacy_compose_file(self):
        config = (ROOT / "docker-compose.deploy.yml").read_text()
        self.assertIn("file: docker-compose.app.yml", config)
        self.assertNotIn("file: docker-compose.yml", config)

    def test_slot_changes_do_not_recreate_shared_services(self):
        original = compose("docker-compose.yml")["services"]["app"]
        config = compose("docker-compose.deploy.yml", RELEASE_SHA=SHA)
        self.assertEqual("dutypark-rollout", config["name"])
        self.assertEqual({"blue", "green", "router"}, set(config["services"]))
        for slot in ("blue", "green"):
            app = config["services"][slot]
            self.assertFalse(app.get("depends_on"))
            self.assertNotIn("container_name", app)
            self.assertNotIn("ports", app)
            self.assertEqual(f"dutypark-app:{SHA}", app["image"])
            self.assertEqual(ROOT / "releases" / SHA, Path(app["build"]["context"]))
            self.assertEqual(set(original["networks"]), set(app["networks"]))
            for key, value in original["environment"].items():
                self.assertEqual(value, app["environment"][key], key)
            self.assertEqual(slot, app["environment"]["DUTYPARK_DEPLOYMENT_SLOT"])
            self.assertEqual("true", app["environment"]["DUTYPARK_SHARED_SESSIONS"])
            mounts = {m["target"]: Path(m["source"]) for m in app["volumes"] if not m.get("read_only")}
            self.assertEqual(ROOT / "coordination", mounts["/dutypark/coordination"])
            self.assertEqual(ROOT / "data/storage", mounts["/dutypark/storage"])
            self.assertEqual(ROOT / "data/logs" / slot, mounts["/dutypark/logs"])

    def test_router_sees_atomic_file_replacements_and_only_public_content(self):
        overrides = {f"DUTYPARK_{net}_NETWORK": f"test-{net}" for net in NETWORKS.values()}
        config = compose("docker-compose.deploy.yml", RELEASE_SHA=SHA, **overrides)
        for key, net in NETWORKS.items():
            self.assertTrue(config["networks"][key]["external"])
            self.assertEqual(f"test-{net}", config["networks"][key]["name"])
        router = config["services"]["router"]
        self.assertNotIn("ports", router)
        self.assertIn("dutypark-router", router["networks"]["edge"]["aliases"])
        self.assertEqual({"edge", "app-network"}, set(router["networks"]))
        self.assertIn("/etc/dutypark/active.conf", router["command"])
        self.assertEqual(
            {"/etc/dutypark": ROOT / "routing", "/srv/web": ROOT / "web"},
            {m["target"]: Path(m["source"]) for m in router["volumes"]},
        )
        self.assertTrue(all(m.get("read_only") for m in router["volumes"]))

    def test_router_does_not_pin_ips_and_uses_per_release_html_and_shared_assets(self):
        conf = (ROOT / "data/nginx.deploy.conf").read_text()
        self.assertEqual({"DOMAIN_NAME", "SLOT", "RELEASE_SHA"}, set(re.findall(r"\$\{(\w+)\}", conf)))
        self.assertIn("resolver 127.0.0.11", conf)
        self.assertIn("default ${SLOT}:8080;", conf)
        self.assertIn("proxy_pass http://$api_upstream;", conf)
        self.assertIn("root /srv/web/${RELEASE_SHA};", conf)
        self.assertIn("alias /srv/web/${RELEASE_SHA}/apple-app-site-association;", conf)
        self.assertRegex(conf, r"location /assets/ \{\s+root /srv/web;")
        self.assertIn("location = /__release {", conf)
        self.assertIn('return 200 "${RELEASE_SHA}";', conf)

    def test_legacy_callback_override_is_opt_in_and_only_for_old_sessions(self):
        conf = (ROOT / "data/nginx.deploy.conf").read_text()
        self.assertIn('map "$uri:$cookie_JSESSIONID:$cookie_SESSION" $api_upstream', conf)
        self.assertIn("include /etc/dutypark/legacy-oauth*.conf;", conf)
        self.assertNotIn("app:8080", conf)
        rule = (ROOT / "data/legacy-oauth.conf").read_text().strip()
        pattern, upstream = rule.split()
        self.assertEqual("app:8080;", upstream)
        matcher = re.compile(pattern.removeprefix("~"))
        for provider in ("kakao", "naver"):
            path = f"/api/auth/Oauth2ClientCallback/{provider}"
            self.assertIsNotNone(matcher.search(f"{path}:old:"))
            for cookies in ("old:new", ":new", ":"):
                self.assertIsNone(matcher.search(f"{path}:{cookies}"))
        self.assertIsNone(matcher.search("/api/policies/current:old:"))

    def test_prometheus_tracks_only_the_active_slot(self):
        config = (ROOT / "data/prometheus/prometheus.deploy.yml").read_text()
        self.assertIn("file_sd_configs:", config)
        self.assertIn("/etc/prometheus/rules/active.json", config)
        self.assertNotIn("app:8080", config)
        self.assertIn("app:8080", (ROOT / "data/prometheus/prometheus.yml").read_text())


if __name__ == "__main__":
    unittest.main()
