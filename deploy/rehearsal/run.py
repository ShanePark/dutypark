"""Exercise the real rollout over HTTPS against isolated Docker services."""
import argparse
import base64
import os
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from pathlib import Path
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
DEPLOY = HERE.parent
sys.path.insert(0, str(DEPLOY / "scripts"))
from deploy import Deployment, check_policies, jar_sha, retry
from receive import TOOLS


def stage(root, jar, dist, clone=False):
    original = jar_sha(jar)
    sha = secrets.token_hex(20) if clone else original
    release = root / "releases" / sha
    libs = release / "build/libs"
    libs.mkdir(parents=True)
    if clone:
        # A same-SHA rerun still needs two different release identities.
        print("Using a disposable copy of the current JAR as the previous release", flush=True)
        with ZipFile(jar) as source, ZipFile(libs / "dutypark.jar", "w") as target:
            for entry in source.infolist():
                data = source.read(entry)
                if entry.filename == "BOOT-INF/classes/git.properties":
                    data = data.replace(original.encode(), sha.encode())
                target.writestr(entry, data)
    else:
        shutil.copyfile(jar, libs / "dutypark.jar")
    for name in ("Dockerfile", ".dockerignore"):
        shutil.copy(DEPLOY.parent / "backend" / name, release)
    web = shutil.copytree(dist, release / "dist")
    with (web / "index.html").open("a") as html:
        html.write(f"<!-- {sha} -->")
    # Deliberately give one real chunk a release-specific URL even for UI-identical builds.
    chunk = min((web / "assets").glob("*.js"), key=lambda file: file.stat().st_size)
    shutil.copyfile(chunk, web / "assets" / f"{sha}.js")
    return sha


def setup(root, project, legacy):
    for name in ("data/my.cnf", "scripts/deploy/receive.py", *TOOLS):
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(DEPLOY / name.replace("scripts/deploy/", "scripts/"), root / name)
    for name in ("data/storage", "data/logs/blue", "data/logs/green", "data/logs/legacy", "coordination"):
        path = root / name
        path.mkdir(parents=True)
        path.chmod(0o777)  # App uid 1000 may differ from the runner. The temp root is private.
    os.environ.update(COMPOSE_PROJECT_NAME=project, DUTYPARK_IMAGE_REPOSITORY=project)
    for network in ("edge", "app", "monitoring", "db"):
        os.environ[f"DUTYPARK_{network.upper()}_NETWORK"] = f"{project}-{network}"
    (root / ".env").write_text(f"""DOMAIN_NAME=rehearsal.test
MYSQL_PASSWORD=isolated
JWT_SECRET={base64.b64encode(secrets.token_bytes(64)).decode()}
COOKIE_SSL_ENABLED=true
ADMIN_EMAIL=admin@rehearsal.test
SLACK_TOKEN=
GEMINI_API_KEY=EMPTY
VAPID_PUBLIC_KEY=
VAPID_PRIVATE_KEY=
DATA_GO_KR_SERVICE_KEY=
KAKAO_REST_API_KEY=test
NAVER_CLIENT_ID=test
NAVER_CLIENT_SECRET=test
APPLE_WEB_REDIRECT_URI=https://rehearsal.test/auth/apple/callback
""")
    tls = root / "tls"
    tls.mkdir()
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
                    "-subj", "/CN=rehearsal.test", "-addext", "subjectAltName=DNS:rehearsal.test",
                    "-keyout", tls / "key.pem", "-out", tls / "cert.pem"], check=True, stderr=subprocess.PIPE)
    os.environ["CURL_CA_BUNDLE"] = str(tls / "cert.pem")
    proxy = "dutypark-nginx" if legacy else "dutypark-router"
    (root / "Caddyfile").write_text(f"""rehearsal.test {{
    tls /tls/cert.pem /tls/key.pem
    reverse_proxy {proxy}:80
}}
""")


@contextmanager
def continuous_requests(dep, old):
    stop = threading.Event()
    asset = f"assets/{old}.js"
    content = (dep.root / "releases" / old / "dist" / asset).read_bytes()

    def probe():
        count = 0
        while not stop.is_set():
            check_policies(dep.get("/api/policies/current"))
            if b"<html" not in dep.get("/index.html") or dep.get("/" + asset) != content:
                raise RuntimeError("Broken web response or lost asset during rollout")
            count += 1
            stop.wait(0.15)
        return count

    with ThreadPoolExecutor(max_workers=1) as pool:
        worker = pool.submit(probe)
        try:
            yield
        finally:
            stop.set()
            count = worker.result()
            if not count:
                raise RuntimeError("No requests were observed during the transition")
            print(f"HTTPS: {count} API, {count} HTML, {count} old bundle requests passed", flush=True)


