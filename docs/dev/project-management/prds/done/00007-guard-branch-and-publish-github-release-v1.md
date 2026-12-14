---
default_model: sonnet
model_tier_rationale: transcription - exact code and message text given and prototyped; watch the PRD 00006 premise re-check and the edits to its test file
eligibility: grep -q report_partial scripts/release-plugin
---

# Guard the release branch and publish a GitHub Release

Source: the intake note of 2026-12-10 in `docs/dev/project-management/audit-results/backlog-review-2026-12-10.md` ("## Gaps"), claude-strunk PRD 00006 (`publish-github-releases`, on hold there) and the scope note of claude-git-ferry PRD 00004. A throwaway prototype ran every code block and every case below on 2026-12-13, with PRD 00006's edits applied to a scratch copy of the script.

## Overview

### Problem Statement

`scripts/release-plugin` has two gaps:

- No branch guard. It commits, tags and pushes whatever branch the plugin repo is on, and `git push origin master` then pushes a `master` that does not hold the release commit. It also does not check that the local `master` contains `origin/master`, so the push can be rejected after the commit and the tag exist locally.
- No GitHub Release. The script pushes the tag `v$VERSION`, but the Releases page of each plugin repo stays empty. The notes exist in `CHANGELOG.md` only, so watchers get no notification.

Premise: PRD 00006 (`report-release-partial-state`) is done. `scripts/release-plugin` defines `report_partial` and `RELEASE_STAGE`, and `scripts/test_release_plugin.sh` exists. The eligibility check in the frontmatter holds this PRD back until then.

Out of scope: the backfill of Releases for past tags. It is an attended one-off after this PRD ships: run `dev/bin/release publish <version>` for each old tag in each plugin repo. The script does not call claude-git-ferry's `dev/bin/print-release-notes`; it extracts the notes itself, so it works in every plugin repo.

### Target Users

The maintainer who runs `dev/bin/release` in a buvis plugin repo, and users who watch a plugin repo for Releases.

### Success Metrics

- `bash scripts/test_release_plugin.sh` exits 0.
- `bash -n scripts/release-plugin` exits 0.

## Functional Decomposition

### Capability: Release branch guard

Stop before any change unless the plugin repo is on `master` and contains `origin/master`.

#### Feature: Branch and fast-forward check
- **Description**: Abort in the preflight when the plugin repo is not on `master`, or when `master` cannot fast-forward to `origin/master`.
- **Inputs**: the plugin repo at `REPO_ROOT`, its remote `origin`.
- **Outputs**: nothing on success except the `step` line and git's own output; an error and a non-zero exit otherwise. No file, commit, tag or push happens after a failure.
- **Behavior**: insert this block directly after the `checking working tree is clean` block (after its closing `fi`) and before `step "checking CHANGELOG.md has [Unreleased] entries"`:

```bash
step "checking plugin repo is on master and up to date with origin/master"
BRANCH=$(git -C "$REPO_ROOT" branch --show-current)
if [ "$BRANCH" != "master" ]; then
  echo "Error: plugin repo is on branch '${BRANCH:-(detached HEAD)}' - release only from master" >&2
  exit 1
fi
git -C "$REPO_ROOT" pull --ff-only origin master
```

  - A local `master` that is ahead of `origin/master` passes (git prints `Already up to date.`). A local `master` that is behind is fast-forwarded, and the release continues on the new commit. A diverged `master` fails in `git pull`; the `ERR` trap prints `[release] FAILED during: checking plugin repo is on master and up to date with origin/master`.

### Capability: GitHub Release publishing

Create the GitHub Release of a version from its `CHANGELOG.md` section, as the last step of a release and as a command that can run again alone.

#### Feature: gh preflight
- **Description**: Abort before any change when `gh` is missing or not authenticated.
- **Inputs**: `PATH`, the gh login.
- **Outputs**: `Error: gh not in PATH` or `Error: gh is not authenticated - run gh auth login` on stderr, exit 1.
- **Behavior**: change the tools step to `step "checking required tools (jq, git, gh)"` and its loop to `for cmd in jq git gh; do`. Directly after that loop add:

```bash
step "checking gh is authenticated"
gh auth status >/dev/null 2>&1 || { echo "Error: gh is not authenticated - run gh auth login" >&2; exit 1; }
```

