---
prd: docs/dev/project-management/prds/wip/00006-report-release-partial-state-v1.md
review: 1
date: 2026-12-14
head_sha: f6af87f2495408e1a60eadc4ea315ca8784fbf59
codex_thread_id: 01a273b7-cfe6-73c1-9715-53da59e3ab60
reviewers: alice,blake,bob,carl
agents:
  alice: available
  blake: available
  bob: available
  carl: available
dispatch_rows:
  bob: 0feac90e
  carl: e38adc2c
---

# Review: 00006-report-release-partial-state-v1

Diff range: `8dc5f50738674b62a853f932a0581f8ca1a8c0bf..f6af87f2495408e1a60eadc4ea315ca8784fbf59`

codex_rung_guard: not fired

## Review Summary

Reviewed: 1 completed task
PRDs checked: 00006-report-release-partial-state-v1.md

### Agent Status

- Alice: ✅ Available (consensus lens, Claude subagent)
- Blake: ✅ Available (blind lens, PRD-only)
- Bob: ✅ Available (doubt lens + de-slop, codex)
- Carl: ✅ Available (UI/design lens, gemini via copilot backend)

Pack: ok. Consolidation ran via `consolidate_findings.py` (one merge note: rows citing
`scripts/test_release_plugin.sh:40` and `:59` merged after suffix stripping).
No mechanical test-check findings (0 python test functions in the diff; fail-first replay not run).
No prior cycle, so no carry-forward checks and no settled-decisions ledger.

## Consolidated Findings

| Ref | Consensus | Severity | Issue | File | Task | Found By |
|-----|-----------|----------|-------|------|------|----------|
| R1 | [2/4] | 🟡 | The test's `assert_lines_in_order` checks that the expected lines appear in order, as fixed strings. It matches substrings, not whole lines. The spec asks for "fixed-string matches of the full lines". A prefix or suffix drift in the real output would still pass. The `grep -qF` match is looser than a full-line match (`-x`). The risk is small, because the expected strings are long and specific. | scripts/test_release_plugin.sh:40 | general | BLAKE, CARL |
| R2 | [2/4] | 🟡 | Each case creates its parent directory before `setup_fixture` creates child directories with `mkdir -p`. Remove the repeated parent-directory creation. | scripts/test_release_plugin.sh:147 | 1 | BOB, CARL |
| R3 | [1/4] | 🟡 | Dead variables in the test. `market` is assigned but never used in case 1 and case 7. `$out` is captured but never asserted in cases 1-6, and `setup_fixture` has no need for both `plugin_bare` and `market_bare` as named locals. Drop the unused assignments. | scripts/test_release_plugin.sh:375 | 1 | ALICE |
| R4 | [1/4] | 🟡 | I could not run `bash -n scripts/release-plugin` or `bash scripts/test_release_plugin.sh`. The warden hook blocked both with "unknown command". The test gate also gave no counts. The verdicts below come from reading the code only. | scripts/test_release_plugin.sh | general | BLAKE |
| R5 | [1/4] | 🟡 | The stderr assertions accept matching substrings, so extra text on a required diagnostic line passes. Use fixed-string whole-line matching for ordered diagnostics and the rejected-master diagnostic. Keep substring matching for the success message and absence checks. | scripts/test_release_plugin.sh:59 | 1 | BOB |
| R6 | [1/4] | 🟡 | Fixture setup continues after failed commands because the harness omits `errexit`. A failed hook install can run a release without the intended injection. Enable `set -e` and capture release status in an explicit `if` so expected failures still reach the assertions. | scripts/test_release_plugin.sh:10 | 1 | BOB |
| R7 | [1/4] | 🟡 | The fixture inherits Git repository overrides such as `GIT_DIR` and `GIT_WORK_TREE`. When run from a Git hook, fixture commands can target the caller's repository. Clear Git's repository-local environment variables before initializing fixtures, then set the isolated test configuration. | scripts/test_release_plugin.sh:27 | 1 | BOB |
| R8 | [1/4] | 🟡 | The unquoted heredoc writes a path derived from `TMPDIR` into executable shell source. Shell metacharacters in a valid temp path can break the helper or cause shell evaluation. Quote the heredoc and resolve the marketplace path when the helper runs. | scripts/test_release_plugin.sh:214 | 1 | BOB |
| R9 | [1/4] | 🟡 | Exit-status assertions omit captured stderr, and the success stdout assertion labels its file as stderr. Include captured stderr on status failures and label the stream accurately on text failures. | scripts/test_release_plugin.sh:68 | 1 | BOB |
| R10 | [1/4] | ⚪ | `assert_exit_nonzero` and `assert_exit_eq` print a FAIL line but not the captured stderr. The PRD says a failed assertion prints the case name, the expected text and the stderr. A status-only failure gives no stderr to debug with. Pass `$err` to them and print it. | scripts/test_release_plugin.sh:293 | 1 | ALICE |
| R11 | [1/4] | ⚪ | I could not run `bash scripts/test_release_plugin.sh` or `bash -n scripts/release-plugin`. The warden hook blocked both with "unknown command". This verdict rests on reading the code and tracing each case by hand. The stated verification (7 cases pass) is unconfirmed by me, and the context's test gate shows only exit 0 with no counts. | N/A | general | ALICE |
| R12 | [1/4] | ⚪ | The marketplace commit failure leaves `market/.claude-plugin/marketplace.json` modified and staged, with the plugin already released. The "Finish by hand" text covers it, because it tells the operator to set the entry and commit. A hand-finisher who sees a pre-edited file might be briefly confused. The spec does not ask for a revert on this path, so this is not a defect. | scripts/release-plugin:185 | general | BLAKE |
| R13 | [1/4] | ⚪ | The project capsule says partial releases have no reporting and describes the regression test as future work. Update both statements to match the reviewed diff. | docs/dev/project-management/meta/project-capsule.md:8 | 1 | BOB |
| R14 | [1/4] | ⚪ | fail helper unconditionally labels captured output as stderr, even when asserting stdout in success-control | scripts/test_release_plugin.sh:34 | 1 | CARL |
| R15 | [1/4] | ⚪ | Project capsule states nothing reports how far a failed release got and marks test_release_plugin.sh as future work | docs/dev/project-management/meta/project-capsule.md:8 | 1 | CARL |

