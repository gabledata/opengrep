"""Resolve one upstream release, then create its base after the build succeeds."""

import argparse
import json
import os
import re
from urllib.error import HTTPError
from urllib.request import Request, urlopen

FORK = "repos/gabledata/opengrep"
UPSTREAM = "repos/opengrep/opengrep"
# Names of the jobs in gable-build.yml, as required by the base branch ruleset.
CHECKS = (
    "notices",
    "linux (linux_x86, ubuntu-24.04)",
    "linux (linux_aarch64, ubuntu-24.04-arm)",
    "macos",
)


def api(path, **data):
    headers = {"Accept": "application/vnd.github+json", "Content-Type": "application/json"}
    if os.environ.get("GH_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ["GH_TOKEN"]
    body = json.dumps(data).encode() if data else None
    request = Request("https://api.github.com/" + path, data=body, headers=headers)
    with urlopen(request, timeout=30) as response:
        return json.load(response)


def exists(branch):
    try:
        ref = api(f"{FORK}/git/ref/heads/{branch}")
    except HTTPError as error:
        if error.code == 404:
            return False
        raise
    if ref["ref"] != f"refs/heads/{branch}":
        raise SystemExit("Unexpected branch returned by GitHub")
    print(f"{branch} already exists at {ref['object']['sha']}. Leaving it unchanged.")
    return True


def resolve(tag):
    release = api(f"{UPSTREAM}/releases/tags/{tag}")
    if release["tag_name"] != tag or release["draft"] or release["prerelease"] or not release["published_at"]:
        raise SystemExit(f"{tag} must be a published, stable OpenGrep release")
    # A release's target_commitish can be a moving branch. Resolve the full
    # tag ref to a commit instead, including for annotated tags.
    sha = api(f"{UPSTREAM}/commits/refs/tags/{tag}")["sha"]
    if not re.fullmatch("[0-9a-f]{40}", sha):
        raise SystemExit("Invalid upstream commit")
    return sha


def report_checks(sha):
    # A dispatch records its jobs on the workflow commit. Attach the same
    # results to the upstream SHA the jobs built, with links to the actual logs.
    run = os.environ["GITHUB_RUN_ID"]
    jobs = api(f"{FORK}/actions/runs/{run}/jobs?filter=latest&per_page=100")["jobs"]
    results = {job["name"]: job for job in jobs}
    for name in CHECKS:
        job = results.get("build / " + name)
        if not job or job["conclusion"] != "success":
            raise SystemExit(f"Missing or unsuccessful build job: {name}")
    for name in CHECKS:
        job = results["build / " + name]
        api(f"{FORK}/check-runs", name=name, head_sha=sha, status="completed",
            conclusion=job["conclusion"], details_url=job["html_url"],
            started_at=job["started_at"], completed_at=job["completed_at"])


def create_base(tag, tested_sha=None):
    if not re.fullmatch(r"v(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", tag):
        raise SystemExit("Specify exactly one release in vX.Y.Z form")
    branch = f"gable/{tag}"
    if exists(branch):
        return
    sha = resolve(tag)
    if tested_sha is None:
        print(f"Resolved {tag} to {sha} for {branch}")
        return sha
    if sha != tested_sha:
        raise SystemExit(f"{tag} changed during the build. Run the workflow again.")

    report_checks(sha)
    # POST is create-only. Even a concurrent push between the read and this
    # request cannot result in an update, including a fast-forward.
    try:
        api(f"{FORK}/git/refs", ref=f"refs/heads/{branch}", sha=sha)
    except HTTPError as error:
        if error.code in (409, 422) and exists(branch):
            return
        raise
    print(f"Created {branch} at {sha}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release")
    parser.add_argument("--tested-sha")
    args = parser.parse_args()
    try:
        resolved = create_base(args.release, args.tested_sha)
        if resolved and "GITHUB_OUTPUT" in os.environ:
            with open(os.environ["GITHUB_OUTPUT"], "a") as output:
                print(f"sha={resolved}", file=output)
    except HTTPError as error:
        raise SystemExit(f"GitHub API {error.code} for {error.url}: {error.read().decode()}") from error
