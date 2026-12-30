# Worktree plan: claude-plugins, master

Follow-ups of the backlog review of 2026-12-10. Report: `docs/dev/project-management/audit-results/backlog-review-2026-12-10.md`.

1. Create the PRD for the branch guard and the GitHub Release step of `scripts/release-plugin` DONE 2026-12-13
   PRD 00007 is in `prds/done/00007-guard-branch-and-publish-github-release-v1.md`.
   It replaced claude-strunk PRD 00006, which claude-strunk removed in `ff283ec`.
2. Run the batch: PRDs 00006 and 00007 DONE 2026-12-14
   PRD 00006 is in `prds/done/00006-report-release-partial-state-v1.md`.
   PRD 00007 is in `prds/done/00007-guard-branch-and-publish-github-release-v1.md`.
3. Attended: publish the GitHub Releases of the past tags DONE 2026-12-30.
   GitHub check on 2026-12-16 found 55 tags without published releases across the seven active plugin repos. The frozen `claude-autopilot` repo has 21 more and stays out of the backfill.
   Match remote tags against published releases. Use `dev/bin/release publish <version>` from each plugin checkout that uses the shared script.
   For `claude-loupe`, run `../claude-plugins/scripts/release-plugin publish <version>` from its checkout. Its wrapper does not support `publish`.
>>> 4. Attended: walk the agoge findings. Run /run-agoge --resume docs/dev/project-management/audit-results/agoge-2026-12-14.md before the next plugin release.
   Check findings 1–4, 7, 9, 12–13, 15–19, and 21 against commits `112e35d`, `6d48d49`, `518cd76`, and `819c9f5` when recording their status.
   A Claude triage gave each of the 21 findings a disposition on 2026-12-20: `reviews/202612140927-triage.md`. 14 are fixed, and an independent review of the fixes is applied (`d563b63`, `40c9694`, `03bdf90`). Open: 5, 6, 8, 10, 14, 20 (steps 6 to 9). Finding 11 is fixed (`976da14`). The walk can confirm or change each disposition.
   The walk did not come first: Claude released aegis 0.5.0 with the shared script on 2026-12-22 (`6cdf6f6`). Each stage of that release ended with no error. The findings about the release script were fixed and reviewed before it.
5. Resolve the release recovery gaps recorded in `112e35d`
   Detect an unpushed release commit during preflight. Add recovery guidance for a failure between the version stamp and tag creation.
   A rerun after a failure at the stage `tagged` still stops at "[Unreleased] section empty" until the printed undo is done.
   A local tag `v<version>` that exists before the release leaves a release commit and no recovery text.
   Note 2026-12-30: fixed in `65f2900`. `bash scripts/test_release_plugin.sh` passes. Cases 31-35 and the case 1 rerun fail on the old script.
6. Replace the loupe release script with the shared shim, in claude-loupe (QA finding 5)
7. Fix the warden publish workflow and explain the v3.0.x tags, in claude-warden (QA findings 6 and 20)
8. Write a PRD: the release commit takes only declared files, and the marketplace entry must match the repo (QA findings 8 and 14) DONE 2026-12-30.
   PRD 00009 is in `prds/backlog/00009-release-declared-files-and-matching-entry-v1.md`.
   Checked against `scripts/release-plugin` at `4f59003`: both findings are still open (`git add -A`; no origin check).
   A throwaway copy with the PRD's code passed the suite and probes for both findings on 2026-12-30.
9. The person decides a new name for claude-checkup, which the plugin validator reserves (QA finding 10)
10. Run PRD 00009 release-declared-files-and-matching-entry
    Why: QA findings 8 and 14 (`audit-results/agoge-2026-12-14.md`), PRD written in step 8.
    Do: `/autopilot:run-autopilot` on `prds/backlog/00009-release-declared-files-and-matching-entry-v1.md`.
    Done when: the PRD is in `prds/done/` and `bash scripts/test_release_plugin.sh` passes on master.
11. Add dev/release-outputs in claude-warden and claude-checkup
    Why: after PRD 00009, a release stops when release-build rewrites tracked files that no repo declares.
    Do: commit `dev/release-outputs` with `dist` in claude-warden and `dist/claude-checkup` in claude-checkup.
    Done when: the file is on origin/master of each repo. Step 9 can rename claude-checkup first.
