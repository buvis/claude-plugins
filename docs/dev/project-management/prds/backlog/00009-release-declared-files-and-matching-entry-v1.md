---
design: skip
lane: full
rework_cap: 2
default_model: sonnet
model_tier_rationale: every script edit carries its exact bash and message text; one existing fixture helper changes, pinned by an rg -c premise; each rule has a named failing case
---
# Release only declared files, and refuse a central entry of another repo

Source: QA findings 8 and 14 of `docs/dev/project-management/audit-results/agoge-2026-12-14.md`, open in `docs/dev/project-management/reviews/202612140927-triage.md`; worktree plan `docs/dev/project-management/plans/next-master.md`, step 8. No discovery doc backs this PRD: the QA report states the problem, the options and the evidence.

Target repo: `buvis/claude-plugins` at `4f59003` or later on master. Every path below is relative to that repo.

## Overview

### Problem Statement

Checked against `scripts/release-plugin` at `4f59003` (2026-12-30). Both findings are still open.

Finding 8: the step "committing release" runs `git add -A`. The preflight refuses untracked files that exist before the release (case 26, `2f81866`). It does not see files that `dev/bin/release-checks` or `dev/bin/release-build` make during the release. A log, a token file or a scratch note from a hook goes into the release commit, the tag and the public repo. In the QA fixture, `v0.1.1:local-token.txt` and `v0.1.1:scratch-notes.txt` reached the remote. A leaked secret must then be rotated.

Finding 14: the script stamps the central entry whose `name` equals `.name` of the plugin's `plugin.json`. It never checks that the entry is for this repo. A copy-paste error in `.name` moves another plugin's version and `source.ref` (since PRD 00008) to the wrong release. In the QA fixture, a repo named `other` moved the `other` entry from 1.0.0 to 0.1.1 with exit 0.

### Target Users

The owner and agents who release a buvis plugin with `dev/bin/release` (the shim of this shared script), and every user who installs from the `buvis-plugins` marketplace.

### Success Metrics

- A file that a hook makes, and that is not stamped or declared, never reaches a release commit. The release stops before the commit and names the file.
- A central entry whose `source.url` names another repo than the plugin's `origin` stops the release before any change.
- `bash scripts/test_release_plugin.sh` passes, with each case named in the Test Strategy.

## Functional Decomposition

### Capability: Release commit content

The release commit takes the files that the script stamps and the paths that the plugin repo declares. Owner direction: the recommended option of finding 8 (triage of 2026-12-14 marks it open for a PRD, plan step 8).

#### Feature: Declared build outputs
- **Description**: A plugin repo lists the paths that `dev/bin/release-build` writes in the file `dev/release-outputs`. The QA report says only "declared build outputs", so the name and place are chosen here (guess).
- **Inputs**: `dev/release-outputs`, when present: one path per line, relative to the repo root. Blank lines and lines that start with `#` are skipped.
- **Outputs**: the list of declared paths, read in preflight.
- **Behavior**: a line must match `^[A-Za-z0-9._][A-Za-z0-9._/-]*$` and have no `.` or `..` part. Otherwise the release stops in preflight, before any change. A missing file means no declared outputs.

#### Feature: Release-checks leave no files
- **Description**: after `dev/bin/release-checks`, the clean-tree check runs again.
- **Inputs**: the working tree after the hook.
- **Outputs**: exit 1 and the `git status --short --untracked-files=normal` lines when the hook left changes.
- **Behavior**: the stop comes before the version stamp, so nothing needs an undo.

#### Feature: Staging by name
- **Description**: the release commit stages only `CHANGELOG.md`, `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`, `package.json` (when present) and each declared path.
- **Inputs**: the stamped tree after `dev/bin/release-build`.
- **Outputs**: a release commit with only those paths, or exit 1 before the commit.
- **Behavior**: a declared path that does not exist stops the release before staging. After staging, each tracked file with unstaged changes and each untracked file that `.gitignore` does not hide is a leftover. Leftovers stop the release before the commit: the error names them and prints an undo. `git ls-files --others` ignores `status.showUntrackedFiles`, so a file that config hides still counts.

