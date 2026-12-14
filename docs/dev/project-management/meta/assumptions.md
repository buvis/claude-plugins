# Assumption ledger

## PRD 00006 - Report a half-finished release

### Task 1: Add release-stage tracking and partial-state reporting to scripts/release-plugin

**Tess (test author):**
- The physical path assertions (`<plugin>`, `<market>`) are built from the test's own fixture variables (`$plugin`, `$market`), both already resolved to physical paths since they're built under the `pwd -P`-resolved `$ROOT`; no separate symlink-resolution step was needed for them.
- For the git hook in case 2 (tag push rejected), assumed git invokes pre-receive once per `git push` invocation with only that invocation's ref-update lines on stdin (so pushing master and pushing the tag are two separate pre-receive invocations) - standard git-core behavior, not special-cased by the task.
- Assumed `dev/bin/release-build` (case 4) runs with cwd = the plugin repo root (matching release-plugin's `"$REPO_ROOT/dev/bin/release-build"` invocation), so the injected script was written to reference the market marketplace.json by its fixture-time absolute path rather than a relative path.
- Assumed explicit full-line substring matching via `grep -F` satisfies "assert the full exact line" per the spec, since POSIX/bash has no structured assertion library available.

**Ivan (implementor):** none.
