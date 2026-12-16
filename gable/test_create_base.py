"""Run with python3 -m unittest discover -s gable."""

import os
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import create_base as base


TAG = "v2.2.0"
SHA = "a" * 40
BRANCH = "refs/heads/gable/v2.2.0"


def error(status):
    return HTTPError("test", status, "test", {}, None)


class CreateBaseTest(unittest.TestCase):
    def setUp(self):
        self.release = dict(tag_name=TAG, draft=False, prerelease=False, published_at="2026-12-16")
        self.jobs = [
            dict(name="build / " + name, conclusion="success", html_url=f"https://github.com/job/{i}",
                 started_at="2026-12-16T10:00:00Z", completed_at="2026-12-16T10:30:00Z")
            for i, name in enumerate(base.CHECKS)
        ]
        self.branch = None
        self.conflict = None
        self.posts = []
        self.api = self.enter_patch(patch.object(base, "api", side_effect=self.request))
        self.enter_patch(patch.dict(os.environ, GITHUB_RUN_ID="42"))

    def enter_patch(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def request(self, path, **data):
        if data:
            self.posts.append((path, data))
            if path == "repos/gabledata/opengrep/git/refs":
                if self.conflict:
                    raise error(self.conflict)
                self.branch = data["sha"]
            return {}
        if path == "repos/gabledata/opengrep/git/ref/heads/gable/v2.2.0":
            if self.branch is None:
                raise error(404)
            return {"ref": BRANCH, "object": {"sha": self.branch}}
        if path == "repos/opengrep/opengrep/releases/tags/v2.2.0":
            return self.release
        if path == "repos/opengrep/opengrep/commits/refs/tags/v2.2.0":
            return {"sha": SHA}
        if path == "repos/gabledata/opengrep/actions/runs/42/jobs?filter=latest&per_page=100":
            return {"jobs": self.jobs}
        self.fail(path)

    def test_only_the_requested_branch_once(self):
        self.assertEqual(base.create_base(TAG), SHA)
        self.assertFalse(self.posts)
        base.create_base(TAG, SHA)
        self.assertEqual(self.posts[-1], ("repos/gabledata/opengrep/git/refs", {"ref": BRANCH, "sha": SHA}))
        self.assertEqual(len(self.posts), 5)
        for (path, data), job in zip(self.posts[:-1], self.jobs):
            self.assertEqual(path, "repos/gabledata/opengrep/check-runs")
            self.assertEqual(data["head_sha"], SHA)
            self.assertEqual("build / " + data["name"], job["name"])
            self.assertEqual(data["details_url"], job["html_url"])
        self.posts.clear()
        self.branch = "b" * 40
        self.assertIsNone(base.create_base(TAG))
        base.create_base(TAG, SHA)
        self.assertFalse(self.posts)

    def test_invalid_input_never_reaches_api(self):
        for tag in ("", "latest", "main", SHA, "v1.0", "v2.2.0-rc.1", "v2.2.0-gable.1",
                    "v2.2.0/v1", "v2.2.0,v2.0.0", "v02.2.0", "v2.2.0\n"):
            with self.subTest(tag=tag), self.assertRaises(SystemExit):
                base.create_base(tag)
        self.api.assert_not_called()

    def test_requires_exact_published_stable_release(self):
        for key, value in (("draft", True), ("prerelease", True), ("published_at", None), ("tag_name", "v2.2.1")):
            with patch.dict(self.release, {key: value}), self.assertRaises(SystemExit):
                base.create_base(TAG)
        self.assertFalse(self.posts)

    def test_moved_tag(self):
        with self.assertRaises(SystemExit):
            base.create_base(TAG, "b" * 40)
        self.assertFalse(self.posts)

    def test_unverified_jobs_cannot_publish_any_checks(self):
        for result in ("skipped", "failure", None, "cancelled"):
            self.jobs[-1]["conclusion"] = result
            with self.assertRaises(SystemExit):
                base.create_base(TAG, SHA)
        self.jobs.pop()
        with self.assertRaises(SystemExit):
            base.create_base(TAG, SHA)
        self.assertFalse(self.posts)

    def test_racing_creator_keeps_the_other_commit(self):
        self.conflict = 422
        with patch.object(base, "exists", side_effect=[False, True]) as exists:
            base.create_base(TAG, SHA)
            self.assertEqual(exists.call_count, 2)
        self.assertEqual(len(self.posts), 5)

    def test_creation_errors_are_not_silenced(self):
        for status in (403, 409, 422):
            self.conflict = status
            with self.assertRaises(HTTPError):
                base.create_base(TAG, SHA)

    def test_read_failure_is_not_an_absent_branch(self):
        self.api.side_effect = error(403)
        with self.assertRaises(HTTPError):
            base.create_base(TAG, SHA)
        self.api.assert_called_once()