### Capability: Central entry identity

#### Feature: Entry matches origin
- **Description**: preflight compares the central entry's `source.url` with `remote.origin.url` of the plugin repo. Owner direction: the recommended option of finding 14.
- **Inputs**: the first central entry named `$PLUGIN_NAME`; `git config --get remote.origin.url` (the raw value, before an `insteadOf` rewrite) (unverified library claim).
- **Outputs**: exit 1 with one error line, before any change, when they differ.
- **Behavior**: both URLs reduce to `buvis/<repo>` in lower case. Accepted forms: `https://github.com/`, `git@github.com:` and `ssh://git@github.com/` prefixes, each with or without `.git` and a trailing `/`. A URL outside `github.com/buvis` reduces to nothing and is refused.

## Structural Decomposition

### Repository Structure

```
scripts/
├── release-plugin            # Maps to: Release commit content, Central entry identity
└── test_release_plugin.sh    # Maps to: the cases of the Test Strategy
CHANGELOG.md                  # Fixed entries
```

### Module: release script
- **Maps to capability**: Release commit content, Central entry identity
- **Responsibility**: refuse undeclared release content and a central entry of another repo.
- **Location**: `scripts/release-plugin`
- **Exports**: none (script). New shell names: `repo_slug`, `RELEASE_OUTPUTS`, `STAGED_PATHS`.
- **New symbols**: `repo_slug`, `RELEASE_OUTPUTS`, `STAGED_PATHS`, `dev/release-outputs`

### Module: release tests
- **Maps to capability**: both, through the cases of the Test Strategy
- **Responsibility**: prove each rule with a fixture that fails without it.
- **Location**: `scripts/test_release_plugin.sh`
- **Exports**: none (script). New helper: `assert_nothing_committed`.
- **New symbols**: `assert_nothing_committed`

### Module: changelog
- **Maps to capability**: both
- **Location**: `CHANGELOG.md`
- **Exports**: two `### Fixed` bullets under `## [Unreleased]`.

## Dependency Graph

### Foundation Layer (Phase 0)
No dependencies - built first.

- **release tests (fixture origin)**: the fixture plugin gets a GitHub `origin` URL, so that the identity check has a real value to read.

### Core Layer (Phase 1)
- **release script**: Depends on [release tests (fixture origin)]. Without the fixture change every existing case stops at the new identity check.

### Integration Layer (Phase 2)
- **release tests (new cases)**, **changelog**: Depend on [release script].

## Implementation Phases

### Phase 0: Foundation
**Goal**: the fixture plugin repo has the origin shape of a real plugin.

**Tasks**:
- [ ] Task 0.1 (no deps): in `setup_fixture` of `scripts/test_release_plugin.sh`, replace `git -C "$plugin" remote add origin "$plugin_bare"` with `git -C "$plugin" remote add origin "${DEMO_ORIGIN:-https://github.com/buvis/claude-demo.git}"` followed by `git -C "$plugin" config url."$plugin_bare".insteadOf "${DEMO_ORIGIN:-https://github.com/buvis/claude-demo.git}"`. Premise: `rg -c 'remote add origin "\$plugin_bare"' scripts/test_release_plugin.sh` prints 1 at execution time. When it does not, skip the task and report. No other existing line changes. Acceptance: `bash scripts/test_release_plugin.sh` passes on the unchanged script.

**Exit Criteria**: the existing suite passes with the new fixture origin.

### Phase 1: Core
**Goal**: the script enforces both rules.

