---
prd: docs/dev/project-management/prds/wip/00007-guard-branch-and-publish-github-release-v1.md
review: 1
date: 2026-12-14
head_sha: 30b1ba4a833756028475fb38b364d225d97b168a
codex_thread_id: 01a273ed-3bea-7b11-8203-876dadc6bb9e
reviewers: alice,blake,bob
agents:
  alice: available
  blake: available
  bob: available
  carl: unavailable
dispatch_rows:
  bob: "00463763"
  carl: "140f9b3c"
---

# Review: 00007-guard-branch-and-publish-github-release-v1

Diff range: `b7300c1eea170cbf7a5cc40a71587ddb7f05cbd2..30b1ba4a833756028475fb38b364d225d97b168a`

codex_rung_guard: not fired

## Review Summary

Reviewed: 5 completed tasks
PRDs checked: 00007-guard-branch-and-publish-github-release-v1

### Agent Status

- Alice (consensus, Claude subagent): ✅ Available
- Blake (blind lens, PRD-only): ✅ Available
- Bob (doubt lens + de-slop, codex): ✅ Available
- Carl (UI/design, gemini via copilot): ⚠️ Unavailable: exit 1, backend=copilot model=gemini-3.8-flash, "You have exceeded your monthly quota". One-off runtime failure (not exit 4), so no batch latch; graceful degradation, cycle completed with the other three lenses.
- Eve (fable doubt lens): ⏸️ Disabled: `doubt_reviewer` resolved to `codex` and no task was codex-implemented, so the guard did not activate her.

Engine notes: `consensus_engine: legacy` (single Alice subagent). Engram pack: ok, though its "Findings precedent" section rendered with truncated fragments from other repos' review files - no finding depended on it. Mechanical test checks produced no `[MECH]` lines. No settled-decisions ledger existed (cycle 1), so consolidation ran without `--ledger`.

## Consolidated Findings

