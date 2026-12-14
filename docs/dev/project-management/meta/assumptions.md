# Assumption ledger

## PRD 00006 - Report a half-finished release

### Task 1: Add release-stage tracking and partial-state reporting to scripts/release-plugin

**Tess (test author):**
- The physical path assertions (`<plugin>`, `<market>`) are built from the test's own fixture variables (`$plugin`, `$market`), both already resolved to physical paths since they're built under the `pwd -P`-resolved `$ROOT`; no separate symlink-resolution step was needed for them.
- For the git hook in case 2 (tag push rejected), assumed git invokes pre-receive once per `git push` invocation with only that invocation's ref-update lines on stdin (so pushing master and pushing the tag are two separate pre-receive invocations) - standard git-core behavior, not special-cased by the task.
- Assumed `dev/bin/release-build` (case 4) runs with cwd = the plugin repo root (matching release-plugin's `"$REPO_ROOT/dev/bin/release-build"` invocation), so the injected script was written to reference the market marketplace.json by its fixture-time absolute path rather than a relative path.
- Assumed explicit full-line substring matching via `grep -F` satisfies "assert the full exact line" per the spec, since POSIX/bash has no structured assertion library available.

**Ivan (implementor):** none.

## PRD 00007 - Guard the release branch and publish a GitHub Release

### Task 1: add fake gh, pre-pushed fixture remotes, and two released CHANGELOG sections to the test fixture

**Ivan (implementor):**
- "Temp root" for the fake gh's `bin/` folder means per-case-dir (`$case_dir/bin`), not the overall `$ROOT`, since control files and the log are described as "per case" — each `setup_fixture` call re-exports `PATH` with its own case's bin dir prepended, so the most recently set-up case's fake `gh` wins during that case's `run_release`.
- Control-file convention: presence of a flag file (`unauthenticated`, `release-exists`, `create-fails`) under `$case_dir/gh-control/` toggles the non-default behavior; absence means default. No case currently creates these files or calls `gh`, so this is inert for existing cases, per the task's "usable by later tasks" instruction.
- CHANGELOG bullet text/wording for the two new released sections was unspecified beyond heading/date format, so simple placeholder bullets were used ("added a thing", "initial release"), consistent with the existing fixture's style ("fixed a thing").

### Task 2: add the branch+fast-forward guard with its 5 regression cases

**Tess (test author):**
- "Parent of the release commit" in case 11 is read via `git -C "$plugin" rev-parse HEAD` immediately after `run_release` returns, then `git log --format=%P -1 <that sha>`, compared against the sha captured from the scratch clone right after pushing it to the bare remote.
- Scratch clones for cases 11 and 12 are created at `$case_dir/scratch-clone`, cloned from `$case_dir/plugin.git`.
- No numeric case-count convention exists in the file to update; matched the existing "no counting, just a closing success line" convention.

**Ivan (implementor):**
- The diverged case was assumed to produce no bespoke error message, only the existing `ERR` trap's "FAILED during" line, since the test only asserts that line — `git pull --ff-only` failing naturally produces exactly that. (Orchestrator note: Ivan's first draft used `git symbolic-ref`/`git fetch`+`git merge --ff-only` instead of the PRD's pinned `git branch --show-current`/`git pull --ff-only`; corrected to the exact contract before commit, since this PRD is a verbatim transcription spec.)

### Task 3: add gh preflight, publish_release(), and the publish subcommand with their cases

**Tess (test author):**
- `gh release create ... --notes <notes>` is logged by the fake `gh` script with the notes text as a single logged argument (not re-split on whitespace), so assertions on the notes content match the logged line as one field.

**Ivan (implementor):**
- Treated the gh-auth preflight as out of scope for this task's architecture context (which only named the publish-subcommand/BUMP-case-statement area), and implemented `publish` as a single inline block with no separate `publish_release()` function, no tools-loop change, and no `gh auth status` check. (Orchestrator note: this contradicted the task's own pinned Contract, which specifies all three — a separate `publish_release()` function, a tools-loop widened to `jq, git, gh`, and a `gh auth status` preflight. Rewrote the block to match the Contract verbatim before committing, consistent with this PRD's transcription-spec fidelity requirement; re-verified with `bash -n` and the full `bash scripts/test_release_plugin.sh` run, all 19 cases passing.)

### Task 4: add the marketplace-pushed stage, the publish step, and the report_partial branch with their cases

**Tess (test author):**
- `<plugin>` in the create-fails stderr assertion is the plugin repo root (`$plugin`, same as `$REPO_ROOT` inside the script); the bare marketplace remote's stamped version was asserted via `git show master:.claude-plugin/marketplace.json` on `market.git` rather than inspecting a working tree.

**Ivan (implementor):** none — the diff matched the pinned Contract verbatim on first dispatch; no correction needed.

### Task 5: update usage text and README for the publish subcommand

**Ivan (implementor):**
- The Contract's instruction to add ", publishes the GitHub Release" "after `pushes it`" was ambiguous between two occurrences of "pushes" in the header-comment paragraph; resolved by matching the one literal occurrence of the exact string "pushes it" (the central-marketplace push), since that is the only place the quoted text appears verbatim.
