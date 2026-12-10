---
design: skip
default_model: sonnet
model_tier_rationale: transcription only - exact message text and placement given; the regression test is the one authored file
---

# Report a half-finished release

Source: claude-warden PRD 00022 review (batch 202611291200, findings R2/R4, triage stubs 00037 and 00038, verified 2026-12-04 against `scripts/release-plugin` lines 138-167). Revised 2026-12-10 by the decisions in `docs/dev/project-management/audit-results/backlog-review-2026-12-10.md`.

## Overview

### Problem Statement

`scripts/release-plugin` pushes the plugin repo's `master` (line 139) and tag (line 140) before it stamps, verifies, commits and pushes the central marketplace bump (lines 142-167). When a step after the plugin push fails, nothing says that the release is half done or how to finish it. Five gaps:

- The `ERR` trap prints only the last `step` label and the line. It does not say that the plugin is released while the marketplace still points at the old version.
- The two verification failures (lines 150-154 and 155-161) leave through an explicit `exit 1`. `exit` does not fire the `ERR` trap, so they print only their `Error:` line.
- Lines 163-164 (`git add` and `git commit` of the marketplace) run without their own `step` call, so a commit failure is reported as `FAILED during: verifying central stamp touched only <plugin>`, a step that passed.
- When the `master` push (line 139) succeeds and the tag push (line 140) fails, the plugin is half pushed and nothing reports it.
- When the marketplace push (line 167) fails, the bump is already committed locally, so the recovery is a push, not a new commit.

### Target Users

The maintainer who runs `dev/bin/release` in a buvis plugin repo. That shim pulls this repo and runs `scripts/release-plugin` with the plugin repo as the working directory.

### Success Metrics

- `bash scripts/test_release_plugin.sh` exits 0.
- `bash -n scripts/release-plugin` exits 0.

## Functional Decomposition

### Capability: Partial-release reporting

On every failure after the plugin push, tell the operator which step failed, what is already published, and the commands that finish the release. A failure before the plugin push prints the same output as today.

