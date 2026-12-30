---
design: skip
lane: full
rework_cap: 2
default_model: sonnet
model_tier_rationale: exact edits and message text given, additive tests; edits to existing recovery assertions are pinned by an rg -c premise
---
# Pin the central marketplace entry to the release tag

Source: buvis/claude-strunk docs/dev/project-management/prds/hold/00025-pin-central-install-to-release-tag-v1.md (strunk PRD 00025; this repo allocates 00008)

Target repo: `buvis/claude-plugins` at `899625a` or later on master. Run the build in a checkout of that repo. Every path below is relative to that repo. No file of `buvis/claude-strunk` changes in this PRD.

## Problem

The central entry for strunk in `.claude-plugin/marketplace.json` names the repository URL with no `source.ref`. A new install fetches the head of master under the last release's version. On 2026-12-22 the installed "0.3.0" was commit bc9ddd2, one commit after tag `v0.3.0`. A push reaches new installers before release checks and a version bump. The validator rejects `source.ref`, so no entry can be pinned today.

## Solution

Owner decision (2026-12-29, recorded in the discovery): option 1, pin the central entry to the release tag. Options 2 and 3 are out of scope.

The validator reads the root manifest at the tag named by `source.ref`. The release script writes `version` and `source.ref` (`v<version>`) into the entry together. Probes on 2026-12-29 (Claude Code 2.1.358) showed that a pin changed together with the version installs the tagged commit, and that a pin alone on an unchanged version does not update an install.

## Requirements

### Must have
- A release sets the target central entry's `version` to the new version and `source.ref` to `v<new version>`. The URL and all other entries stay unchanged.
- The manual recovery text for the stages `tagged`, `master-pushed` and `plugin-pushed` names both values.
- For an entry with `source.ref`, the validator fetches only `https://raw.githubusercontent.com/buvis/<repo>/<ref>/.claude-plugin/plugin.json`. A missing tag (HTTP 404) or manifest is a problem line. There is no fallback to master or main.
- For an entry without `source.ref`, the validator keeps the master-then-main lookup.
- For both forms, the manifest name and version must match the entry.
- A `source.ref` other than `v` plus the entry's `version` is a problem line. `source.sha` and `source.path` stay rejected, also beside a valid `source.ref`.
- Offline regression tests cover each rule above.

### Nice to have

- None.

## Implementation

### Module: validator
- **Location**: `scripts/validate-versions.mjs`, `scripts/validate-versions.test.mjs`
- **Responsibility**: validate a pinned entry against its tag.
- **Exports**: `findProblems()` (unchanged signature)
- **New symbols**: `tagManifest`

### Module: release script
- **Location**: `scripts/release-plugin`, `scripts/test_release_plugin.sh`
- **Responsibility**: stamp version and `source.ref` together; give the same pair in recovery text.
- **Exports**: none (script)

### Dependencies
- validator: no dependencies (foundation)
- release script: no code dependency on the validator. Its offline tests assert the entry shape that the validator accepts.

## Tasks

### Phase 0: Foundation
- [ ] Task 0.1: in `scripts/validate-versions.mjs` replace the `['ref', 'sha', 'path']` rejection in `entryProblem`. Reject `sha` and `path` first, with the existing message. Then, for a defined `ref`: it must be a string equal to `` `v${plugin.version}` ``, else return `` `source.ref must be v${plugin.version}` ``. Fetch `` `${base}/${ref}/.claude-plugin/plugin.json` `` through the new `tagManifest(repoUrl, ref, fetchFn)`, built like `upstreamManifest` with one URL. A 404 returns `` `tag ${ref} or its plugin.json not found for ${repoUrl}` ``. Any other status and invalid JSON use the existing messages. Entries without `ref` still call `upstreamManifest`. The name and version comparison code is shared. Acceptance: `node --check scripts/validate-versions.mjs` exits 0. The behavioral acceptance runs with Task 0.2.
- [ ] Task 0.2: in `scripts/validate-versions.test.mjs` replace the test named `rejects an entry that pins a ref, a commit or a subdirectory` with tests named `rejects a source sha or path, also beside a valid ref`, `rejects a ref that is not the release tag of the version`, `reads the tag for a pinned entry and never master or main`, `reports a missing tag without falling back to a branch`, `reports name and version drift at the tag`, `keeps the branch lookup for an entry without ref`, and `validates a mixed catalog entry by entry`. Premise: `rg -c "rejects an entry that pins a ref" scripts/validate-versions.test.mjs` prints 1 at execution time. When it does not, skip the replacement and report. Acceptance: `node --test --test-name-pattern "tag|pin" scripts/validate-versions.test.mjs` runs the pin cases, and `node --test scripts/validate-versions.test.mjs` passes. The other existing tests in the file stay unchanged.

### Phase 1: Core
- [ ] Task 1.1: in `scripts/release-plugin` change the central stamp jq (step "bumping central marketplace entry") to `if .name == $name then .version = $v | .source.ref = ("v" + $v) else . end`. Extend the step "verifying central stamp touched only" to also require `.source.ref == "v$VERSION"` for the target entry, with the existing revert and `report_partial` on failure. Keep the comparison of all other entries. Acceptance: `bash scripts/test_release_plugin.sh` passes after Task 1.3.
- [ ] Task 1.2: in `scripts/release-plugin` change the three recovery messages for `tagged`, `master-pushed` and `plugin-pushed`: replace `to $VERSION, commit` with `to version $VERSION and its source.ref to v$VERSION, commit`. Premise: `rg -c "set the \\\$PLUGIN_NAME entry in .claude-plugin/marketplace.json to \\\$VERSION, commit" scripts/release-plugin` prints 3 at execution time. When it does not, skip and report. Acceptance: `bash scripts/test_release_plugin.sh` passes after Task 1.3.
- [ ] Task 1.3: in `scripts/test_release_plugin.sh` give the `demo` entry of the fixture central marketplace the real shape (`"source": {"source": "url", "url": "https://github.com/buvis/claude-demo.git"}`), once with no `ref` (first pin) and once with `ref: v0.1.0` (later pin). Add cases named `first release pins the entry to the new tag`, `later release moves the pin with the version`, `other entries and the url are untouched by the stamp`, and `recovery text names version and ref`. Update the existing assertions of the recovery text in the cases `plugin-master-push-rejected`, the master-pushed case and the central-stamp cases to the new wording. Premise: `rg -c "to 0.1.1, commit" scripts/test_release_plugin.sh` is the count of assertions to change, recorded before the edit. After the edit it prints 0. Acceptance: `bash scripts/test_release_plugin.sh` passes. No existing case is deleted.

## Success Criteria

- `node --test scripts/validate-versions.test.mjs` passes, including the seven tests named in Task 0.2.
- `bash scripts/test_release_plugin.sh` passes, including the four cases named in Task 1.3.
- `git diff --name-only` of the build lists only the four files above, plus the `CHANGELOG.md` if that repo has one at the build revision.

### Not in this PRD
- A `git ls-remote --tags` check before the central edit. The release pushes the tag one step earlier, and a failed push stops the script.

Attended, after strunk's next release:
- Verify the central strunk entry's `version` and `source.ref`, run `node scripts/validate-versions.mjs`, and run isolated install and update probes as in the discovery's Success Criteria.
- Then update invariant 7 in strunk's `AGENTS.md` and row 7 in `docs/invariants.md` to distinguish the central (pinned) and direct (master) install paths. Keep the same-sitting release rule for the direct path.
- Each other plugin gets its pin on its own next release. No bulk edit.
- Invariant 8 reserves the release for a person.
