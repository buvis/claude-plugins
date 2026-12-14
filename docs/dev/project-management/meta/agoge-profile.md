# Agoge strategy profile: buvis/claude-plugins

A Claude Code plugin marketplace plus the shared release script for the buvis
plugin repos. No application, server or package manifest. The tracked files
outside `docs/dev/project-management/` are the manifest, three scripts, one CI
workflow, README, LICENSE and repo dotfiles.

Run everything from a scratch copy, never from the checkout:

```bash
git -C <target> archive HEAD | tar -x -C "$SCRATCH/src"
```

`scripts/release-plugin` finds the marketplace from its own path, and `gh` is
authenticated on this machine. Running it in place with a real remote can
commit, push and publish. Run it only as a copy, against local bare remotes,
with a fake `gh` first on `PATH`. Never run a sibling repo's `dev/bin/release`.

Harness facts seen during recon:

- `set -eu` does not stop a Bash call here (`set -eu; false; echo x` prints
  `x`). Chain steps with `&&` and check `$?`. A failed `cd` leaves the shell in
  the target checkout.
- warden blocked `env ... bash <script>` ("needs review") and a command using
  `exit` ("unknown command"). Do not wrap a blocked command another way.
  Whether the scratch contract's `env GIT_AUTHOR_NAME=... git` form passes was
  not tried.

## 1. Surfaces

| Surface | Command | Result at recon |
|---|---|---|
| Release script tests (local bare remotes, fake `gh`, needs git and jq) | `export TMPDIR="$SCRATCH" GIT_CEILING_DIRECTORIES="$SCRATCH"` then `bash "$SCRATCH/src/scripts/test_release_plugin.sh"` | Exit 0, "All release-plugin partial-release report cases passed." Run under Homebrew bash 5.3. Not run under `/bin/bash` 3.2. Not run by CI. |
| Release CLI | `bash "$SCRATCH/src/scripts/release-plugin" [patch\|minor\|major] \| publish <version>` | Usage paths run: bogus argument, `--help` and `publish` with no version all exit 1 with usage. There is no real help flag. |
| Version validator (network) | `node "$SCRATCH/src/scripts/validate-versions.mjs"` | Exit 0, all 8 entries match upstream `plugin.json`. Node 26 here, CI uses 24. |
| Shell lint | `shellcheck "$SCRATCH/src/scripts/release-plugin" "$SCRATCH/src/scripts/test_release_plugin.sh"` | Exit 0, shellcheck 0.11.0. |
| Manifest validation | `claude plugin validate "$SCRATCH/src"` (CLI 2.1.346) | **Exit 1.** `plugins[1].name: Plugin name "claude-checkup" is reserved` (names starting `claude-` are refused). Warning: no marketplace description. |
| Consumer install | `export CLAUDE_CONFIG_DIR="$SCRATCH/claude-config"`, then `claude plugin marketplace add "$SCRATCH/src"`, `claude plugin install <name>@buvis-plugins`, `claude plugin list` | Works. `agoge` 0.3.1 and `claude-checkup` 0.2.2 installed and enabled, despite the validate failure above. The other six were not tried. |
| CI | `.github/workflows/validate-versions.yml` | Read only, not run. Runs the validator on push, pull request and dispatch, path-filtered. |

Not present: dev server, database, web UI, `package.json`. Playwright browsers
sit in `~/Library/Caches/ms-playwright`, but `playwright` is not on `PATH` and
there is nothing to open in a browser.

Callers of the release script (sibling repos under
`~/git/src/github.com/buvis/`, read-only):

- `claude-agoge/dev/bin/release` is a thin shim. It pulls this repo, then execs
  the script.
- `claude-autopilot/dev/bin/release` is a shim with extra gates (that repo is
  frozen).
- `claude-loupe/dev/bin/release` is **not** a shim. It is a standalone script
  that also writes this repo's `marketplace.json`, with no clobber guard, no
  branch guard and no GitHub Release. README.md says each plugin repo's script
  is a thin shim.