def request_headers(dep, path, *extra):
    address = f"{dep.domain}:{dep.port}"
    return subprocess.check_output([
        "curl", "-q", "-fsS", "--max-time", "10", "--noproxy", "*", "--resolve", f"{address}:127.0.0.1",
        "-D", "-", "-o", os.devnull, *extra, f"https://{address}{path}",
    ]).decode().lower()


def check_session(dep, infra):
    headers = request_headers(dep, "/api/auth/oauth2/authorize", "-H", "Content-Type: application/json",
                              "-H", f"Origin: https://{dep.domain}",
                              "-d", '{"provider":"NAVER","purpose":"LOGIN","referer":"/"}')
    if not any(line.startswith("set-cookie: session=") and "secure" in line and "httponly" in line
               for line in headers.splitlines()):
        raise RuntimeError("Expected a secure shared OAuth session cookie")
    count = subprocess.check_output([
        *infra, "exec", "-T", "-e", "MYSQL_PWD=isolated", "mysql", "mysql", "-u", "dutypark",
        "-N", "-B", "dutypark", "-e", "SELECT COUNT(*) FROM SPRING_SESSION",
    ])
    if int(count) == 0:
        raise RuntimeError("No JDBC session persisted")
    print("Shared OAuth session cookie and MySQL session verified", flush=True)


def check_callbacks(dep):
    # A rejected, synthetic callback records its request ID without contacting an OAuth provider.
    for provider in ("kakao", "naver"):
        for cookies, expected in (("JSESSIONID=old", "legacy"), ("JSESSIONID=old; SESSION=new", "blue")):
            path = f"/api/auth/Oauth2ClientCallback/{provider}?code=test&state=test"
            headers = request_headers(dep, path, "--cookie", cookies)
            request_id = re.search(r"(?m)^x-request-id: ([0-9a-f-]+)", headers)
            logs = (dep.root / "data/logs" / expected).glob("*.log")
            if not request_id or not any(request_id[1] in log.read_text() for log in logs):
                raise RuntimeError(f"{provider} callback did not reach {expected}")
    print("Legacy and new OAuth callback routing verified", flush=True)


def exercise(root, old, new, infra):
    deploy = [sys.executable, root / "scripts/deploy/deploy.py", "--root", root]
    subprocess.run([*deploy, "deploy", old], check=True)
    dep = Deployment(root)
    dep.verify(old)
    with continuous_requests(dep, old):
        # Fail only the external release identity check, after nginx has reloaded.
        template = root / "data/nginx.deploy.conf"
        valid = template.read_text()
        template.write_text(valid.replace('return 200 "${RELEASE_SHA}";', 'return 200 "unexpected";'))
        result = subprocess.run([*deploy, "deploy", new], stderr=subprocess.PIPE, text=True)
        if result.returncode == 0 or "Router did not serve release" not in result.stderr:
            raise RuntimeError(f"Expected a post-switch rollback, got {result.stderr}")
        dep.verify(old)
        print("Automatic rollback verified", flush=True)
        template.write_text(valid)
        subprocess.run([*deploy, "deploy", new], check=True)
        dep.verify(new)
        check_session(dep, infra)
        subprocess.run([*deploy, "rollback"], check=True)
        dep.verify(old)
        asset = f"assets/{new}.js"
        if dep.get("/" + asset) != (root / "releases" / new / "dist" / asset).read_bytes():
            raise RuntimeError("Rollback removed the newer web bundle")
        print("Manual rollback verified", flush=True)


