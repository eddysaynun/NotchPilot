import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import github_release as release


class ReleaseChecks(unittest.TestCase):
    run_info = dict(head_sha="abc", head_branch="main", event="push", id=42,
                    run_attempt=2, html_url="ci", status="completed", conclusion="success")

    def test_only_success_is_accepted(self):
        for status, result in [("queued", None), ("in_progress", None), ("completed", "cancelled"),
                               ("completed", "failure"), ("completed", "skipped")]:
            with self.assertRaises(SystemExit):
                release.require_success(dict(self.run_info, status=status, conclusion=result))
        self.assertEqual(release.require_success(self.run_info), ("42", "2"))

    def test_only_main_push_for_same_sha(self):
        for changes in [dict(head_sha="older"), dict(head_branch="other"), dict(event="pull_request")]:
            with patch.object(release, "api", return_value={"workflow_runs": [dict(self.run_info, **changes)]}):
                with self.assertRaises(SystemExit):
                    release.current_ci("abc")
        with patch.object(release, "api", return_value={"workflow_runs": []}):
            with self.assertRaises(SystemExit):
                release.current_ci("abc")

    @patch.object(release, "check_source", return_value="abc")
    @patch.object(release, "current_ci", return_value=run_info)
    def test_reject_old_attempt_or_run(self, *_):
        for run, attempt in [("41", "2"), ("42", "1")]:
            with patch.dict(os.environ, CI_RUN=run, CI_ATTEMPT=attempt):
                with self.assertRaises(SystemExit):
                    release.check_ci()

    @patch.object(release, "check_source", return_value="abc")
    @patch.object(release.time, "sleep")
    def test_gate_waits_and_pins_artifact(self, sleep, _):
        waiting = dict(self.run_info, status="in_progress", conclusion=None)
        with tempfile.TemporaryDirectory() as folder:
            outputs = Path(folder) / "outputs"
            with patch.dict(os.environ, GITHUB_OUTPUT=str(outputs), EXPECTED_SHA="abc"):
                with patch.object(release, "current_ci", side_effect=[waiting, self.run_info]):
                    release.gate()
            sleep.assert_called_once()
            self.assertEqual(outputs.read_text(), "run=42\nattempt=2\n")

    @patch.object(release, "check_source", return_value="abc")
    def test_dispatch_race_fails(self, _):
        with patch.dict(os.environ, EXPECTED_SHA="different"):
            with self.assertRaises(SystemExit):
                release.gate()

    def test_no_overwriting_published_tags(self):
        with patch.object(release, "api", return_value=[{"ref": "refs/tags/v1.2.3"}]):
            with self.assertRaises(SystemExit):
                release.publish("v1.2.3", "1.2.3", None, [], "abc", False)