**Tasks**:
- [ ] Task 1.1 (depends on: Task 0.1): in `scripts/release-plugin`, directly after the `jq -e ... any(.plugins[]; .name == $name)` check, add:
  ```bash
  # A wrong .name in plugin.json would stamp the entry of another plugin.
  step "checking the central entry for $PLUGIN_NAME points to this repo"
  repo_slug() { # URL -> lower-case buvis/<repo>; nothing for a URL outside github.com/buvis
    local u
    u=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]'); u="${u%/}"; u="${u%.git}"
    case "$u" in
      https://github.com/*) u="${u#https://github.com/}" ;;
      git@github.com:*) u="${u#git@github.com:}" ;;
      ssh://git@github.com/*) u="${u#ssh://git@github.com/}" ;;
      *) return 0 ;;
    esac
    if [[ "$u" =~ ^buvis/[a-z0-9][a-z0-9._-]*$ ]]; then printf '%s\n' "$u"; fi
  }
  ENTRY_URL=$(jq -r --arg name "$PLUGIN_NAME" 'first(.plugins[] | select(.name == $name)) | .source.url // empty' "$MARKETPLACE")
  ORIGIN_URL=$(git -C "$REPO_ROOT" config --get remote.origin.url || true)
  ENTRY_SLUG=$(repo_slug "$ENTRY_URL")
  ORIGIN_SLUG=$(repo_slug "$ORIGIN_URL")
  [ -n "$ENTRY_SLUG" ] || { echo "Error: the central entry $PLUGIN_NAME has source.url '$ENTRY_URL' - expected https://github.com/buvis/<repo>.git" >&2; exit 1; }
  [ -n "$ORIGIN_SLUG" ] || { echo "Error: origin of $REPO_ROOT is '$ORIGIN_URL' - expected a github.com/buvis repository" >&2; exit 1; }
  [ "$ENTRY_SLUG" = "$ORIGIN_SLUG" ] || { echo "Error: the central entry $PLUGIN_NAME is for $ENTRY_SLUG, but origin of $REPO_ROOT is $ORIGIN_SLUG - check .name in .claude-plugin/plugin.json" >&2; exit 1; }
  ```
  Acceptance: the cases `refuses an entry for another repo`, `refuses an origin outside github.com/buvis`, `refuses an entry with no source url` and `accepts the ssh and mixed-case forms of origin` pass.
- [ ] Task 1.2 (depends on: Task 0.1): in `scripts/release-plugin`, directly after the "checking working tree is clean" block, add:
  ```bash
  RELEASE_OUTPUTS=()
  if [ -f "$REPO_ROOT/dev/release-outputs" ]; then
    step "reading declared build outputs from dev/release-outputs"
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in ''|'#'*) continue ;; esac
      if [[ ! "$line" =~ ^[A-Za-z0-9._][A-Za-z0-9._/-]*$ ]] || [[ "/$line/" == */./* ]] || [[ "/$line/" == */../* ]]; then
        echo "Error: dev/release-outputs line '$line' - expected a path relative to the repo root, without . or .. parts" >&2
        exit 1
      fi
      RELEASE_OUTPUTS+=("$line")
    done < "$REPO_ROOT/dev/release-outputs"
  fi
  ```
  Acceptance: the case `refuses a declared path with a .. part` passes.
- [ ] Task 1.3 (depends on: Task 0.1): in `scripts/release-plugin`, inside the `if [ -x "$REPO_ROOT/dev/bin/release-checks" ]` block, after the hook call, add:
  ```bash
    step "checking dev/bin/release-checks left the working tree clean"
    if [ -n "$(git -C "$REPO_ROOT" status --porcelain --untracked-files=normal)" ]; then
      echo "Error: dev/bin/release-checks left changes - nothing is stamped yet; remove them or put them in .gitignore" >&2
      git -C "$REPO_ROOT" status --short --untracked-files=normal >&2
      exit 1
    fi
  ```
  Acceptance: the case `release-checks leftover stops before the stamp` passes.