#### Feature: Release stage tracking
- **Description**: Record how far the release got, so the failure output knows what is already published.
- **Inputs**: success of the plugin `master` push, the plugin tag push, and the central marketplace commit.
- **Outputs**: `RELEASE_STAGE` holds one of four values: empty (nothing pushed), `master-pushed`, `plugin-pushed`, `marketplace-committed`.
- **Behavior**: insert these lines in `scripts/release-plugin`, each placed by the exact code next to it (today's line numbers in parentheses):
  - `RELEASE_STAGE=""` on its own line directly after `CURRENT_STEP=""` (line 31).
  - `RELEASE_STAGE="master-pushed"` directly after `git -C "$REPO_ROOT" push origin master` (line 139).
  - `RELEASE_STAGE="plugin-pushed"` directly after `git -C "$REPO_ROOT" push origin "v$VERSION"` (line 140).
  - `step "committing central marketplace bump for $PLUGIN_NAME"` directly before `git -C "$MARKETPLACE_ROOT" add .claude-plugin/marketplace.json` (line 163).
  - `RELEASE_STAGE="marketplace-committed"` directly after `git -C "$MARKETPLACE_ROOT" commit -m "chore: bump $PLUGIN_NAME to v$VERSION"` (line 164).
  - A rejected plugin `master` push leaves the stage empty: nothing was published, so it counts as a failure before the plugin push.

#### Feature: Partial-state message
- **Description**: Print what is published and how to finish, on every failure after the plugin push.
- **Inputs**: `RELEASE_STAGE`, `CURRENT_STEP`, `PLUGIN_NAME`, `VERSION`, `REPO_ROOT`, `MARKETPLACE_ROOT`.
- **Outputs**: two lines on stderr, or nothing when `RELEASE_STAGE` is empty.
- **Behavior**: define `report_partial` directly above `on_error`, with exactly this text:

```bash
report_partial() {
  case "$RELEASE_STAGE" in
    master-pushed)
      echo "[release] PARTIAL: step \"$CURRENT_STEP\" failed after $PLUGIN_NAME master was pushed. Tag v$VERSION is not pushed and the central marketplace is not bumped." >&2
      echo "[release] Finish by hand: in $REPO_ROOT push origin v$VERSION, then in $MARKETPLACE_ROOT set the $PLUGIN_NAME entry in .claude-plugin/marketplace.json to $VERSION, commit \"chore: bump $PLUGIN_NAME to v$VERSION\", push origin master." >&2
      ;;
    plugin-pushed)
      echo "[release] PARTIAL: step \"$CURRENT_STEP\" failed after $PLUGIN_NAME v$VERSION was pushed and tagged. The central marketplace is not bumped." >&2
      echo "[release] Finish by hand in $MARKETPLACE_ROOT: set the $PLUGIN_NAME entry in .claude-plugin/marketplace.json to $VERSION, commit \"chore: bump $PLUGIN_NAME to v$VERSION\", push origin master." >&2
      ;;
    marketplace-committed)
      echo "[release] PARTIAL: step \"$CURRENT_STEP\" failed after $PLUGIN_NAME v$VERSION was pushed and tagged. The central marketplace bump is committed but not pushed." >&2
      echo "[release] Finish by hand in $MARKETPLACE_ROOT: push the committed marketplace bump with git push origin master." >&2
      ;;
  esac
}
```

  - A `case` with no matching branch returns 0, so the call never trips `set -e`. It expands `PLUGIN_NAME` and `VERSION` only in a non-empty stage, so `set -u` cannot fire on an early failure.
  - Call `report_partial` in three places:
    - in `on_error`, directly after `echo "[release] exit $exit_code at line $line" >&2` and before `exit "$exit_code"`;
    - in the block at lines 150-154 (no central entry stamped), directly before its `exit 1`;
    - in the block at lines 155-161 (other entries changed), directly before its `exit 1`.
  - Exit codes stay as they are: both blocks keep `exit 1`, `on_error` keeps `exit "$exit_code"`, success exits 0.
  - Expected stderr lines per path. The test fixture releases a plugin named demo from 0.1.0 with a `patch` bump, so the version is 0.1.1. `<plugin>` and `<market>` stand for the values of `REPO_ROOT` and `MARKETPLACE_ROOT`. Each line below is one full stderr line.
    - Plugin `master` push rejected (before the plugin push): `[release] FAILED during: pushing master + tag`. No stderr line contains the string "PARTIAL". Exit status non-zero.
    - Tag push rejected after the `master` push (stage `master-pushed`): `[release] FAILED during: pushing master + tag`, then
      `[release] PARTIAL: step "pushing master + tag" failed after demo master was pushed. Tag v0.1.1 is not pushed and the central marketplace is not bumped.` and
      `[release] Finish by hand: in <plugin> push origin v0.1.1, then in <market> set the demo entry in .claude-plugin/marketplace.json to 0.1.1, commit "chore: bump demo to v0.1.1", push origin master.` Exit status non-zero.
    - No central entry stamped (lines 150-154, stage `plugin-pushed`): `Error: no central marketplace entry named demo was stamped to v0.1.1`, then
      `[release] PARTIAL: step "verifying central stamp touched only demo" failed after demo v0.1.1 was pushed and tagged. The central marketplace is not bumped.` and
      `[release] Finish by hand in <market>: set the demo entry in .claude-plugin/marketplace.json to 0.1.1, commit "chore: bump demo to v0.1.1", push origin master.` Exit status 1.
    - Other entries changed (lines 155-161, stage `plugin-pushed`): `Error: central stamp changed other plugins' entries - reverting, not pushing`, then the same PARTIAL and Finish lines as the previous path. Exit status 1.
    - Marketplace commit rejected (stage `plugin-pushed`): `[release] FAILED during: committing central marketplace bump for demo`, then
      `[release] PARTIAL: step "committing central marketplace bump for demo" failed after demo v0.1.1 was pushed and tagged. The central marketplace is not bumped.` and the same Finish line as the two verification paths. Exit status non-zero.
    - Marketplace push rejected (stage `marketplace-committed`): `[release] FAILED during: pushing marketplace`, then
      `[release] PARTIAL: step "pushing marketplace" failed after demo v0.1.1 was pushed and tagged. The central marketplace bump is committed but not pushed.` and
      `[release] Finish by hand in <market>: push the committed marketplace bump with git push origin master.` No stderr line contains the string "set the". Exit status non-zero.
    - No failure injected: exit status 0, stdout contains `released demo v0.1.1`, no stderr line contains the string "PARTIAL".

#### Feature: Regression test
- **Description**: `scripts/test_release_plugin.sh` runs a copy of `scripts/release-plugin` against throwaway git repos with local bare remotes, injects one failure per case, and asserts the lines in "Feature: Partial-state message".
- **Inputs**: `scripts/release-plugin`; `bash`, `git`, `jq` and POSIX tools only (no new dependency).
- **Outputs**: exit 0 when every case passes. On the first failed assertion it prints the case name, the expected text and the captured stderr, and exits non-zero.
- **Behavior**:
  - Isolation: make one temp root with mktemp, resolve it to its physical path (`pwd -P`; on macOS `/var` is a symlink and the messages carry physical paths), and remove it on exit with a `trap`. Export `GIT_CONFIG_NOSYSTEM=1` and `GIT_CONFIG_GLOBAL=<root>/gitconfig`, a file that sets a user name, a user email and `master` as the default branch, so the host's global hooks, signing or branch settings cannot change a result. Never run `scripts/release-plugin` from its real location: it derives `MARKETPLACE_ROOT` from its own path, so it would stamp this repo's real marketplace and push to the real origin.
  - Fixture, built fresh for every case under `<root>/<case>/`:
    - plugin repo `plugin/` on `master`: `.claude-plugin/plugin.json` with name demo and version 0.1.0, `.claude-plugin/marketplace.json` with one plugins entry (demo, 0.1.0), and `CHANGELOG.md` with `## [Unreleased]` followed by a `### Fixed` heading and one bullet; all committed; remote origin is the bare repo `plugin.git/`.
    - marketplace repo `market/` on `master`: `.claude-plugin/marketplace.json` with two plugins entries (demo 0.1.0, other 1.0.0) and a copy of `scripts/release-plugin` at `scripts/release-plugin` with mode 755; both committed, so the preflight sees a clean tree; remote origin is the bare repo `market.git/`.
    - run: from `plugin/`, execute `<root>/<case>/market/scripts/release-plugin patch`; capture stdout and stderr in separate files and record the exit status.
  - Injected failure per case (each hook or helper script is created executable):
    - plugin `master` push rejected: `plugin.git/hooks/pre-receive` exits 1.
    - tag push rejected: `plugin.git/hooks/pre-receive` reads its stdin and exits 1 when a ref name starts with `refs/tags/`, else exits 0.
    - no central entry stamped: the marketplace file in `market/` holds only the entry named other (1.0.0).
    - other entries changed: a committed `plugin/dev/bin/release-build` sets the version of the entry named other to 9.9.9 in `market/.claude-plugin/marketplace.json` (the script runs it after the preflight and before the plugin commit).
    - marketplace commit rejected: `market/.git/hooks/pre-commit` exits 1, installed after the fixture's own commits.
    - marketplace push rejected: `market.git/hooks/pre-receive` exits 1.
    - success control: nothing injected.
  - Assertions: fixed-string matches of the full lines in "Feature: Partial-state message", with `<plugin>` and `<market>` replaced by the fixture's physical paths, plus each path's exit status rule and its absence checks.

## Structural Decomposition

### Repository Structure

```
scripts/
├── release-plugin            # Maps to: Partial-release reporting (Release stage tracking, Partial-state message)
└── test_release_plugin.sh    # Maps to: Regression test
```

### Module: release-plugin
- **Maps to capability**: Partial-release reporting
- **Location**: `scripts/release-plugin`, `scripts/test_release_plugin.sh`
- **Responsibility**: shared release flow for every buvis plugin repo, and its regression test
- **Exports**: none (scripts)
- New symbols: `RELEASE_STAGE`, `report_partial`, `scripts/test_release_plugin.sh`

## Dependency Graph

### Foundation Layer (Phase 0)
No dependencies - built first.

- **release-plugin**: stage tracking, the partial-state message and the regression test.

### Core Layer (Phase 1)
- None: the whole change is the Phase 0 task.

### Integration Layer (Phase 2)
- None.

## Implementation Phases

### Phase 0: Foundation
**Goal**: every failure after the plugin push names the failed step, what is published, and how to finish; a regression test proves each path.

**Tasks**:
- [ ] Add `RELEASE_STAGE`, `report_partial`, its three calls and the marketplace commit `step` to `scripts/release-plugin` exactly as in "Feature: Release stage tracking" and "Feature: Partial-state message", and write `scripts/test_release_plugin.sh` as in "Feature: Regression test" (no deps) - Acceptance: `bash -n scripts/release-plugin` exits 0; `bash scripts/test_release_plugin.sh` exits 0, and it asserts the PARTIAL and Finish lines for the tag push failure, both verification `exit 1` paths, the marketplace commit failure and the marketplace push failure, the absence of any PARTIAL line when the plugin `master` push is rejected, and exit 0 with no PARTIAL line on the success control.

**Exit Criteria**: both Acceptance commands exit 0.

### Phase 1: Core
**Goal**: none; the change fits in Phase 0.

**Tasks**: none.

**Exit Criteria**: none.

### Phase 2: Integration
**Goal**: none.

**Tasks**: none.

**Exit Criteria**: none.

## Test Strategy

### Critical Scenarios
- **Happy path**: no injected failure → Expected: exit 0, no PARTIAL line.
- **Edge case**: tag push rejected after the `master` push succeeded → Expected: the half-pushed PARTIAL line; the Finish line starts with the tag push.
- **Error case**: a verification `exit 1`, a marketplace commit failure or a marketplace push failure → Expected: that path's PARTIAL and Finish lines; the push path never says "set the".
- **Error case**: plugin `master` push rejected → Expected: today's output, no PARTIAL line.

## Risks

- **Shared script, many callers**: `scripts/release-plugin` is reached through the `dev/bin/release` shims of claude-strunk and claude-git-ferry; on 2026-12-10 the local checkouts of claude-aegis, claude-agoge, claude-autopilot (frozen), claude-checkup and claude-warden had the same shim. Each shim pulls this repo and then runs the script, so a change here reaches every plugin release at once. Mitigation: keep the exit codes compatible (non-zero on any failure, 0 on success) and keep the output before the plugin push unchanged.
- **Test touches the real marketplace**: run from `scripts/`, the script would stamp this repo's `.claude-plugin/marketplace.json` and push to the real origin. Mitigation: the test runs only a copy inside its temp marketplace repo, with local bare remotes.
- **Host git config changes results**: a global hooks path, tag or commit signing, or another default branch would break or bypass the injected failures. Mitigation: the test sets `GIT_CONFIG_NOSYSTEM=1` and its own global config file.
