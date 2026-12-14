# Project Capsule: buvis/claude-plugins

Generated: 2026-12-14

## Key Invariants

- `scripts/release-plugin` is a shared script pulled by every buvis plugin repo's `dev/bin/release` shim; a change here affects every plugin release at once. Keep exit codes compatible (0 success, non-zero failure) and keep the pre-plugin-push output unchanged.
- The release flow order: plugin `master` push, then tag push, then central marketplace stamp/verify/commit/push. Nothing currently reports how far a failed release got.
- `scripts/release-plugin` derives `MARKETPLACE_ROOT` from its own path — tests must run a copy, never the real script in place, or they corrupt this repo's real `.claude-plugin/marketplace.json` and push to real origin.
- marketplace.json has a recurring clobber bug in claude-warden's release script (unrelated `perl` line-mode substitution) — not in scope for PRD 00006 but worth knowing if marketplace.json looks wrong after a warden release ([[warden-release-clobbers-marketplace]] memory).

## Architecture Decisions

- Not yet populated — first capsule for this repo/PRD.

## Component Boundaries

- `scripts/release-plugin`: shared bash release flow, called by each plugin's `dev/bin/release` shim (claude-strunk, claude-git-ferry, and per 2026-12-10 also claude-aegis, claude-agoge, claude-autopilot (frozen), claude-checkup, claude-warden).
- `scripts/test_release_plugin.sh` (to be created by PRD 00006): isolated regression test using throwaway git repos + local bare remotes, never touching the real marketplace/origin.

## Active Work

### Batch 202612140927
- [x] 00006-report-release-partial-state-v1.md (1 cycle)
- [ ] 00007-guard-branch-and-publish-github-release-v1.md (in progress: build gate, design pending)

PRD 00006 added `RELEASE_STAGE` tracking + `report_partial()` partial-state messaging to `scripts/release-plugin`, plus `scripts/test_release_plugin.sh` covering 6 failure-injection cases + success control. Cycle 1 converged with two MEDIUM findings swept via a tail-sweep rework task (full-line match in `assert_lines_in_order`, removed a redundant parent-mkdir before `setup_fixture`).

Observations: `cards_from_prd.py` misclassified PRD 00006 as fast-track-uncardable ("sample_test: no test file the PRD names exists on disk") and fell back to the full lane — expected, since the PRD creates the test file rather than naming an existing one. The step-5.7 per-task reviewer (Pat via `sonnet-run.sh`) failed on OAuth/Keychain token refresh in this sandboxed session (nested `claude -p` falls back to the revoked Keychain login per `~/.claude/rules/claude-environment.md`) — recorded as `review: failed:oauth_runner_unavailable` on the tail-sweep task; the PRD-level review lenses already covered the diff, so this did not block completion.

PRD 00007 (guard-branch-and-publish-github-release) extends the same release script with: a `master`+fast-forward branch guard inserted after the "working tree is clean" preflight, a `gh` auth preflight, a `publish_release()` function (uses `gh release view`/`gh release create --verify-tag`, extracts notes from the matching `## [<version>]` CHANGELOG section via `awk`), a new `RELEASE_STAGE=marketplace-pushed` reporting branch, and a `dev/bin/release publish <version>` subcommand. Premise (PRD 00006 done: `report_partial`/`RELEASE_STAGE` present) verified 2026-12-14 — `rg -c report_partial scripts/release-plugin` and the test file both present. The PRD gives exact code blocks (transcription, `default_model: sonnet`) and exact new test cases (fake `gh` on PATH, fixture remotes pre-pushed, two extra CHANGELOG sections). Design doc not yet written this session.

## Related context

engram repo-scope query ("report a half-finished release") returned only hits from PRD 00006 itself and the related backlog PRD 00007 (same release-plugin area). No prior session or decision elsewhere addressed this script. Portfolio-scope query surfaced unrelated transcript noise (score <=0.016, no real match). No reusable prior art found; implement from the PRD spec directly.

engram status --scope portfolio: memory 392 (stale=20, dead=1), transcripts 28286 (stale=8, dead=26065), findings 104565 (stale=0, dead=0), prd 20941 (stale=85, dead=630), discovery 792 (stale=0, dead=0), code 84442 (stale=232, dead=690), decision 36 (stale=0, dead=0).

## GitHub State

- Open issue #2: Renovate onboarding PR #1 still unmerged, so Renovate updates are off for this repo. Not actionable from this PRD.
- Open PR #1: Renovate onboarding PR (chore: Configure Renovate), stale since 2026-11-02.
- CI: `validate-versions` and `CodeQL` both green on master as of 2026-12-14. Historical `validate-versions` failures (Aug-Sep 2026) are old and unrelated to current work.
- No releases published from this repo yet.

## Project Health

CI green, no open blocking PRs besides the stale Renovate onboarding. Backlog has at least one directly related PRD (00007) that will touch the same script — sequencing/merge-conflict risk is low since 00006 is scoped to Phase 0 only and 00007 is still in backlog.

## Project Memories

- [[warden-release-clobbers-marketplace]]: warden's release script's `perl` line-mode substitution re-stamps every plugin's version in marketplace.json, not just its own. Not touched by this PRD, but relevant context for why marketplace.json history looks churny.
- [[agent-plugins-monorepo-plan]]: 2026-08-25 decision to eventually move plugins (including release tooling) into a `buvis/agent-plugins` monorepo. Not blocking current work; noted for context only.