- aegis, checkup, git-ferry, strunk and warden have scripts of the same size as
  agoge's (689 bytes). Their contents were not read.

External services:

| Service | Used by | Reachable at recon |
|---|---|---|
| raw.githubusercontent.com | validator, CI | Yes |
| github.com over HTTPS (clone, `ls-remote`) | plugin install, tag checks | Yes |
| GitHub API through `gh` | `release-plugin` publish | Yes, authenticated. `gh release list --repo buvis/claude-agoge` exits 0 with no rows, while the repo has tags up to v0.3.1. |
| `git push` to origin | `release-plugin` | Not tried, and must not be. |

## 2. Per-specialist strategy

| Specialist | Verdict | Tactics or reason |
|---|---|---|
| walter (journeys) | armed | (a) Consumer: in an isolated `CLAUDE_CONFIG_DIR`, add the scratch marketplace, install all 8 plugins, list them, then update and uninstall. (b) Maintainer: full `patch` release and `publish` on throwaway plugin and market repos, built like `setup_fixture` in the test script. After an injected failure, follow the printed "Finish by hand" lines literally and check they reach a released state. |
| heidi (integration, db) | armed | No database. Seams: script and shims (run a copy of the agoge shim in a scratch sibling layout; check its `pull --ff-only` then exec); loupe's standalone script against the central manifest (copies only); `marketplace.json` against `claude plugin validate` and each upstream `plugin.json`; script against `gh` (flags `--verify-tag`, `release view` failing for reasons other than "absent"). Also run the test script under `/bin/bash` 3.2. |
| judy (UX, browser) | unarmed | No browser surface: no HTML, server or `package.json` in tracked files. |
| wendy (release truth) | armed | No CHANGELOG, tags or releases in this repo. Check claims: README.md and the `release-plugin` header against behaviour (thin-shim claim vs loupe); marketplace versions against the validator and `git ls-remote --tags https://github.com/buvis/claude-<name>.git`; tags against `gh release list --repo buvis/claude-<name>` (read-only); marketplace descriptions against installed content (e.g. agoge "seven specialists", aegis "five hooks"). |
| peggy (performance) | unarmed | No server or hot path. The surfaces are one-shot scripts run by hand or in CI, bounded by git and network calls, and README.md states no speed claim. |
| trudy (security) | armed | Scratch copies only, fake `gh`. (a) `release-plugin` arithmetic `$((PAT + 1))` on fields split from `plugin.json` `.version`: try a crafted version string that runs a command (suspected from reading, not probed). (b) Hostile `.name`, `publish <version>` argument (reaches `awk -v` and `gh`) and CHANGELOG text. (c) `git add -A` in the release commit picking up ignored-by-mistake or generated files. (d) Validator fetching whatever `source.url` a pull request puts in the manifest, and the workflow declaring no `permissions:`. |

## 3. Mocking strategy

| External | Mock | Report as |
|---|---|---|
| `gh` for any `release-plugin` run | Shell stub first on `PATH` that logs argv and answers `auth status`, `release view`, `release create` (see `setup_fixture`) | `mocked` |
| `git push` / `pull` | Local bare repos as `origin` under `$SCRATCH` | `mocked` |
| raw.githubusercontent.com | None needed. For drift, 404 and 5xx cases, edit a scratch copy of the manifest, or preload a `fetch` stub with `node --import` | stubbed runs `mocked` |

Read-only calls to github.com are real and may be reported `verified`.

## 4. Authoring assignments

- Release script behaviour: extend `scripts/test_release_plugin.sh`, runner
  `bash scripts/test_release_plugin.sh`. This is the only test suite.
- `validate-versions.mjs` has no tests. If a defect is found there, `node --test`
  is the zero-dependency runner that fits (not set up today).
- CI does not run the release script tests. A regression test added there runs
  only by hand.

## 5. Pins and vetoes

Authorization: not asserted

No pins. No vetoes.

## 6. Freshness stamp

- Last recon: 2026-12-14
- Target HEAD: 5f0d0da7645d0fecd9a2d0079df0cca7ddfde259