| Ref | Consensus | Severity | Issue | File | Task | Found By |
|-----|-----------|----------|-------|------|------|----------|
| R1 | [2/3] | 🟡 | local-ahead case asserts only exit 0, so it also passes against the pre-change script (no guard, nothing to reject). It cannot fail if the guard breaks the "ahead passes" rule in a way that still exits 0. Add `assert_contains "local-ahead" "Already up to date." "$out"` (git's pull output is the PRD's stated signal) so the case binds to the guard | scripts/test_release_plugin.sh:404 | 2 | ALICE, BOB |
| R2 | [2/3] | ⚪ | Header comment sentence now reads "pushes it, publishes the GitHub Release - aborting if the stamp touched any other plugin's entry", so the "aborting" clause appears to attach to publishing, and line 11 runs long. This matches the PRD's verbatim edit. Optionally reflow when the spec allows | scripts/release-plugin:11 | 5 | ALICE, BLAKE |
| R3 | [2/3] | ⚪ | `setup_fixture` runs `export PATH="$case_dir/bin:$PATH"`, so PATH grows by one entry per case and leaks fake-gh dirs from earlier cases. Output is correct (newest case first), but a `PATH` set inside `run_release` and `run_release_args` would be tighter. Optional | scripts/test_release_plugin.sh:122 | 1 | ALICE, BLAKE |
| R4 | [1/3] | 🟠 | The branch guard fast-forwards after reading `PLUGIN_NAME`. If the incoming commit renames the plugin, the release uses the old name to update the central marketplace and can fail after pushing the plugin and tag. | scripts/release-plugin:114 | 2 | BOB |
| R5 | [1/3] | 🟡 | Untested new paths: `Error: gh not in PATH` in the publish subcommand (scripts/release-plugin:93) and the widened tools loop (scripts/release-plugin:107). The PRD's case list does not name them, but they are new behavior with no case. One case with PATH lacking gh would cover both | scripts/test_release_plugin.sh | 3 | ALICE |
| R6 | [2/3] | 🟡 | `run_release_args` duplicates `run_release` apart from the hard-coded `patch`. `run_release` could call `run_release_args "$@"` with `patch` inserted, or share one subshell line. Behavior-preserving simplification (merged with R13 at the decision gate: same defect, same file:line, Bob's wording "Use one runner that forwards arguments and retains the existing default bump") | scripts/test_release_plugin.sh:189 | 3 | ALICE, BOB |
| R7 | [1/3] | 🟡 | The release lookup suppresses every error. An authentication or network failure triggers a release creation attempt as if the release were absent. | scripts/release-plugin:74 | 3 | BOB |
| R8 | [1/3] | 🟡 | `publish` checks the argument count but accepts `Unreleased` as a version. If `vUnreleased` exists remotely, the command can publish work-in-progress notes. | scripts/release-plugin:91 | 3 | BOB |
| R9 | [1/3] | 🟡 | The fixture interpolates the temporary path into executable shell source. Shell syntax in `TMPDIR` can break or alter the generated fake `gh`. | scripts/test_release_plugin.sh:100 | 1 | BOB |
| R10 | [1/3] | 🟡 | The fake `gh` flattens argument boundaries and ignores `--verify-tag`. The standalone success cases pass with no target tag, and the notes assertions also pass if the notes reach `gh` as multiple arguments. | scripts/test_release_plugin.sh:102 | 3 | BOB |
| R11 | [1/3] | 🟡 | The regression suite covers an absent changelog heading, but it does not exercise a matching section with no notes. | scripts/test_release_plugin.sh:521 | 3 | BOB |
| R12 | [1/3] | 🟡 | `setup_fixture` exceeds the 50-line limit after adding inline fake CLI generation. Extract the fake CLI setup into a helper that owns its executable and control files. | scripts/test_release_plugin.sh:94 | 1 | BOB |
| R13 | [1/3] | 🟡 | `run_release_args` duplicates the subprocess invocation and log redirection in `run_release`. Use one runner that forwards arguments and retains the existing default bump. | scripts/test_release_plugin.sh:189 | 3 | BOB |
| R14 | [1/3] | 🟡 | The project capsule still says the design is pending after the design was added and the build handed off to review. | docs/dev/project-management/meta/project-capsule.md:26 | general | BOB |
| R15 | [1/3] | ⚪ | The "does not match 0.1.10" claim is only partly tested. The middle-section case (`publish v0.1.10`) never asks for 0.1.1 against a changelog that holds 0.1.10. `publish 0.1.1` is tested against a changelog with no 0.1.1 heading, which exercises the same `index()` logic and passes. Nothing is wrong in the implementation. | scripts/test_release_plugin.sh:540 | 1 | BLAKE |
| R16 | [1/3] | ⚪ | Separate Bash tool calls to run `bash -n scripts/release-plugin` and `bash scripts/test_release_plugin.sh` were blocked by the warden hook, so I did not run them myself. I rely on the cycle's test gate (suite exit 0) and read the code against the spec. | N/A | general | BLAKE |

## Alice

Implementation-aware consensus lens, legacy engine. Alice confirmed every PRD contract block landed verbatim and in the mandated position: the branch guard after the clean-tree check, `publish_release` after `step()`, the `publish` subcommand before the `case "$BUMP"` check, the `marketplace-pushed` stage with its `report_partial` branch after the marketplace push, and the README sentence. She found no security issues, secrets, debug leftovers, or oversized functions or files in `scripts/release-plugin`. Her findings are R1, R5, R6, R2, R3. She could not run the suite herself (warden blocked the Bash call) and relied on this cycle's test gate.

R1: pass
R2: fail
R3: pass
R4: pass
R6: pass
R7: pass
R8: pass
R9: pass
R10: pass
R11: pass
R12: pass
R13: pass

## Blake

Blind lens, PRD-only: no diff, no file list, no history. He located the implementation himself and diffed it against the spec line by line - branch guard, gh preflight, `publish_release`, publish step and stage, subcommand, usage lines, README sentence, the fake `gh` with its control files, the pushed fixture remotes, the two extra changelog sections, and every one of the PRD's listed cases (success control, create fails, wrong branch, detached HEAD, local ahead, local behind, diverged, gh unauthenticated, and the six `publish` cases). He reports the change set is exactly the PRD's three files with no extra flags, features or dependencies, and that the out-of-scope backfill and the `print-release-notes` call are absent. His findings are R2, R3, R15, R16, all ⚪.

B1: pass
B2: pass
B3: pass
B4: pass
B5: pass
B6: pass
B7: pass
B8: pass
B9: pass
B10: pass
B11: pass
B12: pass
B13: pass
B14: pass
B15: pass
B16: pass
B17: pass
B18: pass
B19: pass

## Bob

Doubt lens (D1-D5) plus de-slop, codex, static-only sandbox, inlined prompt. Ten findings: R4 (🟠), R1, R6/R13, R7-R12, R14.

R1: fail
R2: fail
R3: pass
R4: fail
R6: pass
R7: fail
R8: fail
R9: fail
R10: fail
R11: pass
R12: fail
R13: pass

FIX:
- Stale plugin name after fast-forward — scripts/release-plugin:114 — Read and validate the plugin manifest after the pull. Add a behind-branch case where the incoming commit renames the plugin.
- Lookup errors treated as absence — scripts/release-plugin:74 — Continue to creation only on a confirmed not-found response and surface other lookup errors.
- Invalid publish version — scripts/release-plugin:91 — Validate the normalized version before the `gh` lookup and reject `Unreleased`.
- Temporary path evaluated as shell source — scripts/test_release_plugin.sh:100 — Quote the heredoc delimiter and derive the fixture path from the fake executable at runtime.
- Fake CLI misses argument and tag regressions — scripts/test_release_plugin.sh:102 — Assert argument positions and count, enforce remote tag existence in the fake, and seed the standalone success fixtures with their target tags.
- Local-ahead case passes without the guard — scripts/test_release_plugin.sh:405 — Assert that the guard ran before release work and that the pushed release tag contains the ahead commit.
- Empty notes path lacks a regression case — scripts/test_release_plugin.sh:521 — Add a whitespace-only section and assert the error, nonzero exit, and absence of a create call.
- Oversized fixture function — scripts/test_release_plugin.sh:94 — Move fake CLI creation and configuration into a dedicated fixture helper.
- Duplicate release runners — scripts/test_release_plugin.sh:189 — Consolidate invocation and output capture in the existing runner.
- Stale project status — docs/dev/project-management/meta/project-capsule.md:26 — Record the review handoff and remove the stale design status.

VERIFY:
- (none)

KNOWN:
- (none)

D1: pass
D2: pass
D3: pass
D4: pass
D5: pass

## Carl

⚠️ Unavailable this cycle: `gemini-run.sh` exited 1 with backend=copilot, model=gemini-3.8-flash, stderr `You have exceeded your monthly quota`. No output file was produced and none was consolidated. Not exit 4, so Carl is not latched for the batch and the next cycle or PRD retries him.

## Decision gate

- **R4 (🟠 High) — discarded, verified reason.** Bob's failure mode is refuted by the script's own order. A stale `PLUGIN_NAME` aborts at `step "bumping self-ref marketplace.json to v$VERSION"` (scripts/release-plugin:175-181): the `jq` map matches no entry, `SELF_STAMPED` is empty, and the guard exits 1. That step runs before `step "committing release v$VERSION"` (scripts/release-plugin:194), so nothing is committed, tagged or pushed - the claimed "can fail after pushing the plugin and tag" cannot occur. The PRD also fixes the guard's insertion point (directly after the clean-tree block), which is after the plugin-name read by construction, so moving it would deviate from the mandated contract text. Ledgered as `discarded`.
- **R5, R7, R8, R9, R10, R11, R12, R14, R15, R16 — discarded, single-voice.** Medium or Low raised by one reviewer of three. Ledgered as `discarded`, reason `single-voice`, so a re-raise is auto-dismissed next cycle.
- **R1, R2, R3, R6 — swept.** Multi-voice Medium/Low; the tail sweep creates `[D1] Tail sweep` tasks for them.
- No CRITICAL was raised, so no rework design ran and the Cap check is irrelevant (cycle 1 of cap 2 converged on the severity bar).

Verdict: 16 findings
Tests: 20 passed, 0 failed, 0 skipped (suite run this cycle, exit 0; `bash scripts/test_release_plugin.sh` prints no summary line, so the count is the 20 `# --- Case` sections of the harness, every one of which runs before the final "All release-plugin partial-release report cases passed." line under `set -e`)