- [ ] Task 1.4 (depends on: Task 1.2): in `scripts/release-plugin`, replace the line `git -C "$REPO_ROOT" add -A` under step "committing release v$VERSION" with this block before that step:
  ```bash
  step "staging the stamped files and the declared build outputs"
  STAGED_PATHS=(CHANGELOG.md .claude-plugin/plugin.json .claude-plugin/marketplace.json)
  if [ -f "$PACKAGE_JSON" ]; then STAGED_PATHS+=(package.json); fi
  for path in ${RELEASE_OUTPUTS[@]+"${RELEASE_OUTPUTS[@]}"}; do
    [ -e "$REPO_ROOT/$path" ] || { echo "Error: declared build output $path does not exist after the build - nothing is committed" >&2; exit 1; }
    STAGED_PATHS+=("$path")
  done
  git -C "$REPO_ROOT" add -A -- "${STAGED_PATHS[@]/#/:(literal)}"
  LEFTOVER=$( { git -C "$REPO_ROOT" diff --name-only; git -C "$REPO_ROOT" ls-files --others --exclude-standard; } | sort -u)
  if [ -n "$LEFTOVER" ]; then
    echo "Error: the release changed files that it does not stamp and dev/release-outputs does not declare - nothing is committed:" >&2
    printf '%s\n' "$LEFTOVER" | sed 's/^/  /' >&2
    echo "[release] Undo in $REPO_ROOT, then run the release again: git reset -q, then git checkout -- ., then remove the untracked files that the release made (git status --untracked-files=normal lists them). To release a file, declare its path in dev/release-outputs. To keep it out, put it in .gitignore." >&2
    exit 1
  fi
  ```
  The step "committing release v$VERSION" keeps only `git -C "$REPO_ROOT" commit -m "chore: release v$VERSION"`. The `${RELEASE_OUTPUTS[@]+...}` form keeps an empty list safe under `set -u` in bash 3.2. In the header comment, after the line `#   dev/bin/release-build    after the bump, before the commit: build artifacts`, add the two lines `#   dev/release-outputs      paths that release-build writes, one per line; the` and `#                            release commit takes only these and the stamped files`. Premise: `rg -c 'add -A$' scripts/release-plugin` prints 1 at execution time. When it does not, skip and report. Acceptance: the cases `the release commit takes only the stamped files`, `declared outputs are committed`, `an undeclared build file stops before the commit`, `an undeclared change to a tracked file stops before the commit`, `a hidden build file stops before the commit` and `a missing declared output stops before the commit` pass.
- [ ] Task 1.5 (depends on: Task 1.4): in `scripts/release-plugin`, replace the two comment lines above the clean-tree check, `# --untracked-files: the release commit takes in each untracked file (git add` and `# -A), also one that status.showUntrackedFiles=no hides from a plain status.`, with `# --untracked-files: an untracked file stops the release, also one that` and `# status.showUntrackedFiles=no hides from a plain status.` Acceptance: `rg -c 'add -A$|takes in each untracked file' scripts/release-plugin` prints nothing and exits 1.

**Exit Criteria**: `bash -n scripts/release-plugin` exits 0 and the cases of Tasks 1.1 to 1.4 pass.

### Phase 2: Integration
**Goal**: tests and changelog record the change.

**Tasks**:
- [ ] Task 2.1 (depends on: Phase 1): in `scripts/test_release_plugin.sh`, before the final `echo "All release-plugin ..."`, add the helper `assert_nothing_committed case_name market_sha` (the subject of the plugin `HEAD` is not `chore: release v0.1.1`, the plugin repo and `plugin.git` have no tags, and `market.git` master equals `market_sha`) and the cases of the Test Strategy, each with the name given there. Fixture variants: `DEMO_ORIGIN=<url> setup_fixture`; hooks are written as in case 3b and committed before the run; `dev/release-outputs` is committed with them. Acceptance: `bash scripts/test_release_plugin.sh` passes. Against the script at `4f59003`, the cases `refuses an entry for another repo`, `an undeclared build file stops before the commit` and `a hidden build file stops before the commit` fail. No existing case is deleted or changed.
- [ ] Task 2.2 (depends on: Phase 1): in `CHANGELOG.md` under `## [Unreleased]`, add `### Fixed` with `- **release**: release commits take only the stamped files and the paths in dev/release-outputs; a file that a release hook makes stops the release` and `- **release**: refuse to stamp a central marketplace entry whose source.url names another repo than the plugin's origin`. Acceptance: `rg -c '^- \*\*release\*\*' CHANGELOG.md` is 2 more than before the edit.

