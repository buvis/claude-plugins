# Worktree plan: claude-plugins, master

Follow-ups of the backlog review of 2026-12-10. Report: `docs/dev/project-management/audit-results/backlog-review-2026-12-10.md`.

1. Create the PRD for the branch guard and the GitHub Release step of `scripts/release-plugin` DONE 2026-12-13
   It is `prds/backlog/00007-guard-branch-and-publish-github-release-v1.md`.
   It replaces claude-strunk `prds/hold/00006-publish-github-releases-v1.md`.
2. Run the batch: PRDs 00006 and 00007 DONE 2026-12-14.
   Wait for: the claude-strunk release (claude-strunk plan, step 4). That release runs with the script of today.
   Start: `autoclaude` in this checkout.
   PRD 00007 has an eligibility check: it runs only after PRD 00006 is finished.
   The script serves each plugin release. Do not release a plugin while this batch runs.
>>> 3. Attended: publish the GitHub Releases of the past tags
   Wait for: step 2.
   In each plugin repo, run `dev/bin/release publish <version>` for each old tag. List the tags with `git tag`.
4. Attended: walk the agoge findings. Run /run-agoge --resume docs/dev/project-management/audit-results/agoge-2026-12-14.md before the next plugin release.