#### Feature: Publish function
- **Description**: `publish_release <version>` creates the Release `v<version>` with that version's changelog section as notes.
- **Inputs**: a version with or without a leading `v`; `CHANGELOG` and `REPO_ROOT`.
- **Outputs**: the Release URL that `gh` prints, or a line that says the Release exists; return 1 with an error when the section is missing or empty, or when `gh release create` fails.
- **Behavior**: define the function directly after the `step()` function, with exactly this text:

```bash
# Create the GitHub Release for one version from its CHANGELOG.md section.
# Never creates a tag (--verify-tag). Leaves an existing Release as it is.
publish_release() {
  local version="${1#v}" notes
  if (cd "$REPO_ROOT" && gh release view "v$version" >/dev/null 2>&1); then
    echo "[release] GitHub Release v$version exists already - nothing to publish"
    return 0
  fi
  notes=$(awk -v ver="$version" '
    index($0, "## [" ver "]") == 1 { found = 1; next }
    found && /^## \[/ { exit }
    found && (body || NF) { body = 1; print }
  ' "$CHANGELOG") || return 1
  if [ -z "${notes//[[:space:]]/}" ]; then
    echo "Error: CHANGELOG.md has no notes for v$version" >&2
    return 1
  fi
  (cd "$REPO_ROOT" && gh release create "v$version" --verify-tag --title "v$version" --notes "$notes") || return 1
}
```

  - Each failure returns explicitly (`|| return 1`), so the caller's `ERR` trap fires at the call line. The notes are the lines between the `## [<version>]` heading and the next `## [` heading (or the end of the file), without leading blank lines. `## [0.1.1]` does not match `## [0.1.10]`.

#### Feature: Publish step and partial-state message
- **Description**: A release publishes its GitHub Release last, and a failure there says what is published and how to finish.
- **Inputs**: `VERSION`, `RELEASE_STAGE`, `CURRENT_STEP`, `PLUGIN_NAME`, `REPO_ROOT`.
- **Outputs**: the Release; or the `FAILED during` line and two PARTIAL lines on stderr, exit non-zero.
- **Behavior**: the step runs after the marketplace push, so a `gh` failure cannot leave the marketplace behind the plugin. Directly after `git -C "$MARKETPLACE_ROOT" push origin master` insert:

```bash
RELEASE_STAGE="marketplace-pushed"

step "publishing GitHub Release v$VERSION"
publish_release "$VERSION"
```

  - In `report_partial`, add this branch after the `marketplace-committed` branch:

```bash
    marketplace-pushed)
      echo "[release] PARTIAL: step \"$CURRENT_STEP\" failed after $PLUGIN_NAME v$VERSION was pushed, tagged and bumped in the central marketplace. The GitHub Release is not published." >&2
      echo "[release] Finish by hand in $REPO_ROOT: dev/bin/release publish $VERSION" >&2
      ;;
```

  - The other stages, their messages and all exit codes stay as PRD 00006 left them.

#### Feature: Publish subcommand
- **Description**: `dev/bin/release publish <version>` (the shim passes its arguments on) publishes the Release of a tag that exists, without a bump, a commit or a tag.
- **Inputs**: the word `publish` and one version.
- **Outputs**: as "Feature: Publish function"; `Usage: <script> publish <version>` and exit 1 when the version is missing.
- **Behavior**: insert this block directly after the `publish_release` function and before the `case "$BUMP" in` usage check:

```bash
if [ "$BUMP" = "publish" ]; then
  [ $# -eq 2 ] || { echo "Usage: $0 publish <version>" >&2; exit 1; }
  step "checking required tools (gh)"
  command -v gh >/dev/null || { echo "Error: gh not in PATH" >&2; exit 1; }
  step "publishing GitHub Release v${2#v}"
  publish_release "$2"
  exit 0
fi
```

  - Change the usage line of that `case` to `*) echo "Usage: $0 [patch|minor|major] | publish <version>" >&2; exit 1 ;;`.
  - In the header comment, change the usage line to `#   dev/bin/release [patch|minor|major]   (default: patch)` followed by a new line `#   dev/bin/release publish <version>      (GitHub Release of an existing tag)`, and add `, publishes the GitHub Release` after `pushes it` in the description sentence.
  - In `README.md`, replace `which bumps the plugin, tags it, and updates its entry in` with `which bumps the plugin, tags it, publishes its GitHub Release, and updates its entry in`.

### Capability: Regression tests

