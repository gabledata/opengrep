# Gable's build of OpenGrep

This repository is Gable's fork of [OpenGrep](https://github.com/opengrep/opengrep).
It carries a small number of parser enhancements on top of upstream releases
and publishes builds of them for Gable's products.

**This is not an official OpenGrep release.** It is not made or endorsed by the
OpenGrep project. Use [upstream OpenGrep](https://github.com/opengrep/opengrep)
unless you specifically need one of the enhancements listed in
[GABLE-MODIFICATIONS.md](GABLE-MODIFICATIONS.md).

## How the fork is organized

- `main` mirrors upstream `main` and receives no Gable commits.
- `gable/vX.Y.Z` base branches carry Gable's enhancements on top of upstream
  release `vX.Y.Z`, one branch per upstream version. A base branch is not
  itself a release: each release is a tag on it, `vX.Y.Z-gable.N`, and a base
  branch holds many over time.
- `fix/<topic>` branches, where present, hold one change each.

Every enhancement this fork carries, and why, is listed in
[GABLE-MODIFICATIONS.md](GABLE-MODIFICATIONS.md). The goal is to carry as few
as possible: an enhancement is dropped once an upstream release includes it.

## Creating a base branch

Run the workflow on this fork's default branch with one published, stable
[upstream release](https://github.com/opengrep/opengrep/releases) per run.

    gh workflow run gable-create-base.yml --repo gabledata/opengrep -f release=v2.2.0

The workflow creates only `gable/v2.2.0` at the upstream tag's commit. It skips
existing branches even if they have advanced. It never pushes tags. The
ordinary setup PR and subsequent changes still go through review.

The fork requires checks even on branch creation. The workflow checks that
the commit is identical to the published release and runs the Linux and macOS
builds and tests on that commit. Dispatch jobs belong to the default branch's
commit, so the workflow also records their verified results on the upstream
commit with links to the jobs. Missing or skipped checks block creation.
The workflow uses the built-in GitHub token and leaves branch rules intact.

Before the setup PR, make the upstream tag available to the fork's notice
checks if it is missing. Verify it points to the same upstream commit.

    git fetch --no-tags https://github.com/opengrep/opengrep.git refs/tags/v2.2.0:refs/tags/v2.2.0
    git push origin refs/tags/v2.2.0

## Changes

Each change is one pull request to its base branch. Its description states
what the change does in terms of OpenGrep's behavior and the evidence for it.
Besides the change itself, the pull request:

- adds an entry for the change to [GABLE-MODIFICATIONS.md](GABLE-MODIFICATIONS.md):
  its kind (upstream-bound or fork-only), what it does, the reason for a
  fork-only change, and when it retires;
- carries the dated notices in a separate commit, written by
  `python3 gable/notices.py --base vX.Y.Z` (the base branch's upstream
  release). The pull request's checks fail while the notices are out of date.

## Releases

Each release provides the `opengrep` executable for Linux x86_64, Linux ARM64
and macOS ARM64, the complete corresponding source, the generic-AST
definitions, the license texts, the list of modifications, a manifest of how
the release was built, and SHA-256 checksums of every file. The executable
reports its build, for example `opengrep --core version: 2.0.0+gable.1.<commit>`.

To cut a release from a base branch:

1. Rehearse it: run the `gable-release` workflow by hand on the base branch
   with the tag the release will use.

       gh workflow run gable-release.yml --ref gable/v2.0.0 -f tag=v2.0.0-gable.3

   A rehearsal runs every check, build and test of a release and keeps the
   assembled files as a workflow artifact for seven days. It does not sign
   them, and it creates no tag, draft or release.
2. Push the tag `vX.Y.Z-gable.N` on the commit that was rehearsed. N is one
   more than the highest existing tag for that base branch. Only maintainers
   can create a release tag.
3. The `gable-release` workflow builds, tests and assembles the release again.
   Its `publish` job then waits for approval in the protected `release`
   environment; once approved, it signs the executables and creates the
   release as a draft.
4. Review the draft and publish it, setting it as the latest release.

A release tag cannot be moved or deleted. If a tag's release fails, fix the
base branch and release under the next N.

## License

OpenGrep is licensed under the GNU Lesser General Public License version 2.1
(see [LICENSE](LICENSE) and [COPYRIGHT](COPYRIGHT)). The changes made by
Gable.ai are distributed under the same license. The generic-AST interface
definitions carry their own linking exception, reproduced in
[gable/licenses/ast_generic_v1-license.txt](gable/licenses/ast_generic_v1-license.txt).

## Reporting problems

This repository does not take issues. Report problems that also occur with an
official OpenGrep build to [OpenGrep](https://github.com/opengrep/opengrep/issues).