def prepare_legacy(root, project, old):
    os.environ.update(LEGACY_SHA=old, DUTYPARK_LEGACY_APP_CONTAINER=project + "-infra-app-1",
                      DUTYPARK_CADDY_CONTAINER=project + "-infra-caddy-1",
                      DUTYPARK_PROMETHEUS_CONTAINER=project + "-infra-prometheus-1")
    (root / "data/prometheus/rules").mkdir()
    shutil.copy(DEPLOY / "data/prometheus/prometheus.yml", root / "data/prometheus")
    shutil.copy(root / "docker-compose.app.yml", root / "legacy-app.yml")
    (root / "data/nginx.conf").write_text(
        (DEPLOY / "data/nginx.conf").read_text().replace("${DOMAIN_NAME}", "rehearsal.test"))
    shutil.copytree(root / "releases" / old / "dist", root / "frontend/dist")
    shutil.copytree(root / "releases" / old / "build", root / "build")


def handoff(root, old, new, infra):
    dep = Deployment(root)
    retry(lambda: check_policies(dep.get("/api/policies/current")), 20)
    incoming = (root / "releases" / new).rename(root / "releases/.incoming-test")
    for name in TOOLS:
        (incoming / name).parent.mkdir(exist_ok=True, parents=True)
        (root / name).rename(incoming / name)
    receive = incoming / "scripts/deploy/receive.py"
    (root / "scripts/deploy/receive.py").rename(receive)
    with continuous_requests(dep, old):
        with subprocess.Popen([sys.executable, "-B", receive, new, old], cwd=root) as job:
            while not dep.state().get("legacy"):
                if job.poll() is not None:
                    raise RuntimeError("Missing legacy drain phase")
                time.sleep(1)
            print("Waiting for the five-minute OAuth handoff", flush=True)
            if dep.slot_file.exists():
                raise RuntimeError("New workers started before legacy shutdown")
            check_session(dep, infra)
            check_callbacks(dep)
            if job.wait(timeout=540):
                raise RuntimeError("Legacy handoff failed")
        dep.verify(new)
        if dep.slot_file.read_text().strip() != "blue" or dep.state()["legacy"]:
            raise RuntimeError("Worker ownership was not transferred")
        print("Legacy handoff verified", flush=True)


def main(jar, dist, previous, legacy):
    if not subprocess.check_output(["docker", "context", "inspect", "--format",
                                    "{{.Endpoints.docker.Host}}"]).startswith(b"unix://"):
        raise RuntimeError("Rehearsal requires a local Docker socket")
    project = "dp-rehearsal-" + secrets.token_hex(6)
    with tempfile.TemporaryDirectory(prefix=project, dir=Path("/tmp").resolve()) as folder:
        root = Path(folder)
        setup(root, project, legacy)
        new = stage(root, jar, dist)
        old = stage(root, previous or jar, dist, not previous or jar_sha(previous) == new)
        print(f"Rehearsal {project}: {old} -> {new}", flush=True)
        compose = ["docker", "compose", "--project-directory", root, "--env-file", root / ".env"]
        infra = [*compose, "-p", project + "-infra", "-f", HERE / "stack.yml"]
        apps = [*compose, "-f", root / "docker-compose.deploy.yml"]
        os.environ["RELEASE_SHA"] = new
        if legacy:
            prepare_legacy(root, project, old)
            infra.extend(["-f", HERE / "legacy.yml"])
        try:
            subprocess.run([*infra, "up", "-d", "--build", "--wait", "--wait-timeout", "160"], check=True)
            port = subprocess.check_output([*infra, "port", "caddy", "443"], text=True)
            os.environ["DUTYPARK_HTTPS_PORT"] = port.strip().split(":")[-1]
            (handoff if legacy else exercise)(root, old, new, infra)
        except BaseException:
            if (root / "docker-compose.deploy.yml").is_file():
                subprocess.run([*apps, "logs", "--tail", "80", "blue", "green"])
            if legacy:
                subprocess.run([*infra, "logs", "--tail", "40", "app", "prometheus", "caddy"])
            raise
        finally:
            for stack in (apps, infra):
                if stack != apps or (root / "docker-compose.deploy.yml").is_file():
                    subprocess.run([*stack, "down", "--volumes"])
            for sha in (old, new):
                image = f"{project}:{sha}"
                if subprocess.check_output(["docker", "image", "ls", "-q", image]):
                    subprocess.run(["docker", "image", "rm", image])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("jar", type=Path)
    parser.add_argument("dist", type=Path)
    parser.add_argument("previous", type=Path, nargs="?")
    parser.add_argument("--legacy", action="store_true", help="Rehearse the full first rollout, including OAuth drain")
    main(**vars(parser.parse_args()))