Prove each new path in `scripts/test_release_plugin.sh`, and keep the cases of PRD 00006 green.

#### Feature: Fake gh and fixture changes
- **Description**: The test never calls the real `gh`, and each fixture remote holds `master` before the run.
- **Inputs**: the fixture of PRD 00006 (temp root, `plugin/`, `plugin.git/`, `market/`, `market.git/` per case).
- **Outputs**: a fake `gh` first on `PATH` for every case, and a log of its calls per case.
- **Behavior**:
  - The fake `gh` is an executable script in a `bin/` folder of the temp root, put first on `PATH`. It appends its arguments to a per-case log file. Per case, control files change its answers: `auth status` exits 0 unless the case sets "unauthenticated"; `release view` exits 1 unless the case sets "release exists"; `release create` exits 0 unless the case sets "create fails". Any other call exits 2.
  - The fixture pushes the first commit of `plugin/` and of `market/` to its bare remote before a case installs a failure hook, because the branch guard pulls from `origin`.
  - The fixture `CHANGELOG.md` gains two released sections below `## [Unreleased]`: `## [0.1.10] - 2026-02-01` and, last in the file, `## [0.1.0] - 2026-01-01`, each with one `### Added` heading and one bullet.

#### Feature: New test cases
- **Description**: One case per new path, with fixed-string assertions on stderr, the exit status and the fake `gh` log.
- **Inputs**: the fixture above.
- **Outputs**: exit 0 when every case passes; the failure report of PRD 00006's test otherwise.
- **Behavior**: add these cases. "No change" means: `plugin/.claude-plugin/plugin.json` still has version 0.1.0 and `plugin.git` has no tag.
  - success control (extend the existing one): the log holds one `release create` call with the arguments `v0.1.1`, `--verify-tag`, `--title`, `v0.1.1`, `--notes` and a notes value that starts with `### Fixed` and holds the fixture bullet.
  - wrong branch: `plugin/` is on `feature/x`. Stderr has `Error: plugin repo is on branch 'feature/x' - release only from master`. Exit non-zero. No change.
  - detached HEAD: stderr has `Error: plugin repo is on branch '(detached HEAD)' - release only from master`. No change.
  - local ahead: one more local commit. Exit 0.
  - local behind: `plugin.git` has one more commit. Exit 0, and the parent of the release commit is that commit.
  - diverged: one more commit on each side. Stderr has `[release] FAILED during: checking plugin repo is on master and up to date with origin/master`. Exit non-zero. No change.
  - gh unauthenticated: stderr has `Error: gh is not authenticated - run gh auth login`. Exit 1. No change.
  - create fails: stderr has `[release] FAILED during: publishing GitHub Release v0.1.1`, `[release] PARTIAL: step "publishing GitHub Release v0.1.1" failed after demo v0.1.1 was pushed, tagged and bumped in the central marketplace. The GitHub Release is not published.` and `[release] Finish by hand in <plugin>: dev/bin/release publish 0.1.1`. Exit non-zero. The bare marketplace remote holds demo at 0.1.1.
  - `publish 0.1.0`: the log holds a `release create` call for `v0.1.0` whose notes start with `### Added` (last section, ends at the end of the file). Exit 0. No change.
  - `publish v0.1.10`: the call is for `v0.1.10` (middle section, leading `v` removed). Exit 0.
  - `publish 0.1.0` with "release exists": no `release create` call. Stdout has `[release] GitHub Release v0.1.0 exists already - nothing to publish`. Exit 0.
  - `publish 9.9.9` and `publish 0.1.1`: stderr has `Error: CHANGELOG.md has no notes for v9.9.9` (or `v0.1.1`). Exit non-zero. No `release create` call.
  - `publish` without a version: stderr has `publish <version>`. Exit 1.

## Structural Decomposition

### Repository Structure

```
README.md                     # Maps to: Publish subcommand (one sentence)
scripts/
├── release-plugin            # Maps to: Release branch guard, GitHub Release publishing
└── test_release_plugin.sh    # Maps to: Regression tests
```

### Module: release-plugin
- **Maps to capability**: Release branch guard, GitHub Release publishing, Regression tests
- **Location**: `scripts/release-plugin`, `scripts/test_release_plugin.sh`, `README.md`
- **Responsibility**: shared release flow for every buvis plugin repo, and its regression test
- **Exports**:
  - `dev/bin/release publish <version>` - publish the GitHub Release of an existing tag
