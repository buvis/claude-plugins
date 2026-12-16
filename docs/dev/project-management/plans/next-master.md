# Worktree plan: claude-plugins, master

Follow-ups of the backlog review of 2026-12-10. Report: `docs/dev/project-management/audit-results/backlog-review-2026-12-10.md`.

1. Create the PRD for the branch guard and the GitHub Release step of `scripts/release-plugin` DONE 2026-12-13
   PRD 00007 is in `prds/done/00007-guard-branch-and-publish-github-release-v1.md`.
   It replaced claude-strunk PRD 00006, which claude-strunk removed in `ff283ec`.
2. Run the batch: PRDs 00006 and 00007 DONE 2026-12-14
   PRD 00006 is in `prds/done/00006-report-release-partial-state-v1.md`.
   PRD 00007 is in `prds/done/00007-guard-branch-and-publish-github-release-v1.md`.
>>> 3. Attended: publish the GitHub Releases of the past tags
   GitHub check on 2026-12-16 found 55 tags without published releases across the seven active plugin repos. The frozen `claude-autopilot` repo has 21 more and stays out of the backfill.
   Match remote tags against published releases. Use `dev/bin/release publish <version>` from each plugin checkout that uses the shared script.
   For `claude-loupe`, run `../claude-plugins/scripts/release-plugin publish <version>` from its checkout. Its wrapper does not support `publish`.
4. Attended: walk the agoge findings. Run /run-agoge --resume docs/dev/project-management/audit-results/agoge-2026-12-14.md before the next plugin release.
   Check findings 1–4, 7, 9, 12–13, 15–19, and 21 against commits `112e35d`, `6d48d49`, `518cd76`, and `819c9f5` when recording their status.
5. Resolve the release recovery gaps recorded in `112e35d`
   Detect an unpushed release commit during preflight. Add recovery guidance for a failure between the version stamp and tag creation.
