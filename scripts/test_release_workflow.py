"""Offline regression checks. Never invokes Xcode, signing or upload commands.

Run: python3 -m unittest discover -s scripts -p test_release_workflow.py -v
Requires PyYAML in the local verification environment.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = yaml.safe_load((ROOT / ".github/workflows/appstore.yml").read_text())
STEPS = {step["name"]: step for step in WORKFLOW["jobs"]["release"]["steps"]}


class ReleaseWorkflowTests(unittest.TestCase):
    def run_version(self, version, source):
        with tempfile.TemporaryDirectory() as directory:
            project = Path(directory) / "ElioChat.xcodeproj/project.pbxproj"
            project.parent.mkdir()
            project.write_text(source)
            result = subprocess.run(
                ["/bin/bash", "-e", "-c", STEPS["Update version"]["run"]],
                cwd=directory, env={**os.environ, "RELEASE_VERSION": version},
                capture_output=True, text=True, timeout=10,
            )
            return result.returncode, project.read_text()

    def test_valid_version_updates_all_settings_only(self):
        source = "MARKETING_VERSION = 1.2.43;\nCURRENT_PROJECT_VERSION = 57;\nMARKETING_VERSION = 1.2.43;\n"
        code, updated = self.run_version("1.2.44", source)
        self.assertEqual(code, 0)
        self.assertEqual(updated, source.replace("1.2.43", "1.2.44"))

    def test_invalid_versions_leave_project_unchanged(self):
        source = "MARKETING_VERSION = 1.2.43;\n"
        for version in ("", "1.2", "v1.2.3", "1.2.3\n", '1.2.3"; exit 0; #', "$(exit 0)"):
            with self.subTest(version=version):
                code, updated = self.run_version(version, source)
                self.assertNotEqual(code, 0)
                self.assertEqual(updated, source)

    def test_missing_setting_fails_without_changes(self):
        source = "CURRENT_PROJECT_VERSION = 57;\n"
        code, updated = self.run_version("1.2.44", source)
        self.assertNotEqual(code, 0)
        self.assertEqual(updated, source)

    def test_release_requires_successful_tests(self):
        jobs = WORKFLOW["jobs"]
        self.assertNotIn("if", jobs["test"])
        self.assertEqual(jobs["release"]["needs"], ["test"])
        self.assertEqual(jobs["release"]["if"], "${{ success() && needs.test.result == 'success' }}")
        self.assertNotIn("skip_tests", json.dumps(WORKFLOW))

    def test_no_expression_interpolation_in_shell(self):
        for job in WORKFLOW["jobs"].values():
            for step in job["steps"]:
                with self.subTest(step=step["name"]):
                    self.assertNotIn("${{", step.get("run", ""))

    def test_api_key_uses_environment_not_argv(self):
        script = STEPS["Write App Store Connect API key"]["run"]
        self.assertNotIn("sys.argv", script)
        self.assertIn('os.environ["APP_STORE_CONNECT_API_KEY"]', script)
        self.assertIn("umask 077", script)
        with tempfile.TemporaryDirectory() as directory:
            env = {**os.environ, "APP_STORE_CONNECT_API_KEY_ID": "fixture-id",
                   "APP_STORE_CONNECT_ISSUER_ID": "fixture-issuer",
                   "APP_STORE_CONNECT_API_KEY": "-----BEGIN fixture-only"}
            result = subprocess.run(["/bin/bash", "-e", "-c", script], cwd=directory,
                                    env=env, capture_output=True, text=True, timeout=10)
            self.assertEqual(result.returncode, 0)
            output = Path(directory) / "fastlane/api_key.json"
            self.assertEqual(json.loads(output.read_text())["key"], env["APP_STORE_CONNECT_API_KEY"])
            self.assertEqual(output.stat().st_mode & 0o777, 0o600)
            self.assertNotIn(env["APP_STORE_CONNECT_API_KEY"], result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
