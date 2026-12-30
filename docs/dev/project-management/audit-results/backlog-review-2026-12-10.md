# Backlog review - claude-plugins - 2026-12-10

Verdict: GO (0 Blocking open after the 2026-12-10 decision walk; 13 at review)

Mode: report-only (steps 1-7). No PRD was edited, moved or renamed. Measurements taken 2026-12-10 on `master` level with `origin/master`, clean tree.

## Map

| # | PRD | template | lines | subsystems | depends on | verdict |
|---|-----|----------|-------|------------|------------|---------|
| 00002 | portage-client-v1 | example_prd_rpg | 479 (25.6 KB) | other repo `agent-plugins/`: `plugins/portage`, `dev/bin`, `tests`, CI | discovery 00001; stock `claude`, `npx` | HOLD (moved to `prds/hold/` 2026-12-10) |
| 00003 | agent-plugins-poc-autopilot-v1 | example_prd_rpg | 619 (47.1 KB) | `agent-plugins/` (package, tooling, marketplace, CI), `claude-plugins/` (marketplace, `scripts/validate-versions.mjs`), reads `claude-autopilot` | 00002; push access to two repos | HOLD (moved to `prds/hold/` 2026-12-10) |
| 00004 | agent-plugins-monorepo-v1 | example_prd_rpg | 523 (35.3 KB) | `agent-plugins/` (seven packages, release, CI), `claude-plugins/` marketplace, seven legacy repos | 00002, 00003 (`poc-verdict` exit 0) | HOLD (moved to `prds/hold/` 2026-12-10) |
| 00005 | agent-plugins-cutover-v1 | example_prd_rpg | 488 (30.4 KB) | `agent-plugins/`, `claude-plugins/` (deletes `scripts/`), eight legacy repos (archive), `agent-skills` | 00003, 00004; Codex, GitHub archive rights | HOLD (moved to `prds/hold/` 2026-12-10) |
| 00006 | report-release-partial-state-v1 | minimal | 50 (2.9 KB) | `scripts/release-plugin` | none | READY (FIX applied 2026-12-10; now standard template, 183 lines) |

Frontmatter: 00002-00005 carry `catchup: force`, `rework_cap: 5`, `design: run`. 00006 carries `design: skip`, `default_model: sonnet`, `model_tier_rationale`. All keys and values are recognized.

Inventory: `backlog/` holds only `NNNNN-{slug}-v{n}.md` files. `wip/`, `hold/`, `done/` do not exist. Numbers 00001 (discovery) and 00002-00006 are unique in the tree and on all git refs.

## Findings

### Blocking