No 🔴 Critical and no 🟠 High finding was raised by any lens.

## Alice

[ALICE] 🟡 Dead variables in the test. `market` is assigned but never used in case 1 and case 7. `$out` is captured but never asserted in cases 1-6, and `setup_fixture` has no need for both `plugin_bare` and `market_bare` as named locals. Drop the unused assignments. | File: scripts/test_release_plugin.sh:375 | Task: 1
[ALICE] ⚪ `assert_exit_nonzero` and `assert_exit_eq` print a FAIL line but not the captured stderr. The PRD says a failed assertion prints the case name, the expected text and the stderr. | File: scripts/test_release_plugin.sh:293 | Task: 1
[ALICE] ⚪ Could not run the suite (warden blocked `bash`); verdict rests on reading the code and tracing each case. | File: N/A | Task: general

Notes: `report_partial` matches the PRD text verbatim and sits directly above `on_error`; the
three stage assignments and the new `step` line sit where the PRD places them; exit codes are
unchanged; `set -u` is safe on early failures; each test case binds to intent (the six failure
cases would fail against the pre-change script); no secrets, injection risk or debug markers.

R1: pass
R2: pass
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

[BLAKE] 🟡 Could not run `bash -n scripts/release-plugin` or the suite (warden blocked both); verdicts come from reading the code only. | File: scripts/test_release_plugin.sh | Task: general
[BLAKE] ⚪ The marketplace commit failure leaves the marketplace file modified and staged; the "Finish by hand" text covers it, so not a defect. | File: scripts/release-plugin:185 | Task: general
[BLAKE] ⚪ `assert_lines_in_order` matches substrings, not whole lines, where the spec asks for full-line fixed-string matches. | File: scripts/test_release_plugin.sh:40 | Task: general

Spec check by reading: stage tracking, the empty stage on a rejected master push, `report_partial`'s
verbatim text, its three call sites, unchanged exit codes, the 24-line script diff, per-case fixture
isolation and all seven injections are all present as specified. No new dependencies.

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

FIX:

[BOB] 🟡 The stderr assertions accept matching substrings, so extra text on a required diagnostic line passes. Use fixed-string whole-line matching for ordered diagnostics and the rejected-master diagnostic. | File: scripts/test_release_plugin.sh:59 | Task: 1
[BOB] 🟡 Fixture setup continues after failed commands because the harness omits `errexit`. Enable `set -e` and capture release status in an explicit `if`. | File: scripts/test_release_plugin.sh:10 | Task: 1
[BOB] 🟡 The fixture inherits Git repository overrides such as `GIT_DIR` and `GIT_WORK_TREE`. Clear them before initializing fixtures. | File: scripts/test_release_plugin.sh:27 | Task: 1
[BOB] 🟡 The unquoted heredoc writes a `TMPDIR`-derived path into executable shell source. Quote the heredoc and resolve the path at run time. | File: scripts/test_release_plugin.sh:214 | Task: 1
[BOB] 🟡 Exit-status assertions omit captured stderr, and the success stdout assertion labels its file as stderr. | File: scripts/test_release_plugin.sh:68 | Task: 1
[BOB] 🟡 Each case creates its parent directory before `setup_fixture` creates child directories with `mkdir -p`. | File: scripts/test_release_plugin.sh:147 | Task: 1
[BOB] ⚪ The project capsule says partial releases have no reporting and describes the regression test as future work. | File: docs/dev/project-management/meta/project-capsule.md:8 | Task: 1

VERIFY:

- (none)

KNOWN:

- (none)

R1: fail
R2: pass
R3: pass
R4: pass
R6: pass
R7: fail
R8: fail
R9: fail
R10: fail
R11: pass
R12: pass
R13: pass

D1: pass
D2: pass
D3: pass
D4: pass
D5: pass

Bob's R-rule fails carry no corresponding finding line above his own 🟡/⚪ rows; the highest
severity he raised is 🟡, and every residual finding he reported is in the table.

## Carl

[CARL] 🟡 Redundant mkdir -p "$case_dir" across test cases; setup_fixture already creates child directories under case_dir with mkdir -p | File: scripts/test_release_plugin.sh:147 | Task: 1
[CARL] 🟡 Stderr assertions in assert_lines_in_order match substrings with grep -nF; adding -x for exact whole-line matching prevents false positives from trailing output | File: scripts/test_release_plugin.sh:59 | Task: 1
[CARL] ⚪ fail helper unconditionally labels captured output as stderr, even when asserting stdout in success-control | File: scripts/test_release_plugin.sh:34 | Task: 1
[CARL] ⚪ Project capsule states nothing reports how far a failed release got and marks test_release_plugin.sh as future work | File: docs/dev/project-management/meta/project-capsule.md:8 | Task: 1

R1: pass
R2: pass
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

Verdict: 15 findings
Tests: 7 passed, 0 failed, 0 skipped (suite run this cycle, `bash scripts/test_release_plugin.sh` exit 0; the harness prints no summary line, so counts are its 7 cases)
