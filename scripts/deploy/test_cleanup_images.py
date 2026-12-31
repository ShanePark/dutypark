import subprocess
import unittest
from unittest.mock import Mock, patch

if __package__:
    from . import cleanup_images
else:
    import cleanup_images


REPO = "registry.local:5000/team/dutypark"
CURRENT, OLD, USED, MISSING = (letter * 40 for letter in "abcd")
IMAGE = "sha256:" + "1" * 64
OTHER = "sha256:" + "2" * 64
CONTAINER = "3" * 64


class CleanupImagesTest(unittest.TestCase):
    def setUp(self):
        self.dep = Mock(sha=CURRENT)
        self.dep.compose.return_value = f"{REPO}:{CURRENT}\n{REPO}:{CURRENT}\n".encode()
        self.images = f"{REPO}:{OLD} {IMAGE}\n"
        self.containers = f"{OTHER} {REPO}:{CURRENT}\n"
        self.removed = []
        self.failure = None
        docker = patch.object(subprocess, "check_output", side_effect=self.docker)
        docker.start()
        self.addCleanup(docker.stop)

    def docker(self, command, **kwargs):
        self.assertEqual("docker", command[0])
        action = command[1:3]
        if action == ["image", "ls"]:
            self.assertIn("--no-trunc", command)
            return self.images.encode()
        if action == ["container", "ls"]:
            self.assertIn("--all", command)
            return (CONTAINER + "\n").encode()
        if action == ["container", "inspect"]:
            self.assertIn(CONTAINER, command)
            return self.containers.encode()
        if action == ["image", "rm"]:
            self.assertEqual(["--no-prune", f"{REPO}:{OLD}"], command[3:])
            self.removed.append(command[-1])
            if self.failure:
                raise self.failure
            return b""
        self.fail(f"Unexpected command: {command}")

    def test_removes_only_exact_compose_release_tag(self):
        self.images += (f"{REPO}:latest {IMAGE}\n{REPO}:{CURRENT} {OTHER}\n"
                        f"other:{MISSING} {IMAGE}\n{REPO}:{OLD}0 {OTHER}\n")
        protected = cleanup_images.clean(self.dep, {OLD, MISSING}, dry_run=False)
        self.dep.compose.assert_called_once_with("config", "--images", "blue", "green")
        self.assertEqual({CURRENT}, protected)
        self.assertEqual([f"{REPO}:{OLD}"], self.removed)

    def test_web_only_shas_are_protected_by_id_or_tag_even_without_candidates(self):
        self.images += f"{REPO}:{USED} {OTHER}\nother:{CURRENT} {IMAGE}\n"
        self.containers = f"{IMAGE} {REPO}:{MISSING}\n"
        self.assertEqual({OLD, MISSING}, cleanup_images.clean(self.dep, set(), dry_run=False))
        self.assertEqual([], self.removed)

    def test_all_containers_protect_both_image_id_and_original_tag(self):
        self.images += f"{REPO}:{USED} {OTHER}\n"
        self.containers = f"{IMAGE} {REPO}:{USED}\n"
        self.assertEqual({OLD, USED}, cleanup_images.clean(self.dep, {OLD, USED}, dry_run=False))
        self.assertEqual([], self.removed)

    def test_container_reference_protects_release_even_after_tag_disappears(self):
        self.containers = f"{OTHER} {REPO}:{MISSING}\n"
        self.assertEqual({MISSING}, cleanup_images.clean(self.dep, {MISSING}, dry_run=False))
        self.assertEqual([], self.removed)

    def test_preview_does_not_remove_the_unused_tag(self):
        self.images += f"{REPO}:{USED} {OTHER}\n"
        with patch("builtins.print") as output:
            self.assertEqual({CURRENT, USED}, cleanup_images.clean(self.dep, {OLD, USED}, dry_run=True))
        self.assertIn(OLD, str(output.call_args_list))
        self.assertNotIn(USED, str(output.call_args_list))
        self.assertEqual([], self.removed)

    def test_failure_keeps_release(self):
        self.failure = subprocess.CalledProcessError(1, ["docker", "image", "rm"])
        with patch("builtins.print") as output:
            self.assertEqual({CURRENT, OLD}, cleanup_images.clean(self.dep, {OLD}, dry_run=False))
        self.assertIn("::warning::", str(output.call_args_list))

    def test_invalid_slot_images_abort_before_removal(self):
        for blue, green in ((f"{REPO}:{CURRENT}", f"other:{CURRENT}"), (f"{REPO}:latest", f"{REPO}:latest"),
                            (f"{REPO}:{CURRENT}", "")):
            with self.subTest(blue=blue, green=green), self.assertRaises(RuntimeError):
                self.dep.compose.return_value = f"{blue}\n{green}\n".encode()
                cleanup_images.clean(self.dep, {OLD}, dry_run=False)
        self.assertEqual([], self.removed)

    def test_ambiguous_image_inventory_aborts_before_removal(self):
        self.images += f"{REPO}:{OLD} {OTHER}\n"
        with self.assertRaises(RuntimeError):
            cleanup_images.clean(self.dep, {OLD}, dry_run=False)
        self.assertEqual([], self.removed)

    def test_incomplete_inspection_aborts_before_removal(self):
        self.containers = ""
        with self.assertRaises(RuntimeError):
            cleanup_images.clean(self.dep, {OLD}, dry_run=False)
        self.assertEqual([], self.removed)

    def test_lookup_failure_aborts_before_removal(self):
        self.dep.compose.side_effect = subprocess.TimeoutExpired("compose", 30)
        with self.assertRaises(subprocess.TimeoutExpired):
            cleanup_images.clean(self.dep, {OLD}, dry_run=False)
        self.assertEqual([], self.removed)


if __name__ == "__main__":
    unittest.main()
