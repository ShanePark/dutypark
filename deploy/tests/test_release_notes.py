import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[2]
SHA = "b" * 40
SKIP = "skip-release-note"


class ReleaseNotesTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.scripts = self.root / ".github/scripts"
        shutil.copytree(REPO / ".github/scripts", self.scripts)
        self.source = self.root / "backend/src/main/resources/public-content/release-notes.json"
        self.source.parent.mkdir(parents=True)
        self.output = self.root / "output"
        self.env = dict(PATH=f"{self.root}:{os.environ['PATH']}", TMPDIR=str(self.root),
                        GITHUB_OUTPUT=str(self.output), GITHUB_REPOSITORY="example/repo")

    def notes(self, metadata=False, locales=()):
        copy = {"title": "Calendar", "changes": ["Edit dates."]}
        entries = {lang: {"entries": {"pr-42": copy} if lang in locales else {}} for lang in ("ko", "en")}
        items = [{"id": "pr-42", "pr": 42, "version": "2026.01.01"}] if metadata else []
        self.source.write_text(json.dumps({"items": items, "locales": entries}))

    def check(self, labels, success):
        result = subprocess.run(["node", self.scripts / "check-pr-release-note.mjs", "42"],
                                env={**self.env, "PR_LABELS": json.dumps(labels)}, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)

    def test_label_requires_absence_of_both_metadata_and_localized_copy(self):
        self.notes()
        self.check(["maintenance", SKIP], True)
        self.check([], False)
        self.check([SKIP + "-other"], False)
        for metadata, locales in [(True, ()), (False, ("en",)), (False, ("ko",)), (True, ("ko", "en"))]:
            with self.subTest(metadata=metadata, locales=locales):
                self.notes(metadata, locales)
                self.check([SKIP], False)
                self.check([], metadata and len(locales) == 2)

    def prepare(self, labels, *, manual=False, author="developer", success=True):
        pr = dict(number=42, url="https://example.test/42", mergedAt="2026-01-01", mergeCommit={"oid": SHA},
                  author={"login": author}, labels=[{"name": name} for name in labels])
        pulls = [dict(number=42, merged_at=pr["mergedAt"], merge_commit_sha=SHA, base={"ref": "main"})]
        gh = self.root / "gh"
        gh.write_text("""#!/bin/sh
case "$1" in
  api) echo "$PULLS" ;;
  pr) case "$*" in *labels*) echo "$PR" ;; *) echo "$WITHOUT_LABELS" ;; esac ;;
  release) touch requested-tag; exit 1 ;;
  *) exit 2 ;;
esac
""")
        gh.chmod(0o700)
        self.output.unlink(missing_ok=True)
        env = dict(self.env, PR=json.dumps(pr), PULLS=json.dumps(pulls),
                   WITHOUT_LABELS=json.dumps({k: v for k, v in pr.items() if k != "labels"}),
                   PR_NUMBER="42" if manual else "", TARGET_SHA="" if manual else SHA)
        result = subprocess.run(["node", self.scripts / "prepare-github-release.mjs"],
                                env=env, cwd=self.root, text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return self.output.read_text() if success else result.stderr

    def test_labeled_pr_skips_automatic_and_manual_release(self):
        self.notes()
        for manual in (False, True):
            with self.subTest(manual=manual):
                output = self.prepare(["maintenance", SKIP], manual=manual)
                self.assertIn("skipped<<EOF\ntrue\nEOF", output)
                self.assertIn(SKIP, output)
                self.assertFalse((self.root / "requested-tag").exists())
                self.assertNotIn("notes_file", output)

    def test_normal_and_dependabot_release_rules_are_preserved(self):
        self.notes()
        self.assertIn("skipped<<EOF\ntrue\nEOF", self.prepare([], author="dependabot[bot]"))
        self.assertIn("Missing in-app release note metadata", self.prepare([], success=False))
        self.notes(True, ("ko", "en"))
        self.assertIn("skipped<<EOF\nfalse\nEOF", self.prepare(["maintenance"]))
        self.assertIn("Edit dates.", (self.root / "dutypark-release-2026.01.01.md").read_text())

    def test_label_changes_rerun_only_the_release_note_checks(self):
        workflow = (REPO / ".github/workflows/release-note.yml").read_text()
        events = workflow.split("types:", 1)[1].splitlines()[0]
        self.assertRegex(events, r"\blabeled\b")
        self.assertRegex(events, r"\bunlabeled\b")
        self.assertIn("PR_LABELS: ${{ toJSON(github.event.pull_request.labels.*.name) }}", workflow)
        self.assertIn("npm run release-notes:check", workflow)
        ci = (REPO / ".github/workflows/gradle.yml").read_text()
        self.assertNotIn("labeled", ci)
        self.assertNotIn("\n  release-note:", ci)