- New symbols: `publish_release`, `BRANCH`

## Dependency Graph

### Foundation Layer (Phase 0)
No dependencies - built first.

- **test fixture**: the fake `gh`, the pushed remotes and the two changelog sections. Depends on PRD 00006 (done) only.

### Core Layer (Phase 1)
- **release-plugin**: the branch guard, the gh preflight, `publish_release`, the publish step and the subcommand. Depends on [test fixture].

### Integration Layer (Phase 2)
- **docs**: the header comment and `README.md`. Depends on [release-plugin].

## Implementation Phases

### Phase 0: Foundation
**Goal**: a fixture that can carry the new cases, with PRD 00006's cases still green.

**Tasks**:
- [ ] Re-check the premise: `rg -c report_partial scripts/release-plugin` prints 4 or more and `scripts/test_release_plugin.sh` exists. If not, stop and report; change nothing. Then add the fake `gh`, the pushed remotes and the two changelog sections as in "Feature: Fake gh and fixture changes" (no deps) - Acceptance: `bash scripts/test_release_plugin.sh` exits 0 with `scripts/release-plugin` unchanged; `rg -c "release view" scripts/test_release_plugin.sh` prints 1 or more.

**Exit Criteria**: the existing cases pass with the fake `gh` on `PATH`.

### Phase 1: Core
**Goal**: the guard and the publish paths, each with its cases.

**Tasks**:
- [ ] Add the branch guard block as in "Feature: Branch and fast-forward check", with the cases wrong branch, detached HEAD, local ahead, local behind and diverged (depends on: Phase 0) - Acceptance: `bash scripts/test_release_plugin.sh` exits 0 and the test file holds those five cases.
- [ ] Add the gh preflight, `publish_release` and the subcommand block as in their features, with the cases gh unauthenticated and the six `publish` cases (depends on: Phase 0) - Acceptance: `bash scripts/test_release_plugin.sh` exits 0 and the test file holds those cases.
- [ ] Add the stage `marketplace-pushed`, the publish step and the `report_partial` branch as in "Feature: Publish step and partial-state message", with the case create fails and the extended success control (depends on: the two tasks above) - Acceptance: `bash scripts/test_release_plugin.sh` exits 0 and the test file holds the case create fails.

**Exit Criteria**: every case of "Feature: New test cases" is in the test file and passes.

### Phase 2: Integration
**Goal**: the usage text and the README name the new behavior.

**Tasks**:
- [ ] Change the header comment and the usage line of `scripts/release-plugin` and the sentence in `README.md` as in "Feature: Publish subcommand" (depends on: Phase 1) - Acceptance: `rg -c "publish <version>" scripts/release-plugin` prints 3 or more; `rg -c "publishes its GitHub Release" README.md` prints 1.

**Exit Criteria**: `bash -n scripts/release-plugin` exits 0 and `bash scripts/test_release_plugin.sh` exits 0.

## Test Strategy

### Critical Scenarios
- **Happy path**: a release on an up-to-date `master` → Expected: exit 0, one `release create` call with the notes of the new version.
- **Edge case**: local `master` behind `origin/master` → Expected: fast-forward, then the release on top of the remote commit.
- **Edge case**: `publish` for a Release that exists → Expected: no `release create` call, exit 0.
- **Error case**: wrong branch, detached HEAD, diverged `master`, or gh not authenticated → Expected: the error line, non-zero exit, no change.
- **Error case**: `gh release create` fails after the marketplace push → Expected: the PARTIAL lines of stage `marketplace-pushed`, and the marketplace bump stays pushed.

## Risks

- **Shared script, many callers**: each plugin release runs this script through its `dev/bin/release` shim. Mitigation: exit codes stay compatible; the only new output before the plugin push is the two new preflight steps.
- **The test calls the real gh**: a test run without the fake would try to create Releases. Mitigation: the fake `gh` is first on `PATH` for every case, and the fixture remotes are local bare repos, so the real `gh` finds no GitHub repo.
- **The gh token cannot create a Release**: `gh auth status` proves a login, not the permission. Mitigation: the failure comes last, prints the PARTIAL lines, and `dev/bin/release publish <version>` finishes the release.
- **A first release on an empty remote**: `git pull --ff-only origin master` fails when `origin` has no `master`. Mitigation: push the repo once before its first release; the error names the step.
