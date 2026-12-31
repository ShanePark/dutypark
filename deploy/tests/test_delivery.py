import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile


REPO = Path(__file__).resolve().parents[2]
SHA = "a" * 40
LEGACY = "c" * 40


class DeliveryTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.working = self.root / "checkout"
        self.releases = self.root / "releases"
        self.releases.mkdir()
        (self.root / "build/libs").mkdir(parents=True)
        with ZipFile(self.root / "build/libs/dutypark.jar", "w") as jar:
            jar.writestr("BOOT-INF/classes/git.properties", f"git.commit.id={LEGACY}\n")
        (self.root / ".env").write_text("preserve")
        (self.root / "docker-compose.yml").write_text("legacy")

    def stage(self, sha=SHA):
        source = self.working
        for name in ["backend/Dockerfile", "backend/.dockerignore", "backend/build/libs/app.jar",
                     "deploy/docker-compose.yml", "deploy/docker-compose.infra.yml",
                     "deploy/docker-compose.deploy.yml", "deploy/docker-compose.app.yml",
                     "deploy/data/nginx.deploy.conf", "deploy/data/legacy-oauth.conf",
                     "deploy/data/prometheus/prometheus.deploy.yml", "frontend/dist/index.html",
                     "frontend/dist/assets/script.js", "deploy/.env", ".env",
                     "backend/src/main/App.kt", "frontend/src/App.vue", "deploy/data/db/test", ".git/HEAD"]:
            path = source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(sha)
        scripts = source / "deploy/scripts"
        scripts.mkdir(parents=True, exist_ok=True)
        shutil.copy(REPO / "deploy/scripts/receive.py", scripts)
        (scripts / "cleanup_images.py").write_text("")
        (scripts / "cleanup_web.py").write_text("")
        (scripts / "cleanup.py").write_text("""
import cleanup_images
import cleanup_web
from deploy import record

def run(dep, *, dry_run):
    assert not dry_run and (dep.root / "locked").exists()
    record("cleanup")
    if (dep.root / "cleanup-error").exists():
        raise OSError("Cleanup failed")
""")
        (scripts / "deploy.py").write_text("""
from contextlib import contextmanager
from pathlib import Path

@contextmanager
def lock(root, blocking):
    assert not blocking
    (root / "locked").touch()
    try:
        yield
    finally:
        (root / "locked").unlink()

def jar_sha(path):
    return path.read_text()

def record(event):
    with Path("events").open("a") as out:
        print(event, file=out)

class Deployment:
    def __init__(self, root):
        self.root = root
    def state(self):
        if not Path("state").exists():
            return {}
        return {"legacy": Path("state").read_text() == "legacy"}
    def run(self, sha):
        assert (self.root / "data/nginx.deploy.conf").read_text() == sha
        record("deploy")
        if (self.root / "fail").exists():
            if (self.root / "simulate-interruption").exists():
                (self.root / "routing/pending.json").touch()
            raise RuntimeError("Candidate failed")
        if not self.state():
            Path("state").write_text("legacy")
        Path("routing").mkdir(exist_ok=True)
        Path("routing/state.json").write_text('{"sha":"' + sha + '"}')
""")
        (scripts / "bootstrap.py").write_text("""
from deploy import record

def legacy_sha(root):
    return "d" * 40 if (root / "drift").exists() else "c" * 40

def prepare(dep, expected_sha):
    assert expected_sha == "c" * 40
    record("prepare")

def finalize(dep):
    record("finalize")
    if (dep.root / "finalize-error").exists():
        raise RuntimeError("Handoff failed")
    (dep.root / "state").write_text("active")
""")
        archive = self.root / "dutypark.tar"
        subprocess.run(["bash", REPO / "deploy/scripts/package.sh", archive], cwd=source, check=True)
        incoming = Path(tempfile.mkdtemp(prefix=".incoming-", dir=self.releases))
        subprocess.run(["tar", "-xf", archive, "-C", incoming], check=True)
        self.assertFalse((incoming / ".env").exists())
        self.assertEqual((incoming / "build/libs/dutypark.jar").read_text(), sha)
        return incoming

    def receive(self, incoming, sha=SHA, success=True, active=LEGACY):
        result = subprocess.run(["python3", incoming / "scripts/deploy/receive.py", sha, active],
                                cwd=self.root, capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result

    def test_first_and_subsequent_deliveries_preserve_host_configuration_and_previous_release(self):
        self.receive(self.stage())
        second = "b" * 40
        result = self.receive(self.stage(second), second, active=SHA)
        self.assertNotIn("::warning::", result.stdout)
        self.assertEqual((self.root / "events").read_text().splitlines(),
                         ["prepare", "deploy", "finalize", "cleanup", "deploy", "cleanup"])
        for name in ("cleanup.py", "cleanup_images.py", "cleanup_web.py"):
            tool = Path("scripts/deploy") / name
            self.assertEqual((self.root / tool).resolve(strict=True), self.releases.resolve() / second / tool)
        self.assertEqual((self.root / "docker-compose.deploy.yml").read_text(), second)
        self.assertEqual((self.releases / SHA / "dist/index.html").read_text(), SHA)
        self.assertEqual((self.root / ".env").read_text(), "preserve")
        self.assertEqual((self.root / "docker-compose.yml").read_text(), "legacy")

    def test_bundle_excludes_checkout_and_host_files(self):
        incoming = self.stage()
        with tarfile.open(self.root / "dutypark.tar") as archive:
            self.assertFalse(any(Path(name).name.startswith("._") for name in archive.getnames()))
        for name in ("docker-compose.yml", "docker-compose.infra.yml", ".env", "src", "frontend",
                     "deploy", "backend", "data/db", ".git"):
            self.assertFalse((incoming / name).exists(), name)

    def test_no_implicit_bootstrap_or_partial_install(self):
        incoming = self.stage()
        result = subprocess.run(["python3", incoming / "scripts/deploy/receive.py", SHA],
                                cwd=self.root, capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / "docker-compose.deploy.yml").exists())
        incoming = self.stage()
        (incoming / "data/legacy-oauth.conf").unlink()
        self.receive(incoming, success=False)
        self.assertFalse((self.root / "docker-compose.deploy.yml").exists())

    def test_resume_interrupted_handoff_before_next_deploy(self):
        (self.root / "state").write_text("legacy")
        self.receive(self.stage())
        self.assertEqual((self.root / "events").read_text().splitlines(),
                         ["finalize", "deploy", "cleanup"])

    def test_failed_handoff_skips_cleanup(self):
        (self.root / "finalize-error").touch()
        self.receive(self.stage(), success=False)
        self.assertEqual((self.root / "events").read_text().splitlines(), ["prepare", "deploy", "finalize"])

    def test_cleanup_failure_warns_without_reverting_deployment(self):
        self.receive(self.stage())
        (self.root / "cleanup-error").touch()
        second = "b" * 40
        result = self.receive(self.stage(second), second, active=SHA)
        self.assertIn("::warning::", result.stdout)
        self.assertEqual((self.root / "docker-compose.deploy.yml").read_text(), second)
        self.assertIn(second, (self.root / "routing/state.json").read_text())

    def test_restores_last_working_tools_when_candidate_fails(self):
        self.receive(self.stage())
        (self.root / "fail").touch()
        second = "b" * 40
        self.receive(self.stage(second), second, success=False, active=SHA)
        self.assertEqual((self.root / "docker-compose.deploy.yml").read_text(), SHA)
        (self.root / "simulate-interruption").touch()
        self.receive(self.stage(second), second, success=False, active=SHA)
        self.assertEqual((self.root / "docker-compose.deploy.yml").read_text(), second)
        self.assertEqual((self.root / "events").read_text().splitlines(),
                         ["prepare", "deploy", "finalize", "cleanup", "deploy", "deploy"])

    def test_rejects_changed_base_commit_or_interrupted_deployment(self):
        self.receive(self.stage(), success=False, active="d" * 40)
        self.assertFalse((self.root / "docker-compose.deploy.yml").exists())
        (self.root / "routing").mkdir()
        (self.root / "routing/pending.json").touch()
        self.receive(self.stage(), success=False)
        self.assertFalse((self.root / "docker-compose.deploy.yml").exists())

    def test_prepared_legacy_retry_checks_the_router_and_live_jar(self):
        (self.root / "routing").mkdir()
        ready = self.root / "routing/legacy-ready"
        ready.write_text("d" * 40)
        self.receive(self.stage(), success=False)
        ready.write_text(LEGACY)
        (self.root / "drift").touch()
        self.receive(self.stage(), success=False)
        (self.root / "drift").unlink()
        self.receive(self.stage())
        self.assertNotIn("prepare", (self.root / "events").read_text())

    def test_read_only_preflight_checks_legacy_and_active_commit_without_local_modules(self):
        def inspect():
            return subprocess.check_output(["python3", "-B", "-"], cwd=self.root,
                                           input=(REPO / "deploy/scripts/receive.py").read_text(),
                                           text=True).strip()

        self.assertEqual(inspect(), LEGACY)
        self.receive(self.stage())
        self.assertEqual(inspect(), SHA)

    def upload(self, command, root=None, stale=False, result=0):
        # Replace every network and credential helper. Never contact a deployment host.
        helpers = {
            "gh": 'head -n 1 refs; sed 1d refs > next; mv next refs',
            "ssh-agent": "exit 0",
            "ssh-keygen": "exit 0",
            "ssh-add": "cat >/dev/null",
            "ssh": """
for arg do :; done
echo "$arg" >> commands
case "$*" in
    *'python3 -B -') cat >/dev/null; echo "$GITHUB_SHA" ;;
    *'mktemp -d'*) echo releases/.incoming-abcdefghij ;;
    *'tar -xf'*) cat >/dev/null ;;
    *'receive.py'*) touch switched; exit "$RESULT" ;;
    *'rm -rf'*) touch cleaned ;;
    *) exit 2 ;;
esac""",
        }
        for name, body in helpers.items():
            helper = self.root / name
            helper.write_text("#!/bin/sh\n" + body + "\n")
            helper.chmod(0o700)
        (self.root / "dutypark.tar").touch()
        scripts = self.root / "deploy/scripts"
        scripts.mkdir(parents=True, exist_ok=True)
        shutil.copy(REPO / "deploy/scripts/receive.py", scripts)
        (self.root / "refs").write_text("\n".join([SHA, "b"*40 if stale else SHA, SHA, ""]))
        env = dict(PATH=f"{self.root}:{os.environ['PATH']}", RUNNER_TEMP=str(self.root),
                   GITHUB_SHA=SHA, GITHUB_REPOSITORY="example/repo", GITHUB_OUTPUT=str(self.root / "result"),
                   SSH_PRIVATE_KEY="fake", SSH_KNOWN_HOSTS="fake", GH_TOKEN="fake",
                   SSH_IP="invalid", SSH_PORT="1", SSH_USER="fake", RESULT=str(result))
        if root is not None:
            env["DUTYPARK_DEPLOY_ROOT"] = root
        return subprocess.run(["bash", REPO / "deploy/scripts/upload.sh", command, LEGACY],
                              env=env, cwd=self.root, capture_output=True, text=True)

    def test_all_remote_commands_use_deployment_root(self):
        commands = self.root / "commands"
        for root in (None, "", "/srv/apps/dutypark-prod_2.0"):
            with self.subTest(root=root):
                commands.write_text("")
                for command in ("inspect", "deploy"):
                    run = self.upload(command, root)
                    self.assertEqual(run.returncode, 0, run.stderr)
                lines = commands.read_text().splitlines()
                self.assertEqual(len(lines), 5)
                self.assertIn("releases/.incoming-abcdefghij/scripts/deploy/receive.py", lines[3])
                expected = f"'{root}'" if root else '"${HOME:?}/services/dutypark"'
                for line in lines:
                    self.assertTrue(line.startswith(f"cd {expected} && "), line)

    def test_deploy_cli_uses_deployment_account_home_or_explicit_root(self):
        for explicit in (False, True):
            with self.subTest(explicit=explicit):
                root = self.root / ("custom" if explicit else "services/dutypark")
                root.mkdir(parents=True)
                (root / ".env").write_text("DOMAIN_NAME=test.local\n")
                options = ["--root", root] if explicit else []
                subprocess.run([sys.executable, REPO / "deploy/scripts/deploy.py", *options, "recover"],
                               env={"HOME": str(self.root)}, check=True)
                self.assertTrue((root / ".deploy.lock").exists())

    def test_production_tools_and_runbooks_have_no_legacy_host_path(self):
        for name in (".github/workflows/gradle.yml", "docs/blue-green-deployment.md",
                     "docs/deployment-security.md", "deploy/scripts/upload.sh", "deploy/scripts/package.sh",
                     "deploy/scripts/deploy.py", "deploy/scripts/receive.py", "deploy/scripts/bootstrap.py"):
            with self.subTest(name=name):
                self.assertNotRegex((REPO / name).read_text(), r"(?<![\w./])/dutypark\b")

    def test_invalid_root_rejected_before_ssh(self):
        for root in ("relative", "/", "/srv/../app", "/srv/.", "/srv//app", "/srv/app;id",
                     "/srv/$(id)", "/srv/a'b", "/srv/a b", "/srv/app\nid"):
            with self.subTest(root=root):
                run = self.upload("inspect", root)
                self.assertNotEqual(run.returncode, 0)
                self.assertFalse((self.root / "commands").exists())

    def test_stale_upload_or_failed_switch_cannot_publish(self):
        for stale, result in [(True, 0), (False, 1), (False, 0)]:
            with self.subTest(stale=stale, result=result):
                output = self.root / "result"
                run = self.upload("deploy", stale=stale, result=result)
                self.assertEqual(run.returncode, result)
                self.assertEqual((self.root / "switched").exists(), not stale)
                self.assertTrue((self.root / "cleaned").exists())
                self.assertEqual(output.exists(), not stale and result == 0)
                for file in ("switched", "cleaned", "result"):
                    (self.root / file).unlink(missing_ok=True)

    def test_direct_push_without_a_pr_skips_release(self):
        gh = self.root / "gh"
        gh.write_text("#!/bin/sh\necho '[]'\n")
        gh.chmod(0o700)
        output = self.root / "out"
        env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}", GITHUB_OUTPUT=str(output),
                   GITHUB_REPOSITORY="example/repo", TARGET_SHA=SHA, PR_NUMBER="")
        subprocess.run(["node", REPO / ".github/scripts/prepare-github-release.mjs"], env=env, check=True)
        self.assertIn("skipped<<EOF\ntrue\nEOF", output.read_text())

    def test_only_successful_production_deployments_publish_automatically(self):
        workflow = (REPO / ".github/workflows/gradle.yml").read_text()
        deploy_job = workflow.split("\n  deploy:\n")[1].split("\n  release:\n")[0]
        self.assertIn("DUTYPARK_DEPLOY_ROOT: ${{ vars.DUTYPARK_DEPLOY_ROOT }}", deploy_job)
        self.assertNotIn("refs/heads/stage", deploy_job)
        self.assertIn("github.event_name == 'push' && github.ref == 'refs/heads/main'", deploy_job)
        self.assertIn("cancel-in-progress: false", deploy_job)
        self.assertIn("needs.deploy.outputs.deployed == 'true'", workflow)
        release = (REPO / ".github/workflows/release.yml").read_text()
        self.assertIn("workflow_call:", release)
        self.assertIn("workflow_dispatch:", release)
        self.assertNotIn("  push:", release)