- [00002, 00003, 00004, 00005] D/H: The PRDs describe a monorepo that was built differently. `~/git/src/github.com/buvis/agent-plugins` exists today with `scripts/validate.py` (dependency-free validator), a generated `.claude-plugin/marketplace.json` (`scripts/generate_marketplace.py`, "never edit it by hand"), `plugins/autopilot/compatibility/{claude,codex}` and `plugins/engram/plugin.json` using `extensions."com.anthropic.claude-code"`. It has no `plugins/portage`, no `dev/bin`, no committed-shim model. 00002 would add a second validator; 00003 "Feature: Native monorepo marketplace" and "Feature: Scoped release command" hand-edit a file the repo rule says is generated; 00003 would re-migrate autopilot, which already lives in `agent-plugins/plugins/autopilot` (0.10.0). -> fails as: goal reversal. Fix: move all four to `prds/hold/`; re-run discovery against the real `agent-plugins` design before any of them returns.
- [00002, 00003, 00004, 00005] B/C: Every "Repository Structure" tree is rooted at `agent-plugins/` (00003-00005 add `claude-plugins/`, `claude-{...}/`, `agent-skills/`), a different repository from the one whose backlog holds the PRD. Discovery 00001 "Open Questions" says the PRDs belong "in `dev/local/prds/backlog/` of the new repo once it exists". Drained here, each task writes outside the repo; the write-scope fence denies it and no path is repo-relative (create-prd Path rule). -> fails as: stall. Fix: hold here; if revived, re-create them in the `agent-plugins` backlog with repo-relative paths.
- [00002, 00003, 00004, 00005] A (citation): "References" cites `dev/local/discovery/00001-agent-plugins-monorepo.md` (00002:464, 00003:602, 00004:506, 00005:469). That path does not exist; the file is `docs/dev/project-management/discovery/00001-agent-plugins-monorepo.md`. `check_links.py` reported no finding, so this was found by hand. -> fails as: stall (dangling citation trips the implementor premise check). Fix: replace the path with `docs/dev/project-management/discovery/00001-agent-plugins-monorepo.md` on those four lines.
- [00002] B: Phase 0 "Implement and run `dev/bin/fixture-gate`" needs stock `claude` to install from a marketplace into an isolated profile and fire a hook in a headless session, plus `npx plugins discover` (network). An isolated profile has no login; nested `claude -p` falls back to the Keychain login in this environment. -> fails as: unattended hang. Fix: hold for an attended run, or split the external gate into an attended pre-step and gate the PRD with `eligibility:` on its recorded evidence file.
- [00003] B: Phase 4 "Prepare the old-source profile and release autopilot" runs a real release: pushes to two repositories, tags, and repoints the compatibility entry ("the maintainer's own installation will auto-update from the repointed entry"). This is an external, hard-to-reverse commitment with credentials, and it changes the autopilot plugin that is executing the batch. -> fails as: loop self-harm (and unattended hang on push and profile auth). Fix: hold; a real release belongs in an attended run, not in a PRD task.
- [00003] C: "Success Metrics" requires "`dev/bin/poc-verdict` exits 0" and every claim PASS, but "Feature: Proof-of-concept verdict" says "the PRD completes with the table written and `poc-verdict` failing" and the Phase 4 task accepts "`dev/bin/poc-verdict` reflects the table". One name, two pass conditions. -> fails as: rework thrash. Fix: change the metric to "`docs/dev/project-management/...` verdict table written with C1-C9 each PASS or FAIL and `poc-verdict` exit status equal to the table"; keep the exit-0 rule only as 00004's entry criterion.
- [00003] D: Stale observed state. "Stale root manifest retirement" and References pin the legacy shim at 0.1.2; the marketplace entry is 0.10.0. The harness fixture is "a PRD write outside `dev/local/prds/`"; `enforce_prd_location.py` (installed 0.10.0) enforces `docs/dev/project-management/prds/`. The premise "`buvis/claude-autopilot` ... is the authoritative installable source" conflicts with the freeze of that repo (2026-11-01, autopilot work goes to `agent-plugins/plugins/autopilot`). -> fails as: wrong-TDD lock-in (fixtures and tests written from the stale task text). Fix: hold; rewrite from a fresh inventory if revived.
- [00004] B: Phase 4 "Release and verify each of the seven plugins sequentially" publishes seven real releases, including warden, aegis and loupe, whose hooks gate every tool call of the running loop; entry criteria need "isolated old-source installation profiles prepared", which no task prepares. -> fails as: loop self-harm (and unattended hang). Fix: hold; split migration (unattended) from releases (attended) if revived.
- [00004, 00005] C: Plugin identity reads two ways. Both PRDs name the package `checkup` (`plugins/checkup/`; 00005 "Unique repository discovery" expects `checkup`), while 00004 says "Preserve plugin identities from their manifests" and the marketplace entry is `claude-checkup` (`.claude-plugin/marketplace.json`). `dev/bin/release <name>` and the compatibility-entry lookup depend on the name. -> fails as: wrong-TDD lock-in. Fix: state one identity (`claude-checkup` directory and name, or a rename with its migration step) in every place.
- [00005] B: "Feature: Guarded GitHub archival" and "Commit/push a migration pointer to every legacy README" archive eight repositories and push to them. Archival is an irreversible external action that needs explicit approval and `gh` rights the broker refuses; `claude-autopilot` is frozen and its hooks refuse commits and pushes. Phase 1 also needs real Codex execution and `npx plugins add` into client profiles. -> fails as: unattended hang. Fix: hold as attended-only work.
- [00005] D: "Extract-plugin workflow audit" re-checks only "the `buvis/agent-skills` source repository". The skill exists today at `~/.claude/skills/extract-plugin/` (a Claude-only skill, not in `agent-skills`) and still targets one repo per plugin plus the buvis marketplace. The conditional would record "absent, no-op" and leave the old layout alive. -> fails as: goal reversal (the PRD's own end state "no active workflow recreates their layout" is false after a green run). Fix: name `~/.claude/skills/extract-plugin/` as the location to check, or drop the feature into its own PRD in the repo that owns the skill.
- [00006] E: 00005 "Feature: Minimal compatibility repository" deletes `scripts/release-plugin`, and 00003/00004 replace the release flow; 00006 has the higher number and edits that file. Drained in order, 00006 runs after its target is gone. -> fails as: order break (cross-invalidation; 00006 stalls on a missing file). Fix: holding 00002-00005 removes the conflict; otherwise renumber 00006 ahead of 00003.
- [00006] B/G: "Success Criteria" are behaviors ("prints the PARTIAL message ... names the failed step correctly", "A failure before the plugin push prints the same output as today") but the only Acceptance is `bash -n` plus three `rg` presence checks, which pass with the message in the wrong branch or never printed. It is a fix-type PRD with no regression test, and "Module: release-plugin" lists only `scripts/release-plugin`, so a test file is outside the path set. -> fails as: rework thrash (reviewers require proof of the two behaviors; the implementer met the stated Acceptance). Fix: add a test path to the Module `Location` (for example `scripts/test_release_plugin.sh`, driving the script against temporary repos with a failing fake remote) and add to the task Acceptance: "`bash scripts/test_release_plugin.sh` exits 0; it asserts the PARTIAL lines on a marketplace commit failure and on a marketplace push failure, and their absence on a pre-push failure".

### Non-blocking

- [00002, 00003, 00004, 00005] F: 479 to 619 lines against the ~200-line split rule, four or five phases, several subsystems each. plan-tasks adds the PRD slice to every task estimate, and the plan-expansion gate stalls above 15 planned tasks. RESHAPE if revived.
- [00002, 00003, 00004, 00005] A: no `default_model` and no `model_tier_rationale` (create-prd step 5.6 decides it for every PRD). No Module block carries a `New symbols:` line.
- [00002, 00003, 00004, 00005] A (grounding script): `ground_prd.py` exit 1 with 85 `unresolved` symbol rows (00002: 28, 00003: 48, 00004: 8, 00005: 1). All are common words or external tools in backticks (`emit`, `check`, `hooks`, `agents`, `npx`, `pytest`, `uvx`, `portage`, `CLAUDE_PLUGIN_ROOT`, `user_invocable`, ...), not wrong citations. Mechanically Blocking by the skill; judged noise here because the targets live in another repo. Fix on revival: declare new names on `New symbols:` lines.
- [00006] A (grounding script): 2 `unresolved` rows for `PLUGIN_PUSHED`, a variable the PRD creates. Fix: add `- **New symbols**: \`PLUGIN_PUSHED\`` to "Module: release-plugin". The line citations (138-140, 163-167) match `scripts/release-plugin` today.
- [00002] C: "Dependency Chain" names `Vendored Schemas` and `Agent Skills Validator`; "Module Definitions" has no such blocks. 00004 names `Staged Plugin Releases`; 00005 names `Consumer/Reference Inventory` and `Final Cutover Verification`. Same defect.
- [00002, 00003, 00004] C (Path rule): globs and brace sets in structure (`tests/test_*.py`, `tests/fixtures/{valid,invalid}/`, `agents/*.md`, `lib|src|dist|rules|scripts|templates/`); 00003 Module files `dev/tests/fixtures/claude-behavior/` and `claude-plugins/scripts/validate-versions.test.mjs` are missing from the tree; 00005 tree omits `dev/bin/cutover-readiness`.
- [00002, 00003] A: one `(guess)` each (00002:410 diagnostic format, 00003:97 `claude plugin list --json` fields). Under the gate of three, but both are contracts tests will freeze.
- [00002 vs 00003] E: 00002 Phase 3 lets CI run the fixture gate "where the required CLIs are available"; 00003 "Monorepo CI extension" says "a missing toolchain ... fails the job rather than skipping it". Pick one.
- [00002, 00003, 00004, 00005] B: "Coverage Requirements" give suite-level percentages with no tool or command; not checkable as written.
- [00006] F: one mechanical change; ceremony will exceed the work. No cohesive neighbor exists to merge into, so keep it and use a light lane (see tuning).

### Questions

- [00006] "Problem" says "When a step after the plugin push fails", but two post-push failures leave through explicit `exit 1` (`scripts/release-plugin` lines 150-154 and 155-161), and `exit` does not fire the `ERR` trap. Should those two paths print the PARTIAL message too? Answered 2026-12-10: yes. 00006 calls `report_partial` before both `exit 1` lines and gives their PARTIAL lines in "Feature: Partial-state message".
- [00006] On a failure of `git push origin master` for the marketplace (line 167), the bump is already committed locally, yet the message says "set the ... entry ..., commit ..., push". Should the recovery text differ for the push-only case? Answered 2026-12-10: yes. Stage `marketplace-committed` prints "push the committed marketplace bump with git push origin master", and the test asserts that no line says "set the".
- [00006] `PLUGIN_PUSHED=1` is set after the tag push. If `push origin master` succeeds and the tag push fails (lines 139-140), the plugin is half pushed and nothing reports it. In scope or not? Answered 2026-12-10: in scope. Stage `master-pushed` is set after the `master` push, and its PARTIAL line says the tag is not pushed.
- [00002-00005] Are these four still wanted in any form, or does the `agent-plugins` repo as built (validator, generated marketplace, `compatibility/` packages) supersede discovery 00001? Answered 2026-12-10 by decision 1: all four are on hold; a revival needs a fresh discovery and a new PRD in the `agent-plugins` backlog.

## Reshapes

- HOLD 00002, 00003, 00004, 00005: stale against the built monorepo, wrong repository, attended-only steps (real releases, archival, client installs). Reason is recorded here, not in the PRDs.
- If any is revived: re-run discovery, create it in the `agent-plugins` backlog, split each below ~200 lines, and separate unattended build work from attended release and archive steps.
- 00006: no reshape; in-place fix.

## Gaps

- No PRD reconciles `claude-plugins` with the monorepo as it exists: the compatibility marketplace still serves all eight plugins from `url` sources, and `scripts/validate-versions.mjs` handles `url` entries only. Recommend `/assess-evolution` or a fresh `/elicit-requirements`; no PRD invented here.
- No PRD decides the fate of discovery 00001 (superseded or still the plan).
- 00006 has no regression test (see Blocking).
- This repo has no project capsule, AGENTS.md or CLAUDE.md, and `.gitignore` still lists the retired `dev/local/`.
- 2026-12-10, intake (no PRD yet): `scripts/release-plugin` has no branch guard and publishes no GitHub Release. Wanted: (1) a guard before any change that aborts unless the plugin repo is on `master` and fast-forwarded to `origin/master` (`git pull --ff-only`), naming the branch on failure; (2) a publish step after the tag push that runs `gh release create "v$VERSION" --title "v$VERSION" --notes "<that version's CHANGELOG section>"`, fails loud, and can be re-run without re-tagging. Sources: claude-git-ferry PRD 00004 (split on 2026-12-10; it keeps `dev/bin/print-release-notes`, which prints one version's section) and claude-strunk PRD 00006 (now in claude-strunk `prds/hold/`). The backfill of Releases for past tags is an attended one-off after (2) ships. This repo's backlog PRD 00006 edits the same script; sequence the two. Specced on 2026-12-13 as backlog PRD 00007 (`00007-guard-branch-and-publish-github-release-v1.md`); its eligibility check waits for 00006.
- 2026-12-13, intake (no PRD yet), from the claude-strunk QA report `agoge-2026-12-13.md`, findings 21 and 13: (1) `scripts/release-plugin` stages the release commit with `git add -A` (line 132), long after the clean-tree check (line 69). A file that appears in between, for example one that `dev/bin/release-checks` leaves behind, is committed and pushed. Wanted: stage the stamped files and the declared output of `dev/bin/release-build` only, or check the tree again before the commit. (2) A release stamps only the `version` of the central entry, so its `description` can drift from the plugin's own manifest. The strunk entry said "Svelte" until it was corrected by hand on 2026-12-13. Wanted: a check, or a copy of the description at release.

## End state after this batch

Run as written, the batch would stop at 00002 (other repository, attended gates), and anything that did land would create a second validator and a hand-edited marketplace beside the generated one in `agent-plugins`. With 00002-00005 on hold and 00006 fixed, the batch is one small, safe change: `scripts/release-plugin` reports a half-finished release with recovery steps. The repo stays the compatibility marketplace plus shared release tooling; its relation to the monorepo is still undecided.

## Frontmatter tuning

| PRD | suggestion | why |
|-----|------------|-----|
| 00006 | `catchup: skip` | one bash script, exact text given; no project context needed |
| 00006 | keep `design: skip`, `default_model: sonnet` | transcription-level change |
| 00002-00005 | none while on hold; on revival add `default_model` + `model_tier_rationale`, drop redundant `design: run` | create-prd step 5.6 |

## Checks run and skipped

- `check_links.py --root . --json`: ran, 0 findings, 0 scan errors (it missed the `dev/local/discovery/...` citation).
- `ground_prd.py --json` on `backlog/`: ran, exit 1, 87 unresolved rows, 0 missing, 0 unverified. The `wip/` argument was dropped because the directory does not exist (the script exits 2 on it).
- plan-tasks budget and tier rules: read from the installed autopilot plugin (`marketplaces/buvis-agent-plugins` copy; thresholds confirmed in the `cache/buvis-plugins/autopilot/0.10.0` copy). No per-task token estimate was computed.
- Lane classifier (`cli/lane.py`) was not run; the 00006 lane is not verified.
- Lens D for 00002-00005 was checked against the local `agent-plugins` checkout and installed plugin files only. Not verified: remote state of any GitHub repo, `claude plugin` CLI behavior, `npx plugins` behavior, legacy repo contents, and the claimed freeze hooks in `claude-autopilot` (taken from the user's global rules).
- No subagents were used (5 PRDs, below the ~8 threshold).
- Steps 8-9 (interactive resolution, apply pass) not run by instruction.

## Decisions applied

### Decision walk 2026-12-10

Applied after the report-only pass above. The user decided; the apply pass executed.

- Decision 1, HOLD 00002, 00003, 00004, 00005: moved with `git mv` to `docs/dev/project-management/prds/hold/` (created); PRD text unchanged. Reason: stale against `agent-plugins` as built (`scripts/validate.py`, generated `.claude-plugin/marketplace.json`, autopilot already in `agent-plugins/plugins/autopilot`); trees rooted in other repos; attended-only steps (real plugin releases, GitHub archival of eight repos, client installs). A revival needs a fresh discovery and a new PRD in the `agent-plugins` backlog. Closes the eleven Blocking findings on 00002-00005 and the 00006 order break (E).
- Decision 2, 00006 covers every half-done release path with a regression test: rewritten in place on the standard template (minimal has no Feature Behavior, Repository Structure or Risks). It adds `RELEASE_STAGE` (empty, `master-pushed`, `plugin-pushed`, `marketplace-committed`), `report_partial` called from `on_error` and before both verification `exit 1` lines, a `step` for the marketplace commit, the exact stderr lines per path, and `scripts/test_release_plugin.sh` (temp repos, local bare remotes, rejecting hooks) in the Module Location and the Repository Structure, with a plain `New symbols` line. The task Acceptance is `bash -n scripts/release-plugin` plus `bash scripts/test_release_plugin.sh` exits 0. Risks names the `dev/bin/release` shims of claude-strunk and claude-git-ferry and five more found in local checkouts (aegis, agoge, autopilot, checkup, warden), and keeps exit codes non-zero on any failure. The three 00006 Questions are answered above. Closes Blocking [00006] B/G and Non-blocking [00006] A (`PLUGIN_PUSHED` is gone).
- Checks after apply: `check_links.py` 0 findings, 0 scan errors; `ground_prd.py` on `backlog/` exit 0 (0 blocking, 0 unverified, 9 declared-new). A throwaway prototype built the specified fixture and ran a patched scratch copy of the script: all seven cases printed the exact lines in 00006. `scripts/release-plugin` itself was not edited. Not re-run: the full eight-lens review of the rewritten 00006, and the lane classifier.

## Migration update 2026-12-30

The hold on 00002–00005 still applies to these specifications. The first replacement is PRD 00156 in `buvis/agent-plugins`. It makes the Claude install and hook proof repeatable with the monorepo's existing validator and generator. The new discovery records the Autopilot certification, release, migration and cutover prerequisites for the rest. [Migration discovery](https://github.com/buvis/agent-plugins/blob/dfd6b2b4a5015939b852bfd0fd2fd20b2f482a3c/docs/dev/project-management/discovery/00155-rebase-plugin-migration.md) · [PRD 00156](https://github.com/buvis/agent-plugins/blob/dfd6b2b4a5015939b852bfd0fd2fd20b2f482a3c/docs/dev/project-management/prds/backlog/00156-prove-claude-marketplace-hook-install-v1.md)