**Exit Criteria**: `bash scripts/test_release_plugin.sh` and `node --test scripts/validate-versions.test.mjs` pass. `git diff --name-only 4f59003` of the build lists no file outside `scripts/release-plugin`, `scripts/test_release_plugin.sh`, `CHANGELOG.md` and `docs/dev/project-management/`.

## Test Strategy

### Critical Scenarios
- **Happy path**: `the release commit takes only the stamped files`: the success fixture; `git diff-tree --no-commit-id --name-only -r v0.1.1` in `plugin.git` prints exactly `.claude-plugin/marketplace.json`, `.claude-plugin/plugin.json`, `CHANGELOG.md` → exit 0.
- **Happy path**: `declared outputs are committed`: `dev/release-outputs` holds `# build` and `dist`; `release-build` writes `dist/out.txt` → exit 0, `git show v0.1.1:dist/out.txt` succeeds in `plugin.git`.
- **Happy path**: `accepts the ssh and mixed-case forms of origin`: `DEMO_ORIGIN=git@github.com:buvis/claude-demo.git` and `DEMO_ORIGIN=https://github.com/Buvis/Claude-Demo/` → exit 0 each.
- **Error case**: `refuses an entry for another repo`: `DEMO_ORIGIN=https://github.com/buvis/claude-other.git` → stderr has `Error: the central entry demo is for buvis/claude-demo, but origin of`, exit 1, `assert_nothing_released`.
- **Error case**: `refuses an origin outside github.com/buvis`: `DEMO_ORIGIN=https://gitlab.com/buvis/claude-demo.git` → `expected a github.com/buvis repository`, exit 1, `assert_nothing_released`.
- **Error case**: `refuses an entry with no source url`: the `demo` entry's `source.url` is deleted and pushed in the fixture market → `has source.url '' - expected`, exit 1, `assert_nothing_released`.
- **Error case**: `release-checks leftover stops before the stamp`: `release-checks` writes `scratch-notes.txt` → `Error: dev/bin/release-checks left changes`, `?? scratch-notes.txt`, exit 1, `assert_nothing_released`.
- **Error case**: `an undeclared build file stops before the commit`: `release-build` writes `local-token.txt` → the error line, `  local-token.txt`, the undo line, exit 1, `assert_nothing_committed`. Then the printed undo, run to the letter with `rm local-token.txt` and the hook removed in a new commit, gives a release with exit 0.
- **Error case**: `an undeclared change to a tracked file stops before the commit`: `release-build` appends to a tracked `README.md` → `  README.md`, exit 1, `assert_nothing_committed`.
- **Edge case**: `a hidden build file stops before the commit`: `status.showUntrackedFiles=no`, `release-build` writes `notes.txt` → `  notes.txt`, exit 1, `assert_nothing_committed`.
- **Edge case**: `a missing declared output stops before the commit`: `dev/release-outputs` holds `dist`, no hook writes it → `declared build output dist does not exist`, exit 1, `assert_nothing_committed`.
- **Edge case**: `refuses a declared path with a .. part`: `dev/release-outputs` holds `../market` → `dev/release-outputs line '../market'`, exit 1, `assert_nothing_released`.

## Risks

- **A plugin's build output is not declared**: `claude-warden` (`dist`) and `claude-checkup` (`dist/claude-checkup`) have a `dev/bin/release-build` that rewrites tracked files. Their next release after this PRD stops before the commit, with the undo, until each repo commits `dev/release-outputs`. Mitigation: the stop is before any commit or push, and its message names the fix. The two declarations are follow-up steps in the worktree plan, in those repos.
- **URL forms**: a form that `repo_slug` does not know (for example `https://user@github.com/...`) is refused, not passed. Mitigation: the error prints the raw URL. No current plugin origin uses such a form (all are `git@github.com:buvis/<repo>.git`, checked 2026-12-30).

### Not in this PRD
- A `git-subdir` central entry: the validator refuses `source.ref` on it (`592fc1a`), and this script stamps `source.ref`. No current entry is `git-subdir`, and the release of such a plugin fails visibly in CI.
- A secret scan of the staged diff (option 3 of finding 8).
- The recovery gaps of plan step 5.
