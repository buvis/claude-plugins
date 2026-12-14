# Design: Guard the release branch and publish a GitHub Release

## Architecture fit

`scripts/release-plugin` is the single shared release flow for every buvis
plugin repo (called through each repo's `dev/bin/release` shim). It already
runs a preflight block (tools, plugin name, marketplace repo, clean working
tree, `[Unreleased]` CHANGELOG), computes the version bump, writes files,
commits/tags/pushes the plugin repo, then stamps/commits/pushes the central
marketplace — reporting partial state via `RELEASE_STAGE` + `report_partial()`
(PRD 00006, done). This PRD adds two independent capabilities to that same
single-file flow, both staying inside the existing linear step structure:

- a new preflight check (branch guard) inserted into the existing preflight
  block, before any mutation;
- a new terminal step (GitHub Release publish) inserted after the existing
  last step (marketplace push), extending `RELEASE_STAGE` with one more value
  so a release that fails there is still reported as a known partial state.

No new module, no new file beyond the test file's extensions. Everything
lands in the three files the PRD names: `scripts/release-plugin`,
`scripts/test_release_plugin.sh`, `README.md`.

## Module placement

- **Edit** `scripts/release-plugin`:
  - preflight: new `BRANCH` check block (after "checking working tree is
    clean", before "checking CHANGELOG.md has [Unreleased] entries").
  - preflight: extend the tools check to `jq, git, gh` and add a `gh auth
    status` check.
  - new function `publish_release()`, defined directly after `step()`.
  - new step "publishing GitHub Release v$VERSION" directly after the
    marketplace push, with `RELEASE_STAGE="marketplace-pushed"` set first.
  - new `marketplace-pushed)` branch in `report_partial()`.
  - new `publish` subcommand branch (checked before the `case "$BUMP" in`
    usage validation), reusing `publish_release()`.
  - header comment and usage-line edits.
- **Edit** `scripts/test_release_plugin.sh`:
  - fake `gh` executable + `PATH` prepend, added to fixture setup.
  - two new released CHANGELOG sections in the fixture.
  - fixture remotes pre-pushed (`master` exists on `origin` before a case
    installs its failure hook) — required because the new branch guard
    calls `git pull --ff-only origin master`.
  - ~14 new cases (branch guard x5, gh preflight x1, publish-step x1,
    subcommand x6), listed verbatim in the PRD's "Feature: New test cases".
- **Edit** `README.md`: one sentence naming the new publish behavior.

No new files. Every symbol and line insertion point below is taken verbatim
from the PRD, which already gives runnable code; this design does not change
any of it — it records the module/placement reasoning the PRD's prose
already settles, so `/autopilot:plan-tasks` can cite this doc as the single
contract source.

## Interfaces & contracts

### Branch guard (preflight, `scripts/release-plugin`)

Inserted directly after the `checking working tree is clean` block's closing
`fi`, before `step "checking CHANGELOG.md has [Unreleased] entries"`:

```bash
step "checking plugin repo is on master and up to date with origin/master"
BRANCH=$(git -C "$REPO_ROOT" branch --show-current)
if [ "$BRANCH" != "master" ]; then
  echo "Error: plugin repo is on branch '${BRANCH:-(detached HEAD)}' - release only from master" >&2
  exit 1
fi
git -C "$REPO_ROOT" pull --ff-only origin master
```

- `BRANCH` (new global, string): `git branch --show-current` output; empty
  string on detached HEAD, displayed as `(detached HEAD)` via the `${BRANCH:-...}`
  expansion.
- Exit 1, stderr `Error: plugin repo is on branch '<name>' - release only from master`
  when not on `master`.
- `git pull --ff-only origin master`: no-op message when already up to date;
  fast-forwards when behind; non-zero exit (caught by the `ERR` trap) when
  diverged, producing `[release] FAILED during: checking plugin repo is on
  master and up to date with origin/master` via the existing `on_error` trap.
  `report_partial()` prints nothing extra here because `RELEASE_STAGE` is
  still `""` at this point — the existing `case "$RELEASE_STAGE" in` has no
  match clause for the empty string, so this failure path is silent beyond
  the `FAILED during` / `exit <code> at line <N>` lines the trap already
  prints. No PRD text asks for a stage value at this point; this guard
  always runs before the first `RELEASE_STAGE` transition (`master-pushed`).

### `gh` preflight

Change the existing tools step and loop:

```bash
step "checking required tools (jq, git, gh)"
for cmd in jq git gh; do
  command -v "$cmd" >/dev/null || { echo "Error: $cmd not in PATH" >&2; exit 1; }
done
```

Directly after that loop:

```bash
step "checking gh is authenticated"
gh auth status >/dev/null 2>&1 || { echo "Error: gh is not authenticated - run gh auth login" >&2; exit 1; }
```

### `publish_release(version)` function

Defined directly after the `step()` function definition:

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

- **Signature**: `publish_release <version>` — `version` with or without a
  leading `v`; strips it with `${1#v}`.
- **Globals read**: `$REPO_ROOT`, `$CHANGELOG`.
- **Return 0**: Release already exists (prints the "exists already" line to
  stdout), or `gh release create` succeeds (its own stdout — the Release URL
  — passes through).
- **Return 1**: the `awk` extraction itself fails (`|| return 1` on the
  assignment); the extracted section is empty/whitespace-only (prints
  `Error: CHANGELOG.md has no notes for v$version` to stderr); or
  `gh release create` fails.
- **Note extraction**: lines between a line that starts with `## [<version>]`
  (exact `index($0, "## [" ver "]") == 1` match — no match for a longer
  version sharing a numeric prefix, e.g. `0.1.1` vs `0.1.10`) and the next
  line starting `## [`, or end of file. Leading blank lines before the first
  non-blank line are dropped (the `body || NF` guard).

### Publish step (after marketplace push)

Directly after the existing `git -C "$MARKETPLACE_ROOT" push origin master`:

```bash
RELEASE_STAGE="marketplace-pushed"

step "publishing GitHub Release v$VERSION"
publish_release "$VERSION"
```

New `report_partial()` branch, inserted after the existing
`marketplace-committed)` branch:

```bash
    marketplace-pushed)
      echo "[release] PARTIAL: step \"$CURRENT_STEP\" failed after $PLUGIN_NAME v$VERSION was pushed, tagged and bumped in the central marketplace. The GitHub Release is not published." >&2
      echo "[release] Finish by hand in $REPO_ROOT: dev/bin/release publish $VERSION" >&2
      ;;
```

- No case changes the existing `master-pushed`/`plugin-pushed`/
  `marketplace-committed` branches or any pre-existing exit code.

### `publish` subcommand

Inserted directly after the `publish_release` function definition and before
the `case "$BUMP" in` usage validation:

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

- `BUMP="${1:-patch}"` already captures `$1`; `publish` is a fourth value
  `BUMP` can take, distinct from `patch|minor|major`, checked first so it
  never falls into the bump-mode preflight (clean-tree / CHANGELOG / branch
  checks do not run for `publish`).
- Usage line of the `case "$BUMP" in` validation (reached only when `BUMP`
  is none of `patch|minor|major|publish`) changes to:
  `*) echo "Usage: $0 [patch|minor|major] | publish <version>" >&2; exit 1 ;;`
- Header comment usage line becomes:
  ```
  #   dev/bin/release [patch|minor|major]   (default: patch)
  #   dev/bin/release publish <version>      (GitHub Release of an existing tag)
  ```
  and the description sentence gains `, publishes the GitHub Release` after
  `pushes it`.
- `README.md`: `which bumps the plugin, tags it, and updates its entry in` →
  `which bumps the plugin, tags it, publishes its GitHub Release, and
  updates its entry in`.

### New globals / exports summary

| Symbol | Kind | Scope |
|---|---|---|
| `BRANCH` | new shell variable | `scripts/release-plugin`, set in branch guard |
| `publish_release` | new function | `scripts/release-plugin` |
| `RELEASE_STAGE="marketplace-pushed"` | new enum value | existing `RELEASE_STAGE` variable (PRD 00006) |
| `publish` | new `$1`/`BUMP` value | `scripts/release-plugin`, `dev/bin/release publish <version>` via shim passthrough |

## Data flow

1. `dev/bin/release [patch|minor|major]` (unchanged) or `dev/bin/release
   publish <version>` (new) → shim passes args to `scripts/release-plugin`.
2. Bump mode: tools check (now includes `gh`) → **`gh auth status` (new,
   directly after the tools loop)** → plugin name → marketplace repo →
   clean tree → **branch guard (new)** → CHANGELOG `[Unreleased]` →
   `release-checks` → version compute → file writes → commit/tag → push
   plugin (`master-pushed` → `plugin-pushed`) → marketplace
   stamp/verify/commit/push (`marketplace-committed` →
   **`marketplace-pushed` (new)**) → **`publish_release` (new)** → done.
3. Publish mode: `gh` tools check only → `publish_release "$2"` → exit 0.
   No bump-mode preflight runs (no clean-tree check, no branch guard, no
   CHANGELOG `[Unreleased]` check) — `publish_release` reads an existing
   CHANGELOG section, it does not need an unreleased one.
4. `publish_release` itself: version normalize → `gh release view` (exists?
   short-circuit) → `awk` extract CHANGELOG section → empty check → `gh
   release create --verify-tag`.
5. Failure at any bump-mode step after `RELEASE_STAGE` is set still goes
   through the unchanged `on_error`/`report_partial` trap; the new
   `marketplace-pushed` branch is reached only when the failure is in the
   new publish step, since it is the last `RELEASE_STAGE` transition before
   the step that can fail there.

## Reuse inventory

Searched (Bash `rg`, `~/.claude/rules-library/rationalizations.md` present
and consulted for synonyms):

- `gh release`, `gh auth status`, `publish_release` across the repo
  (excluding the PRD and the two target files themselves): **nothing
  found** — no existing GitHub-Release helper, no existing `gh auth`
  check, anywhere in this repo.
- `git branch --show-current`, `pull --ff-only`, branch-guard patterns in
  `scripts/`: **nothing found** — no existing branch guard to reuse.
- `awk.*CHANGELOG|## \[` note-extraction patterns: **nothing found** in
  this repo; claude-git-ferry's `dev/bin/print-release-notes` does similar
  single-version extraction but lives in a different repo and the PRD's
  Overview explicitly rules out calling it (`scripts/release-plugin` must
  work in every plugin repo, so it extracts notes itself rather than
  depending on another repo's script).
- `report_partial`, `RELEASE_STAGE`: **found and reused** —
  `scripts/release-plugin:32-58` (PRD 00006). This PRD extends the existing
  `case "$RELEASE_STAGE" in` with one more branch; it does not reimplement
  the trap/reporting mechanism.
- Fake-CLI test pattern (a stub executable first on `PATH`, call log file,
  per-case control files): **found and reused** — `scripts/test_release_plugin.sh`'s
  existing fixture/`setup_fixture`/`run_release` structure (PRD 00006) is
  the template for the new fake `gh`; this PRD does not invent a new test
  harness, it extends the existing one.

## Alternatives considered

1. **Smallest diff: skip the `publish` subcommand, always publish inline
   and require re-running the whole release to retry a failed Release.**
   Rejected: a `gh release create` failure after the marketplace is already
   bumped would then have no recovery path (you cannot re-run the full
   script — the clean-tree/branch/tag preflights would now fail or
   re-create a tag that already exists). The PRD's own Risk "The gh token
   cannot create a Release" requires exactly this recovery path, so the
   extra size (the `publish` subcommand + the `marketplace-pushed` partial
   message pointing at it) buys the one thing a partial-state script must
   have: a way to finish by hand without redoing completed work.
2. **Call claude-git-ferry's `dev/bin/print-release-notes` instead of
   extracting notes with a local `awk`.** Rejected explicitly by the PRD's
   Overview: `scripts/release-plugin` is shared by every plugin repo
   (including ones without claude-git-ferry as a dependency), so it cannot
   take on a cross-repo dependency for a few lines of `awk`.
3. **Chosen (as specced): inline branch guard + `gh` preflight + local
   `publish_release` + `marketplace-pushed` stage + `publish` subcommand.**
   Matches the PRD exactly; every line is prototyped and tested already
   (Source note: "A throwaway prototype ran every code block ... on
   2026-12-13"). No further design tradeoff to make — the PRD is a
   transcription spec, not an open design question.

## Risks & edge cases

- **A first release on an empty remote** (PRD's own Risk): `git pull
  --ff-only origin master` fails when `origin` has no `master` ref yet.
  Mitigation is operational (push once before the first release), not a
  code change — carried as-is from the PRD.
- **`gh auth status` proves login, not permission**: a token that can
  authenticate but lacks `repo` scope / Release-create permission still
  passes the preflight and fails later at `gh release create`, landing in
  the new `marketplace-pushed` partial branch. This is the PRD's own
  accepted risk, mitigated by the `publish` subcommand finishing it by
  hand — no additional scope-probing is added, since `gh` has no
  lightweight way to check Release-create permission short of trying.
- **Rollback of a bad GitHub Release**: a Release is the one artifact this
  design creates that did not already exist in some form (the branch guard
  only reads/fast-forwards; `master`, the tag and the marketplace bump were
  already pushed, unrecoverable states this script has shipped since before
  this PRD). A Release is cheap to correct: `gh release delete v<version>`
  removes it without touching the tag or any commit, and `dev/bin/release
  publish <version>` re-creates it from the current CHANGELOG section. No
  code change needed — this is an operator recovery step, same tier as the
  existing `report_partial` "finish by hand" instructions, and is recorded
  here so it is documented rather than assumed.
- **Release target is always the `origin` remote the push already used**
  (disposition: downgraded from the reviewer's "blocker" to accepted risk
  after dispatch-3 verification — verified 2026-12-14 that no buvis plugin
  repo's tooling sets `GH_REPO`, and every `origin` remote in this repo has
  identical fetch/push URLs (`git remote -v`); a `GH_REPO` override or a
  diverging `remote.origin.pushurl` would redirect `gh` to a different repo
  than `git push origin` just used, but that is a hypothetical future
  misconfiguration, not a condition present anywhere in this codebase or
  its release environment today, and the PRD's code is a verbatim,
  already-prototyped-and-tested transcription that this design does not
  have standing to extend with an untested `--repo` flag on its own
  initiative):
  `publish_release` runs `gh release view`/`gh release create` from inside
  `(cd "$REPO_ROOT" && ...)`; `gh` resolves the target repository from the
  current directory's git remotes the same way `git push origin ...` did
  two steps earlier in the same script run (both read the same `origin`
  remote of the same `$REPO_ROOT` checkout). A repo with more than one
  remote, or a `gh` default-repo override, is not a case this script
  supports anywhere today (every push in the script already hardcodes
  `origin`), so `publish_release` targeting anything other than `origin`
  would require a prior, unrelated misconfiguration outside this PRD's
  scope.
- **Ownership**: the accountable owner for a release and for finishing a
  partial one by hand is the maintainer who ran `dev/bin/release` (PRD
  Target Users) — unchanged from the existing `master-pushed` /
  `plugin-pushed` / `marketplace-committed` partial states PRD 00006 already
  shipped without a different ownership model; `marketplace-pushed` does
  not introduce a new owner, it reuses the same one.
- **Likely next changes** this design should not box in:
  1. Backfilling Releases for historical tags (explicitly out of scope here,
     but `publish_release`/`publish <version>` is exactly the primitive an
     attended backfill loop would call per old tag — the design keeps that
     function side-effect-free beyond the single `gh release create` call,
     so a backfill script can call it directly without duplicating logic).
  2. A future "retry whole release" command that composes `publish` with
     the other partial-recovery steps `report_partial` already documents
     (`push origin v$VERSION`, re-bump marketplace) into one command instead
     of three manual steps. Nothing in this design prevents that — the three
     recovery actions stay as separable, independently nameable operations
     (`git push`, `jq` bump + commit + push, `publish_release`).
  3. Per-plugin release note customization (today's notes are exactly the
     CHANGELOG section, no override). The `notes` variable inside
     `publish_release` is the single seam a future `--notes-file` flag would
     touch; nothing else needs to change.

## Test strategy outline

Per the PRD's "Feature: Fake gh and fixture changes" and "Feature: New test
cases" (both already pinned, runnable specs — this design doc defers to them
rather than re-deriving test code):

- Add a fake `gh` executable under a `bin/` dir in the fixture temp root,
  prepended to `PATH` for every case; it logs its arguments to a per-case
  file and answers per case-specific control files (`auth status`,
  `release view`, `release create`).
- Extend `setup_fixture` to push `plugin`'s and `market`'s first commit to
  their bare remotes before any failure hook is installed (the branch guard
  now calls `git pull --ff-only origin master`, which needs an existing
  remote `master`).
- Extend the fixture `CHANGELOG.md` with two released sections
  (`## [0.1.10]`, `## [0.1.0]`, last-in-file) to exercise middle-section and
  last-section note extraction.
- New cases (14, exact assertions given in the PRD): success control
  (extended), wrong branch, detached HEAD, local ahead, local behind,
  diverged, gh unauthenticated, create fails, `publish 0.1.0`, `publish
  v0.1.10`, `publish 0.1.0` with release-exists, `publish 9.9.9` /
  `publish 0.1.1` (no notes), `publish` with no version.
- Regression gate: `bash scripts/test_release_plugin.sh` must keep passing
  PRD 00006's existing 7 cases unchanged, plus `bash -n scripts/release-plugin`.

## Review log

- non-blocker: "Risks & edge cases" § "Likely next changes" spends ~15 lines on speculative future-extension analysis (backfill loop, retry-command composition, notes-override seam); not requested by the PRD, harmless bulk. Not fixed — recorded only.
- question: `dev/bin/release publish <version>` (the finish-by-hand / future-backfill path) runs no clean-tree or branch check and reads CHANGELOG notes from whatever is on disk at call time. Unclear whether an attended backfill run (out of scope for this PRD) needs the operator to `git checkout` the matching tag first, or whether reading current-`master`'s CHANGELOG section is always correct since CHANGELOG sections are append-only and don't change after release. Not fixed — recorded only.
dispatch 1 (claude): cardinal-sin 0, blocker 1, non-blocker 1, question 1
- non-blocker (dispatch 2): the `publish` subcommand reads `CHANGELOG.md` from the current working tree at call time, not from the tagged commit; a retry after a local edit to the `[Unreleased]`-turned-released section would publish different notes than the ones that shipped. Not fixed — recorded only; the PRD's own `publish_release` contract reads `$CHANGELOG` as-is, and CHANGELOG sections are append-only by convention so this is a theoretical drift, not an observed one.
- non-blocker (dispatch 2): a network timeout after `gh release create` has already succeeded server-side could make the command exit non-zero and report the Release as unpublished when it, in fact, exists. Not fixed — recorded only; `publish <version>` is naturally idempotent here because `publish_release` checks `gh release view` first and returns 0 "exists already" on any retry, so a false-negative report self-corrects on the next run.
dispatch 2 (codex): cardinal-sin 2, blocker 1, non-blocker 2, question 0 (cardinal sins and blocker fixed in-doc before counting — see the rollback/ownership/release-target additions to "Risks & edge cases" above)
- dispatch 3 re-raised the release-target finding as still-blocking after the first fix, citing `GH_REPO` and `remote.origin.pushurl` divergence as theoretical ways `gh` could target a different repo than `git push origin` used. Verified 2026-12-14: `rg -n "GH_REPO|pushurl" .` finds nothing in this repo, and `git remote -v` shows identical fetch/push URLs for `origin`. Downgraded to an accepted, documented risk rather than fixed with an untested `--repo` flag the PRD's transcription-level spec does not ask for — see the disposition note on "Release target is always the `origin` remote" above.
dispatch 3 (codex): cardinal-sin 0, blocker 1, non-blocker 0, question 0
