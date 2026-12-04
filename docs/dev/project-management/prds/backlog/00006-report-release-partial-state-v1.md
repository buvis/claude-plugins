---
design: skip
default_model: sonnet
model_tier_rationale: transcription only - exact message text and line placement given, one bash script
---

# Report a half-finished release

Source: claude-warden PRD 00022 review (batch 202611291200, findings R2/R4, triage stubs 00037 and 00038, verified 2026-12-04 against `scripts/release-plugin` lines 138-167).

## Problem

`scripts/release-plugin` pushes the plugin repo's `master` and tag (lines 138-140) before it commits and pushes the central marketplace bump (lines 163-167). When a step after the plugin push fails, the `ERR` trap prints only the last `step` label and the line. Two gaps follow. First, nothing says that the plugin is already released while the marketplace still points at the old version, and nothing says how to finish. Second, lines 163-164 (`git add` and `git commit` of the marketplace) run without their own `step` call, so a commit failure is reported as `FAILED during: verifying central stamp touched only <plugin>`, which names a step that passed.

## Solution

Label the marketplace commit as its own step, and record when the plugin push has happened. Then the `ERR` trap can print a partial-state message with the exact recovery commands.

## Requirements

### Must have
- A `step "committing central marketplace bump for $PLUGIN_NAME"` call directly before the `git -C "$MARKETPLACE_ROOT" add` line.
- `PLUGIN_PUSHED=0` set next to `CURRENT_STEP=""` at the top, and `PLUGIN_PUSHED=1` set directly after `git -C "$REPO_ROOT" push origin "v$VERSION"`.
- In `on_error`, after the existing two lines, when `PLUGIN_PUSHED` is `1`, print to stderr:
  `[release] PARTIAL: $PLUGIN_NAME v$VERSION is pushed and tagged, but the central marketplace is not bumped.`
  `[release] Finish by hand in $MARKETPLACE_ROOT: set the $PLUGIN_NAME entry in .claude-plugin/marketplace.json to $VERSION, commit "chore: bump $PLUGIN_NAME to v$VERSION", push origin master.`
- A failure before the plugin push prints no PARTIAL line.

### Nice to have
- None.

## Implementation

### Module: release-plugin
- **Location**: `scripts/release-plugin`
- **Responsibility**: shared release flow for every buvis plugin repo
- **Exports**: none (script)

### Dependencies
- release-plugin: No dependencies (foundation)

## Tasks

### Phase 0: Foundation
- [ ] Add the marketplace commit `step`, the `PLUGIN_PUSHED` flag and the PARTIAL message in `scripts/release-plugin` as specified - Acceptance: `bash -n scripts/release-plugin` exits 0; `rg -c 'PLUGIN_PUSHED' scripts/release-plugin` prints 3 or more; `rg -q 'committing central marketplace bump' scripts/release-plugin` exits 0; `rg -q 'PARTIAL: ' scripts/release-plugin` exits 0.

## Success Criteria

- A marketplace commit or push failure after the plugin push prints the PARTIAL message with the recovery steps, and names the failed step correctly.
- A failure before the plugin push prints the same output as today.
