#!/usr/bin/env bash
# Regression test for scripts/release-plugin's partial-release reporting.
#
# Runs a copy of scripts/release-plugin against throwaway git repos with
# local bare remotes, injects one failure per case, and asserts the exact
# stderr lines and exit codes the partial-release report must produce.
#
# No test framework: plain bash/POSIX, mktemp, git, jq.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REAL_RELEASE_SCRIPT="$SCRIPT_DIR/release-plugin"

ROOT="$(mktemp -d)"
ROOT="$(cd "$ROOT" && pwd -P)"
trap 'rm -rf "$ROOT"' EXIT

cat > "$ROOT/gitconfig" <<'EOF'
[user]
	name = Test User
	email = test@example.com
[init]
	defaultBranch = master
EOF

export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL="$ROOT/gitconfig"

fail() {
  local case_name="$1" expected="$2" actual_file="$3"
  echo "FAIL [$case_name]" >&2
  echo "expected to find: $expected" >&2
  echo "--- captured stderr ---" >&2
  cat "$actual_file" >&2
  echo "-----------------------" >&2
  exit 1
}

assert_contains() {
  local case_name="$1" needle="$2" file="$3"
  grep -qF -- "$needle" "$file" || fail "$case_name" "$needle" "$file"
}

assert_not_contains() {
  local case_name="$1" needle="$2" file="$3"
  if grep -qF -- "$needle" "$file"; then
    fail "$case_name" "ABSENT: $needle" "$file"
  fi
}

# Asserts that each needle appears in file, in increasing line order.
assert_lines_in_order() {
  local case_name="$1" file="$2"
  shift 2
  local prev_line=0
  local needle line
  for needle in "$@"; do
    line="$(grep -nFx -- "$needle" "$file" | head -1 | cut -d: -f1)"
    [ -n "$line" ] || fail "$case_name" "$needle" "$file"
    if [ "$line" -le "$prev_line" ]; then
      fail "$case_name" "$needle (expected after line $prev_line)" "$file"
    fi
    prev_line="$line"
  done
}

assert_exit_nonzero() {
  local case_name="$1" status="$2"
  if [ "$status" -eq 0 ]; then
    echo "FAIL [$case_name]: expected non-zero exit, got $status" >&2
    exit 1
  fi
}

assert_exit_eq() {
  local case_name="$1" status="$2" expected="$3"
  if [ "$status" -ne "$expected" ]; then
    echo "FAIL [$case_name]: expected exit $expected, got $status" >&2
    exit 1
  fi
}

# Builds a fresh plugin+market fixture pair under "$1".
# "$2" is "yes" if the market's marketplace.json should carry a demo entry,
# "no" if it should carry only the unrelated "other" entry.
setup_fixture() {
  local case_dir="$1" include_demo="$2"
  local plugin="$case_dir/plugin"
  local market="$case_dir/market"
  local plugin_bare="$case_dir/plugin.git"
  local market_bare="$case_dir/market.git"

  mkdir -p "$plugin/.claude-plugin" "$plugin/dev/bin" "$market/.claude-plugin" "$market/scripts" \
    "$case_dir/bin" "$case_dir/gh-control"

  # Fake gh: logs every call's args to gh.log, then answers from gh-control/
  # control files (presence of "unauthenticated", "release-exists", or
  # "create-fails" flips that call's exit code); any other subcommand exits 2.
  cat > "$case_dir/bin/gh" <<EOF
#!/bin/sh
echo "\$@" >> "$case_dir/gh.log"
case "\$1 \$2" in
  "auth status")
    [ -f "$case_dir/gh-control/unauthenticated" ] && exit 1
    exit 0
    ;;
  "release view")
    [ -f "$case_dir/gh-control/release-exists" ] && exit 0
    exit 1
    ;;
  "release create")
    [ -f "$case_dir/gh-control/create-fails" ] && exit 1
    exit 0
    ;;
  *)
    exit 2
    ;;
esac
EOF
  chmod +x "$case_dir/bin/gh"

  cat > "$plugin/.claude-plugin/plugin.json" <<'EOF'
{"name": "demo", "version": "0.1.0", "description": "demo plugin"}
EOF
  cat > "$plugin/.claude-plugin/marketplace.json" <<'EOF'
{"plugins": [{"name": "demo", "version": "0.1.0"}]}
EOF
  cat > "$plugin/CHANGELOG.md" <<'EOF'
## [Unreleased]

### Fixed

- fixed a thing

## [0.1.10] - 2026-02-01

### Added

- added a thing

## [0.1.0] - 2026-01-01

### Added

- initial release
EOF

  git init -q -b master "$plugin"
  git -C "$plugin" add -A
  git -C "$plugin" commit -q -m "init"

  git init -q --bare "$plugin_bare"
  git -C "$plugin" remote add origin "$plugin_bare"
  git -C "$plugin" push -q origin master

  if [ "$include_demo" = "yes" ]; then
    # The real shape: a url source. DEMO_REF=v0.1.0 gives a later pin, unset a first pin.
    jq -n --arg ref "${DEMO_REF:-}" '
      {"plugins": [
        {"name": "demo", "version": "0.1.0",
         "source": ({"source": "url", "url": "https://github.com/buvis/claude-demo.git"} + (if $ref == "" then {} else {"ref": $ref} end))},
        {"name": "other", "version": "1.0.0",
         "source": {"source": "url", "url": "https://github.com/buvis/claude-other.git", "ref": "v1.0.0"}}
      ]}' > "$market/.claude-plugin/marketplace.json"
  else
    cat > "$market/.claude-plugin/marketplace.json" <<'EOF'
{"plugins": [{"name": "other", "version": "1.0.0"}]}
EOF
  fi
  cp "$REAL_RELEASE_SCRIPT" "$market/scripts/release-plugin"
  chmod 755 "$market/scripts/release-plugin"

  git init -q -b master "$market"
  git -C "$market" add -A
  git -C "$market" commit -q -m "init"

  git init -q --bare "$market_bare"
  git -C "$market" remote add origin "$market_bare"
  git -C "$market" push -q origin master
}

# Runs the fixture's own release-plugin copy from inside its plugin repo.
# Writes stdout/stderr to the given files and returns the exit status.
run_release() {
  local plugin_dir="$1" out_file="$2" err_file="$3"
  run_release_args "$plugin_dir" "$out_file" "$err_file" patch
  return $?
}

# Like run_release, but passes through arbitrary release-plugin args (used
# for the "publish <version>" subcommand instead of a bump keyword).
run_release_args() {
  local plugin_dir="$1" out_file="$2" err_file="$3"
  shift 3
  ( PATH="$(dirname "$plugin_dir")/bin:$PATH"; cd "$plugin_dir" && "../market/scripts/release-plugin" "$@" ) >"$out_file" 2>"$err_file"
  return $?
}

# --- Case 1: plugin master push rejected, before any push succeeds ---
case_dir="$ROOT/plugin-master-push-rejected"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
mkdir -p "$case_dir/plugin.git/hooks"
cat > "$case_dir/plugin.git/hooks/pre-receive" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$case_dir/plugin.git/hooks/pre-receive"

out="$ROOT/case1.out"; err="$ROOT/case1.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "plugin-master-push-rejected" "$err" \
  "[release] FAILED during: pushing master + tag" \
  "[release] PARTIAL: step \"pushing master + tag\" failed after the release commit and tag v0.1.1 were created in $plugin. The push of master failed." \
  "[release] Check first, in $plugin: git fetch origin, then git log -1 --format=%s origin/master..master. If it prints nothing, the release commit is on origin: do not undo, and finish by hand from \"push origin v0.1.1\". If it prints \"chore: release v0.1.1\", undo or finish by hand." \
  "[release] Undo in $plugin, then run the release again: git tag -d v0.1.1, then git reset HEAD~1, then git checkout -- . (not reset --hard: it deletes files that the release commit took in). The next release stops when untracked files remain: remove them or put them in .gitignore." \
  "[release] Finish by hand: in $plugin push origin master (only when git log --oneline master..origin/master prints nothing; if it prints a line, origin moved: undo), then push origin v0.1.1, then in $market set the demo entry in .claude-plugin/marketplace.json to version 0.1.1 and its source.ref to v0.1.1, commit \"chore: bump demo to v0.1.1\", push origin master, then in $plugin run dev/bin/release publish 0.1.1. Stop at the first step that fails."
assert_exit_nonzero "plugin-master-push-rejected" "$status"

# A rerun before the undo names the unpushed release commit and its recovery,
# not "[Unreleased] section empty", and changes nothing.
release_sha=$(git -C "$plugin" rev-parse HEAD)
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "plugin-master-push-rejected (rerun before undo)" "$status" 1
assert_lines_in_order "plugin-master-push-rejected (rerun before undo)" "$err" \
  "Error: master has the commit \"chore: release v0.1.1\" that origin/master does not have - an earlier release stopped before its push" \
  "[release] Undo in $plugin, then run the release again: git tag -d v0.1.1, then git reset HEAD~1, then git checkout -- . (not reset --hard: it deletes files that the release commit took in). The next release stops when untracked files remain: remove them or put them in .gitignore." \
  "[release] Finish by hand: in $plugin push origin master (only when git log --oneline master..origin/master prints nothing; if it prints a line, origin moved: undo), then push origin v0.1.1, then in $market set the demo entry in .claude-plugin/marketplace.json to version 0.1.1 and its source.ref to v0.1.1, commit \"chore: bump demo to v0.1.1\", push origin master, then in $plugin run dev/bin/release publish 0.1.1. Stop at the first step that fails."
assert_not_contains "plugin-master-push-rejected (rerun before undo)" "[Unreleased] section empty" "$err"
[ "$(git -C "$plugin" rev-parse HEAD)" = "$release_sha" ] \
  || fail "plugin-master-push-rejected (rerun before undo)" "HEAD still the release commit" "$err"

# The printed check and undo, run to the letter, leave a repo that releases
# again. Without the undo the rerun stopped at "[Unreleased] section empty".
rm "$case_dir/plugin.git/hooks/pre-receive"
git -C "$plugin" fetch -q origin
ahead=$(git -C "$plugin" log -1 --format=%s origin/master..master)
[ "$ahead" = "chore: release v0.1.1" ] || fail "plugin-master-push-rejected" "the release commit ahead of origin, got: $ahead" "$err"
git -C "$plugin" tag -d v0.1.1 >/dev/null
git -C "$plugin" reset -q HEAD~1
git -C "$plugin" checkout -q -- .
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "plugin-master-push-rejected (rerun after undo)" "$status" 0
assert_contains "plugin-master-push-rejected (rerun after undo)" "released demo v0.1.1" "$out"

# --- Case 2: tag push rejected, after master push already succeeded ---
case_dir="$ROOT/tag-push-rejected"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
mkdir -p "$case_dir/plugin.git/hooks"
cat > "$case_dir/plugin.git/hooks/pre-receive" <<'EOF'
#!/bin/sh
while read -r old new ref; do
  case "$ref" in
    refs/tags/*) exit 1 ;;
  esac
done
exit 0
EOF
chmod +x "$case_dir/plugin.git/hooks/pre-receive"

out="$ROOT/case2.out"; err="$ROOT/case2.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "tag-push-rejected" "$err" \
  "[release] FAILED during: pushing master + tag" \
  "[release] PARTIAL: step \"pushing master + tag\" failed after demo master was pushed. Tag v0.1.1 is not pushed and the central marketplace is not bumped." \
  "[release] Finish by hand: in $plugin push origin v0.1.1, then in $market set the demo entry in .claude-plugin/marketplace.json to version 0.1.1 and its source.ref to v0.1.1, commit \"chore: bump demo to v0.1.1\", push origin master, then in $plugin run dev/bin/release publish 0.1.1"
assert_exit_nonzero "tag-push-rejected" "$status"

# --- Case 3: no central marketplace entry - refused before any change ---
case_dir="$ROOT/no-central-entry"
setup_fixture "$case_dir" no
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case3.out"; err="$ROOT/case3.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "no-central-entry" "Error: no entry named demo in $market/.claude-plugin/marketplace.json - add the entry before the first release" "$err"
assert_not_contains "no-central-entry" "PARTIAL" "$err"
assert_exit_eq "no-central-entry" "$status" 1
version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
[ "$version" = "0.1.0" ] || fail "no-central-entry" "plugin.json version still 0.1.0, got $version" "$err"
tags=$(git --git-dir="$case_dir/plugin.git" tag)
[ -z "$tags" ] || fail "no-central-entry" "no tags in plugin.git, found: $tags" "$err"

# --- Case 3b: the central entry disappears after the preflight, the late
# check still reports the partial state ---
case_dir="$ROOT/central-entry-removed-mid-release"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
cat > "$plugin/dev/bin/release-build" <<EOF
#!/usr/bin/env bash
jq 'del(.plugins[] | select(.name=="demo"))' "$market/.claude-plugin/marketplace.json" > "$market/.claude-plugin/marketplace.json.tmp"
mv "$market/.claude-plugin/marketplace.json.tmp" "$market/.claude-plugin/marketplace.json"
EOF
chmod 755 "$plugin/dev/bin/release-build"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "add release-build"

out="$ROOT/case3b.out"; err="$ROOT/case3b.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "central-entry-removed-mid-release" "$err" \
  "Error: no central marketplace entry named demo was stamped to v0.1.1" \
  "[release] PARTIAL: step \"verifying central stamp touched only demo\" failed after demo v0.1.1 was pushed and tagged. The central marketplace is not bumped." \
  "[release] Finish by hand in $market: set the demo entry in .claude-plugin/marketplace.json to version 0.1.1 and its source.ref to v0.1.1, commit \"chore: bump demo to v0.1.1\", push origin master, then in $plugin run dev/bin/release publish 0.1.1"
assert_exit_eq "central-entry-removed-mid-release" "$status" 1

# --- Case 4: the stamp operation changed another plugin's entry too ---
case_dir="$ROOT/other-entry-changed"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
cat > "$plugin/dev/bin/release-build" <<EOF
#!/usr/bin/env bash
jq '(.plugins[] | select(.name=="other") | .version) = "9.9.9"' "$market/.claude-plugin/marketplace.json" > "$market/.claude-plugin/marketplace.json.tmp"
mv "$market/.claude-plugin/marketplace.json.tmp" "$market/.claude-plugin/marketplace.json"
EOF
chmod 755 "$plugin/dev/bin/release-build"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "add release-build"

out="$ROOT/case4.out"; err="$ROOT/case4.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "other-entry-changed" "$err" \
  "Error: central stamp changed other plugins' entries - reverting, not pushing" \
  "[release] PARTIAL: step \"verifying central stamp touched only demo\" failed after demo v0.1.1 was pushed and tagged. The central marketplace is not bumped." \
  "[release] Finish by hand in $market: set the demo entry in .claude-plugin/marketplace.json to version 0.1.1 and its source.ref to v0.1.1, commit \"chore: bump demo to v0.1.1\", push origin master, then in $plugin run dev/bin/release publish 0.1.1"
assert_exit_eq "other-entry-changed" "$status" 1

# --- Case 5: marketplace commit rejected ---
case_dir="$ROOT/marketplace-commit-rejected"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
cat > "$market/.git/hooks/pre-commit" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$market/.git/hooks/pre-commit"

out="$ROOT/case5.out"; err="$ROOT/case5.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "marketplace-commit-rejected" "$err" \
  "[release] FAILED during: committing central marketplace bump for demo" \
  "[release] PARTIAL: step \"committing central marketplace bump for demo\" failed after demo v0.1.1 was pushed and tagged. The central marketplace is not bumped." \
  "[release] Finish by hand in $market: set the demo entry in .claude-plugin/marketplace.json to version 0.1.1 and its source.ref to v0.1.1, commit \"chore: bump demo to v0.1.1\", push origin master, then in $plugin run dev/bin/release publish 0.1.1"
assert_exit_nonzero "marketplace-commit-rejected" "$status"

# --- Case 6: marketplace push rejected ---
case_dir="$ROOT/marketplace-push-rejected"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
mkdir -p "$case_dir/market.git/hooks"
cat > "$case_dir/market.git/hooks/pre-receive" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$case_dir/market.git/hooks/pre-receive"

out="$ROOT/case6.out"; err="$ROOT/case6.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "marketplace-push-rejected" "$err" \
  "[release] FAILED during: pushing marketplace" \
  "[release] PARTIAL: step \"pushing marketplace\" failed after demo v0.1.1 was pushed and tagged. The central marketplace bump is committed but not pushed." \
  "[release] Finish by hand in $market: git pull --rebase origin master (needed when origin moved), then git push origin master, then in $plugin run dev/bin/release publish 0.1.1"
assert_not_contains "marketplace-push-rejected" "set the" "$err"
assert_exit_nonzero "marketplace-push-rejected" "$status"

# --- Case 6b: marketplace origin moves during the release; the printed
# commands finish the bump ---
case_dir="$ROOT/marketplace-origin-moved"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
scratch="$case_dir/scratch-clone"
git clone -q "$case_dir/market.git" "$scratch"
cat > "$plugin/dev/bin/release-build" <<EOF
#!/usr/bin/env bash
echo "moved" > "$scratch/moved.txt"
git -C "$scratch" add -A
git -C "$scratch" commit -q -m "origin moved"
git -C "$scratch" push -q origin master
EOF
chmod 755 "$plugin/dev/bin/release-build"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "add release-build"

out="$ROOT/case6b.out"; err="$ROOT/case6b.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "marketplace-origin-moved" "$err" \
  "[release] FAILED during: pushing marketplace" \
  "[release] Finish by hand in $market: git pull --rebase origin master (needed when origin moved), then git push origin master, then in $plugin run dev/bin/release publish 0.1.1"
assert_exit_nonzero "marketplace-origin-moved" "$status"
git -C "$market" pull -q --rebase origin master 2>>"$err" || fail "marketplace-origin-moved" "git pull --rebase origin master succeeds" "$err"
git -C "$market" push -q origin master 2>>"$err" || fail "marketplace-origin-moved" "git push origin master succeeds" "$err"
central_version=$(git --git-dir="$case_dir/market.git" show master:.claude-plugin/marketplace.json | jq -r '.plugins[] | select(.name == "demo").version')
[ "$central_version" = "0.1.1" ] || fail "marketplace-origin-moved" "bare marketplace demo version 0.1.1, got $central_version" "$err"

# --- Case 7: success control (no failure injected) ---
case_dir="$ROOT/success-control"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case7.out"; err="$ROOT/case7.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_exit_eq "success-control" "$status" 0
assert_contains "success-control" "released demo v0.1.1" "$out"
assert_not_contains "success-control" "PARTIAL" "$err"
create_calls=$(grep -c '^release create' "$case_dir/gh.log")
[ "$create_calls" = "1" ] || fail "success-control" "exactly one release create call, got $create_calls" "$err"
assert_contains "success-control" "release create v0.1.1 --verify-tag --title v0.1.1 --notes ### Fixed" "$case_dir/gh.log"
assert_contains "success-control" "- fixed a thing" "$case_dir/gh.log"
assert_not_contains "success-control" "- initial release" "$case_dir/gh.log"
assert_not_contains "success-control" "- added a thing" "$case_dir/gh.log"

# --- Case 7b: GitHub Release create fails after marketplace push ---
case_dir="$ROOT/create-fails"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
touch "$case_dir/gh-control/create-fails"

out="$ROOT/case7b.out"; err="$ROOT/case7b.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_lines_in_order "create-fails" "$err" \
  "[release] FAILED during: publishing GitHub Release v0.1.1" \
  "[release] PARTIAL: step \"publishing GitHub Release v0.1.1\" failed after demo v0.1.1 was pushed, tagged and bumped in the central marketplace. The GitHub Release is not published." \
  "[release] Finish by hand in $plugin: dev/bin/release publish 0.1.1"
assert_exit_nonzero "create-fails" "$status"
central_version=$(git --git-dir="$case_dir/market.git" show master:.claude-plugin/marketplace.json | jq -r '.plugins[] | select(.name == "demo").version')
[ "$central_version" = "0.1.1" ] || fail "create-fails" "bare marketplace demo version 0.1.1, got $central_version" "$err"

# --- Case 8: wrong branch ---
case_dir="$ROOT/wrong-branch"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
git -C "$plugin" checkout -q -b feature/x

out="$ROOT/case8.out"; err="$ROOT/case8.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "wrong-branch" "Error: plugin repo is on branch 'feature/x' - release only from master" "$err"
assert_exit_nonzero "wrong-branch" "$status"
version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
[ "$version" = "0.1.0" ] || fail "wrong-branch" "plugin.json version still 0.1.0, got $version" "$err"
tags=$(git --git-dir="$case_dir/plugin.git" tag)
[ -z "$tags" ] || fail "wrong-branch" "no tags in plugin.git, found: $tags" "$err"

# --- Case 9: detached HEAD ---
case_dir="$ROOT/detached-head"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
git -C "$plugin" checkout -q --detach

out="$ROOT/case9.out"; err="$ROOT/case9.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "detached-head" "Error: plugin repo is on branch '(detached HEAD)' - release only from master" "$err"
assert_exit_nonzero "detached-head" "$status"
version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
[ "$version" = "0.1.0" ] || fail "detached-head" "plugin.json version still 0.1.0, got $version" "$err"
tags=$(git --git-dir="$case_dir/plugin.git" tag)
[ -z "$tags" ] || fail "detached-head" "no tags in plugin.git, found: $tags" "$err"

# --- Case 10: local ahead of origin/master ---
case_dir="$ROOT/local-ahead"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
echo "extra" > "$plugin/extra.txt"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "local ahead commit"

out="$ROOT/case10.out"; err="$ROOT/case10.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_exit_eq "local-ahead" "$status" 0
assert_contains "local-ahead" "Already up to date." "$out"

# --- Case 11: local behind origin/master ---
case_dir="$ROOT/local-behind"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
scratch="$case_dir/scratch-clone"
git clone -q "$case_dir/plugin.git" "$scratch"
echo "remote-ahead" > "$scratch/remote.txt"
git -C "$scratch" add -A
git -C "$scratch" commit -q -m "remote ahead commit"
git -C "$scratch" push -q origin master
remote_sha=$(git -C "$scratch" rev-parse HEAD)

out="$ROOT/case11.out"; err="$ROOT/case11.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_exit_eq "local-behind" "$status" 0
release_sha=$(git -C "$plugin" rev-parse HEAD)
parent_sha=$(git -C "$plugin" log --format=%P -1 "$release_sha")
[ "$parent_sha" = "$remote_sha" ] || fail "local-behind" "release commit parent $remote_sha, got $parent_sha" "$err"

# --- Case 12: diverged from origin/master ---
case_dir="$ROOT/diverged"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
echo "local-diverge" > "$plugin/local.txt"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "local diverge commit"
scratch="$case_dir/scratch-clone"
git clone -q "$case_dir/plugin.git" "$scratch"
echo "remote-diverge" > "$scratch/remote.txt"
git -C "$scratch" add -A
git -C "$scratch" commit -q -m "remote diverge commit"
git -C "$scratch" push -q origin master

out="$ROOT/case12.out"; err="$ROOT/case12.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "diverged" "[release] FAILED during: checking plugin repo is on master and up to date with origin/master" "$err"
assert_exit_nonzero "diverged" "$status"
version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
[ "$version" = "0.1.0" ] || fail "diverged" "plugin.json version still 0.1.0, got $version" "$err"
tags=$(git --git-dir="$case_dir/plugin.git" tag)
[ -z "$tags" ] || fail "diverged" "no tags in plugin.git, found: $tags" "$err"

# --- Case 13: gh unauthenticated blocks a bump release before any mutation ---
case_dir="$ROOT/gh-unauthenticated"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
mkdir -p "$case_dir/gh-control"
touch "$case_dir/gh-control/unauthenticated"

out="$ROOT/case13.out"; err="$ROOT/case13.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "gh-unauthenticated" "Error: gh is not authenticated - run gh auth login" "$err"
assert_exit_eq "gh-unauthenticated" "$status" 1
version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
[ "$version" = "0.1.0" ] || fail "gh-unauthenticated" "plugin.json version still 0.1.0, got $version" "$err"
tags=$(git --git-dir="$case_dir/plugin.git" tag)
[ -z "$tags" ] || fail "gh-unauthenticated" "no tags in plugin.git, found: $tags" "$err"

# --- Case 14: publish an already-released version whose CHANGELOG section
# is the LAST one in the file ---
case_dir="$ROOT/publish-last-section"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case14.out"; err="$ROOT/case14.err"
run_release_args "$plugin" "$out" "$err" publish 0.1.0; status=$?

assert_exit_eq "publish-last-section" "$status" 0
assert_contains "publish-last-section" "release create v0.1.0 --verify-tag --title v0.1.0 --notes ### Added" "$case_dir/gh.log"
assert_contains "publish-last-section" "- initial release" "$case_dir/gh.log"
version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
[ "$version" = "0.1.0" ] || fail "publish-last-section" "plugin.json version still 0.1.0, got $version" "$err"
tags=$(git --git-dir="$case_dir/plugin.git" tag)
[ -z "$tags" ] || fail "publish-last-section" "no tags in plugin.git, found: $tags" "$err"

# --- Case 15: publish with a leading "v" and a MIDDLE CHANGELOG section,
# must not bleed into the section that follows it ---
case_dir="$ROOT/publish-middle-section"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case15.out"; err="$ROOT/case15.err"
run_release_args "$plugin" "$out" "$err" publish v0.1.10; status=$?

assert_exit_eq "publish-middle-section" "$status" 0
assert_contains "publish-middle-section" "release create v0.1.10 --verify-tag --title v0.1.10 --notes ### Added" "$case_dir/gh.log"
assert_contains "publish-middle-section" "- added a thing" "$case_dir/gh.log"
assert_not_contains "publish-middle-section" "- initial release" "$case_dir/gh.log"
assert_not_contains "publish-middle-section" "vv0.1.10" "$case_dir/gh.log"

# --- Case 16: publish a version whose GitHub Release already exists ---
case_dir="$ROOT/publish-release-exists"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
mkdir -p "$case_dir/gh-control"
touch "$case_dir/gh-control/release-exists"

out="$ROOT/case16.out"; err="$ROOT/case16.err"
run_release_args "$plugin" "$out" "$err" publish 0.1.0; status=$?

assert_exit_eq "publish-release-exists" "$status" 0
assert_contains "publish-release-exists" "[release] GitHub Release v0.1.0 exists already - nothing to publish" "$out"
assert_not_contains "publish-release-exists" "release create" "$case_dir/gh.log"

# --- Case 17: publish a version with no CHANGELOG section at all ---
case_dir="$ROOT/publish-no-notes"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case17.out"; err="$ROOT/case17.err"
run_release_args "$plugin" "$out" "$err" publish 9.9.9; status=$?

assert_contains "publish-no-notes" "Error: CHANGELOG.md has no notes for v9.9.9" "$err"
assert_exit_nonzero "publish-no-notes" "$status"
assert_not_contains "publish-no-notes" "release create" "$case_dir/gh.log"

# --- Case 18: publish a version that was never released, only mentioned
# implicitly via [Unreleased] - it has no "## [0.1.1]" heading ---
case_dir="$ROOT/publish-unreleased-only"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case18.out"; err="$ROOT/case18.err"
run_release_args "$plugin" "$out" "$err" publish 0.1.1; status=$?

assert_contains "publish-unreleased-only" "Error: CHANGELOG.md has no notes for v0.1.1" "$err"
assert_exit_nonzero "publish-unreleased-only" "$status"
assert_not_contains "publish-unreleased-only" "release create" "$case_dir/gh.log"

# --- Case 19: publish subcommand with no version argument ---
case_dir="$ROOT/publish-missing-version"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"

out="$ROOT/case19.out"; err="$ROOT/case19.err"
run_release_args "$plugin" "$out" "$err" publish; status=$?

assert_contains "publish-missing-version" "publish <version>" "$err"
assert_exit_eq "publish-missing-version" "$status" 1

# Asserts that a refused release changed nothing: plugin.json version, tags
# in plugin.git, and the master of market.git ("$2" = its sha before the run).
assert_nothing_released() {
  local case_name="$1" market_sha="$2" version tags market_now
  version=$(jq -r .version "$plugin/.claude-plugin/plugin.json")
  [ "$version" = "0.1.0" ] || fail "$case_name" "plugin.json version still 0.1.0, got $version" "$err"
  tags=$(git --git-dir="$case_dir/plugin.git" tag)
  [ -z "$tags" ] || fail "$case_name" "no tags in plugin.git, found: $tags" "$err"
  market_now=$(git --git-dir="$case_dir/market.git" rev-parse master)
  [ "$market_now" = "$market_sha" ] || fail "$case_name" "market.git master still $market_sha, got $market_now" "$err"
}

# --- Case 20: marketplace clone on a feature branch - the bump would stay
# local while the script reports success ---
case_dir="$ROOT/marketplace-on-feature-branch"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
git -C "$market" checkout -q -b feature/x
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)

out="$ROOT/case20.out"; err="$ROOT/case20.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "marketplace-on-feature-branch" "Error: marketplace repo is on branch 'feature/x' - release only with it on master" "$err"
assert_exit_eq "marketplace-on-feature-branch" "$status" 1
assert_nothing_released "marketplace-on-feature-branch" "$market_sha"

# --- Case 21: marketplace clone has an unpushed commit - the release would
# publish it ---
case_dir="$ROOT/marketplace-ahead"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
echo "wip" > "$market/unreviewed.txt"
git -C "$market" add -A
git -C "$market" commit -q -m "wip: not meant to be public"
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)

out="$ROOT/case21.out"; err="$ROOT/case21.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "marketplace-ahead" "Error: marketplace repo master is 1 ahead of and 0 behind origin/master - push or pull it before the release" "$err"
assert_exit_eq "marketplace-ahead" "$status" 1
assert_nothing_released "marketplace-ahead" "$market_sha"

# --- Case 22: marketplace clone is behind origin - found only by the fetch ---
case_dir="$ROOT/marketplace-behind"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
scratch="$case_dir/scratch-clone"
git clone -q "$case_dir/market.git" "$scratch"
echo "remote-ahead" > "$scratch/remote.txt"
git -C "$scratch" add -A
git -C "$scratch" commit -q -m "remote ahead commit"
git -C "$scratch" push -q origin master
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)

out="$ROOT/case22.out"; err="$ROOT/case22.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "marketplace-behind" "Error: marketplace repo master is 0 ahead of and 1 behind origin/master - push or pull it before the release" "$err"
assert_exit_eq "marketplace-behind" "$status" 1
assert_nothing_released "marketplace-behind" "$market_sha"

# --- Case 22b: the clone is behind an origin that has the entry - the
# message names the pull, not a missing entry ---
case_dir="$ROOT/marketplace-behind-entry-on-origin"
setup_fixture "$case_dir" no
plugin="$case_dir/plugin"
market="$case_dir/market"
scratch="$case_dir/scratch-clone"
git clone -q "$case_dir/market.git" "$scratch"
jq '.plugins += [{"name": "demo", "version": "0.1.0"}]' "$scratch/.claude-plugin/marketplace.json" > "$case_dir/marketplace.new"
mv "$case_dir/marketplace.new" "$scratch/.claude-plugin/marketplace.json"
git -C "$scratch" commit -q -am "add the demo entry"
git -C "$scratch" push -q origin master
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)

out="$ROOT/case22b.out"; err="$ROOT/case22b.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "marketplace-behind-entry-on-origin" "Error: marketplace repo master is 0 ahead of and 1 behind origin/master - push or pull it before the release" "$err"
assert_not_contains "marketplace-behind-entry-on-origin" "no entry named demo" "$err"
assert_exit_eq "marketplace-behind-entry-on-origin" "$status" 1
assert_nothing_released "marketplace-behind-entry-on-origin" "$market_sha"

# --- Case 22c: the clone has no origin/master ref to compare with - a clear
# error, not a message with two empty counts ---
case_dir="$ROOT/marketplace-no-origin-master-ref"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
git -C "$market" config remote.origin.fetch "+refs/heads/*:refs/remotes/elsewhere/*"
git -C "$market" update-ref -d refs/remotes/origin/master
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)

out="$ROOT/case22c.out"; err="$ROOT/case22c.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "marketplace-no-origin-master-ref" "Error: cannot compare the marketplace repo with origin/master" "$err"
assert_not_contains "marketplace-no-origin-master-ref" "ahead of and" "$err"
assert_exit_eq "marketplace-no-origin-master-ref" "$status" 1
assert_nothing_released "marketplace-no-origin-master-ref" "$market_sha"

# Asserts that a refused release left the plugin repo as it was: HEAD at
# "$2", no local tag, clean tree.
assert_plugin_untouched() {
  local case_name="$1" head_sha="$2" head_now tags dirty
  head_now=$(git -C "$plugin" rev-parse HEAD)
  [ "$head_now" = "$head_sha" ] || fail "$case_name" "plugin HEAD still $head_sha, got $head_now" "$err"
  tags=$(git -C "$plugin" tag)
  [ -z "$tags" ] || fail "$case_name" "no tags in the plugin repo, found: $tags" "$err"
  dirty=$(git -C "$plugin" status --porcelain)
  [ -z "$dirty" ] || fail "$case_name" "clean plugin tree, found: $dirty" "$err"
}

# --- Case 23: plugin.json has no version - no "release vnull..1" commit ---
case_dir="$ROOT/version-missing"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
cat > "$plugin/.claude-plugin/plugin.json" <<'EOF'
{"name": "demo", "description": "demo plugin"}
EOF
git -C "$plugin" commit -q -am "drop version"
head_sha=$(git -C "$plugin" rev-parse HEAD)

out="$ROOT/case23.out"; err="$ROOT/case23.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "version-missing" "Error: .version in $plugin/.claude-plugin/plugin.json is 'null' - expected N.N.N with digits only" "$err"
assert_exit_eq "version-missing" "$status" 1
assert_plugin_untouched "version-missing" "$head_sha"

# --- Case 24: a version field that holds a command - shell arithmetic must
# never see it ---
case_dir="$ROOT/version-holds-command"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
cat > "$plugin/.claude-plugin/plugin.json" <<'EOF'
{"name": "demo", "version": "0.1.BASH_VERSINFO[$(touch PWNED)0]", "description": "demo plugin"}
EOF
git -C "$plugin" commit -q -am "craft version"
head_sha=$(git -C "$plugin" rev-parse HEAD)

out="$ROOT/case24.out"; err="$ROOT/case24.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "version-holds-command" "expected N.N.N with digits only" "$err"
assert_exit_eq "version-holds-command" "$status" 1
[ ! -e "$plugin/PWNED" ] || fail "version-holds-command" "no file PWNED in the plugin repo" "$err"
assert_plugin_untouched "version-holds-command" "$head_sha"

# --- Case 25: versions that a loose pattern lets through - a leading zero is
# octal for the shell (in each field), a field past 2^63 wraps to a negative
# number, and a command beside a valid version still runs ---
i=0
for crafted in '0.1.08' '0.01.0' '01.1.0' '0.1.9223372036854775807' '0.1.0+BASH_VERSINFO[$(touch PWNED)0]' 'BASH_VERSINFO[$(touch PWNED)0]+0.1.0'; do
  i=$((i + 1))
  case_dir="$ROOT/version-loose-$i"
  setup_fixture "$case_dir" yes
  plugin="$case_dir/plugin"
  market="$case_dir/market"
  jq --arg v "$crafted" '.version = $v' "$plugin/.claude-plugin/plugin.json" > "$case_dir/plugin.json.new"
  mv "$case_dir/plugin.json.new" "$plugin/.claude-plugin/plugin.json"
  git -C "$plugin" commit -q -am "craft version"
  head_sha=$(git -C "$plugin" rev-parse HEAD)

  out="$ROOT/case25-$i.out"; err="$ROOT/case25-$i.err"
  run_release "$plugin" "$out" "$err"; status=$?

  assert_contains "version-loose-$i" "is '$crafted' - expected N.N.N with digits only, no leading zero and at most 9 digits in a field" "$err"
  assert_exit_eq "version-loose-$i" "$status" 1
  [ ! -e "$plugin/PWNED" ] || fail "version-loose-$i" "no file PWNED in the plugin repo" "$err"
  assert_plugin_untouched "version-loose-$i" "$head_sha"
done

# --- Case 26: an untracked file that status.showUntrackedFiles=no hides - the
# release commit would take it in (git add -A) and publish it ---
case_dir="$ROOT/hidden-untracked-file"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
git -C "$plugin" config status.showUntrackedFiles no
echo "private note" > "$plugin/notes.txt"
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)

out="$ROOT/case26.out"; err="$ROOT/case26.err"
run_release "$plugin" "$out" "$err"; status=$?

assert_contains "hidden-untracked-file" "Error: working tree has uncommitted changes" "$err"
assert_contains "hidden-untracked-file" "?? notes.txt" "$err"
assert_exit_eq "hidden-untracked-file" "$status" 1
assert_nothing_released "hidden-untracked-file" "$market_sha"

# --- Cases 27-30: the central stamp pins version and source.ref together ---
central_entry() { # case_dir name -> the entry in the bare market master, as compact JSON
  git --git-dir="$1/market.git" show master:.claude-plugin/marketplace.json | jq -c --arg n "$2" '.plugins[] | select(.name == $n)'
}

# first release pins the entry to the new tag
case_dir="$ROOT/first-pin"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
out="$ROOT/case27.out"; err="$ROOT/case27.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "first release pins the entry to the new tag" "$status" 0
got=$(central_entry "$case_dir" demo)
want='{"name":"demo","version":"0.1.1","source":{"source":"url","url":"https://github.com/buvis/claude-demo.git","ref":"v0.1.1"}}'
[ "$got" = "$want" ] || fail "first release pins the entry to the new tag" "$want, got $got" "$err"

# later release moves the pin with the version
case_dir="$ROOT/later-pin"
DEMO_REF=v0.1.0 setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
out="$ROOT/case28.out"; err="$ROOT/case28.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "later release moves the pin with the version" "$status" 0
got=$(central_entry "$case_dir" demo)
[ "$got" = "$want" ] || fail "later release moves the pin with the version" "$want, got $got" "$err"

# other entries and the url are untouched by the stamp
want_other='{"name":"other","version":"1.0.0","source":{"source":"url","url":"https://github.com/buvis/claude-other.git","ref":"v1.0.0"}}'
[ "$(central_entry "$case_dir" other)" = "$want_other" ] \
  || fail "other entries and the url are untouched by the stamp" "$want_other" "$err"

# a stamp that leaves a wrong ref is refused and reverted (failed validation)
case_dir="$ROOT/bad-ref-stamp"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
sed -i.bak 's/source.ref = ("v" + $v)/source.ref = "v0.0.0"/' "$market/scripts/release-plugin" && rm -f "$market/scripts/release-plugin.bak"
git -C "$market" commit -q -am "break the stamp"
git -C "$market" push -q origin master
out="$ROOT/case29.out"; err="$ROOT/case29.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_nonzero "bad-ref-stamp" "$status"
assert_contains "bad-ref-stamp" "Error: no central marketplace entry named demo was stamped to v0.1.1" "$err"
[ "$(central_entry "$case_dir" demo | jq -r '.source.ref // "none"')" = "none" ] \
  || fail "bad-ref-stamp" "central master still unpinned" "$err"

# recovery text names version and ref
case_dir="$ROOT/recovery-wording"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
git -C "$plugin" remote set-url --push origin "$case_dir/missing.git"
out="$ROOT/case30.out"; err="$ROOT/case30.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_nonzero "recovery text names version and ref" "$status"
assert_contains "recovery text names version and ref" "to version 0.1.1 and its source.ref to v0.1.1, commit" "$err"
assert_not_contains "recovery text names version and ref" "to 0.1.1, commit" "$err"
[ "$(grep -c 'to version \$VERSION and its source.ref to v\$VERSION, commit' "$REAL_RELEASE_SCRIPT")" = "3" ] \
  || fail "recovery text names version and ref" "three stages carry the new wording" "$err"

# --- Case 31: origin moves after a failed master push - the rerun names the
# release commit before the pull stops on the diverged master ---
case_dir="$ROOT/unpushed-release-origin-moved"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
printf '#!/bin/sh\nexit 1\n' > "$case_dir/plugin.git/hooks/pre-receive"
chmod +x "$case_dir/plugin.git/hooks/pre-receive"
out="$ROOT/case31.out"; err="$ROOT/case31.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_nonzero "unpushed-release-origin-moved (first run)" "$status"
rm "$case_dir/plugin.git/hooks/pre-receive"
scratch="$case_dir/scratch-clone"
git clone -q "$case_dir/plugin.git" "$scratch"
echo "remote" > "$scratch/remote.txt"
git -C "$scratch" add -A
git -C "$scratch" commit -q -m "remote commit"
git -C "$scratch" push -q origin master

run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "unpushed-release-origin-moved" "$status" 1
assert_contains "unpushed-release-origin-moved" "Error: master has the commit \"chore: release v0.1.1\" that origin/master does not have" "$err"
assert_contains "unpushed-release-origin-moved" "[release] Undo in $plugin, then run the release again: git tag -d v0.1.1, then git reset HEAD~1" "$err"
assert_not_contains "unpushed-release-origin-moved" "FAILED during" "$err"

# A commit after the release commit: the printed undo would drop it.
echo "later" > "$plugin/later.txt"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "later commit"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "unpushed-release-not-head" "$status" 1
assert_contains "unpushed-release-not-head" "[release] Other commits follow the release commit, so no undo applies: check git log --oneline origin/master..master in $plugin and remove the release commit by hand." "$err"
assert_not_contains "unpushed-release-not-head" "git reset HEAD~1" "$err"

# --- Case 32: a local tag v<next> exists before the release - refused before
# any change, with the way out ---
case_dir="$ROOT/stale-local-tag"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
git -C "$plugin" tag -a v0.1.1 -m "stale"
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)
head_sha=$(git -C "$plugin" rev-parse HEAD)
out="$ROOT/case32.out"; err="$ROOT/case32.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "stale-local-tag" "$status" 1
assert_contains "stale-local-tag" "Error: tag v0.1.1 exists already in $plugin and points to $(git -C "$plugin" rev-parse --short HEAD) init, while plugin.json has 0.1.0" "$err"
assert_contains "stale-local-tag" "[release] Check git ls-remote --tags origin v0.1.1. If it prints a line, v0.1.1 is released: set the version in plugin.json to 0.1.1. If it prints nothing, delete the stale local tag with git tag -d v0.1.1, then run the release again." "$err"
assert_nothing_released "stale-local-tag" "$market_sha"
[ "$(git -C "$plugin" rev-parse HEAD)" = "$head_sha" ] || fail "stale-local-tag" "no release commit" "$err"
[ -z "$(git -C "$plugin" status --porcelain)" ] || fail "stale-local-tag" "a clean working tree" "$err"
git -C "$plugin" tag -d v0.1.1 >/dev/null
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "stale-local-tag (rerun after tag -d)" "$status" 0
assert_contains "stale-local-tag (rerun after tag -d)" "released demo v0.1.1" "$out"

# --- Case 33: release-build fails after the stamp - the printed undo restores
# a repo that releases again ---
case_dir="$ROOT/release-build-fails"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
printf '#!/bin/sh\necho built > built.txt\nexit 1\n' > "$plugin/dev/bin/release-build"
chmod 755 "$plugin/dev/bin/release-build"
git -C "$plugin" add -A
git -C "$plugin" commit -q -m "add release-build"
git -C "$plugin" push -q origin master
market_sha=$(git --git-dir="$case_dir/market.git" rev-parse master)
out="$ROOT/case33.out"; err="$ROOT/case33.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_nonzero "release-build-fails" "$status"
assert_lines_in_order "release-build-fails" "$err" \
  "[release] FAILED during: running dev/bin/release-build" \
  "[release] PARTIAL: step \"running dev/bin/release-build\" failed after the release changed files in $plugin. No release commit and no tag v0.1.1 exist." \
  "[release] Undo in $plugin, then run the release again: git reset, then git checkout -- . (git reset unstages what the release staged; not reset --hard: it deletes files that the release created). The next release stops when untracked files remain: remove them or put them in .gitignore."
git -C "$plugin" reset -q
git -C "$plugin" checkout -q -- .
rm "$plugin/built.txt"
assert_nothing_released "release-build-fails" "$market_sha"
printf '#!/bin/sh\nexit 0\n' > "$plugin/dev/bin/release-build"
git -C "$plugin" commit -q -am "fix release-build"
git -C "$plugin" push -q origin master
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "release-build-fails (rerun after undo)" "$status" 0
assert_contains "release-build-fails (rerun after undo)" "released demo v0.1.1" "$out"

# --- Case 34: the release commit fails after git add -A staged the files ---
case_dir="$ROOT/release-commit-fails"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
printf '#!/bin/sh\nexit 1\n' > "$plugin/.git/hooks/pre-commit"
chmod +x "$plugin/.git/hooks/pre-commit"
out="$ROOT/case34.out"; err="$ROOT/case34.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_nonzero "release-commit-fails" "$status"
assert_lines_in_order "release-commit-fails" "$err" \
  "[release] FAILED during: committing release v0.1.1" \
  "[release] PARTIAL: step \"committing release v0.1.1\" failed after the release changed files in $plugin. No release commit and no tag v0.1.1 exist."
rm "$plugin/.git/hooks/pre-commit"
git -C "$plugin" reset -q
git -C "$plugin" checkout -q -- .
[ -z "$(git -C "$plugin" status --porcelain --untracked-files=normal)" ] \
  || fail "release-commit-fails" "a clean working tree after the undo" "$err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "release-commit-fails (rerun after undo)" "$status" 0
assert_contains "release-commit-fails (rerun after undo)" "released demo v0.1.1" "$out"

# --- Case 35: the tag step fails after the release commit ---
case_dir="$ROOT/tag-step-fails"
setup_fixture "$case_dir" yes
plugin="$case_dir/plugin"
market="$case_dir/market"
# A held ref lock makes git tag fail, as a full disk or a crash would.
mkdir -p "$plugin/.git/refs/tags"
touch "$plugin/.git/refs/tags/v0.1.1.lock"
out="$ROOT/case35.out"; err="$ROOT/case35.err"
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_nonzero "tag-step-fails" "$status"
committed_recovery="[release] Undo in $plugin, then run the release again: git reset HEAD~1, then git checkout -- . (not reset --hard: it deletes files that the release commit took in). The next release stops when untracked files remain: remove them or put them in .gitignore."
assert_lines_in_order "tag-step-fails" "$err" \
  "[release] FAILED during: tagging v0.1.1" \
  "[release] PARTIAL: step \"tagging v0.1.1\" failed after the release commit was created in $plugin. Tag v0.1.1 is not created and nothing is pushed." \
  "$committed_recovery"
# The rerun names the release commit with the same undo.
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "tag-step-fails (rerun before undo)" "$status" 1
assert_lines_in_order "tag-step-fails (rerun before undo)" "$err" \
  "Error: master has the commit \"chore: release v0.1.1\" that origin/master does not have - an earlier release stopped before its push" \
  "$committed_recovery"
assert_not_contains "tag-step-fails (rerun before undo)" "git tag -d" "$err"
rm "$plugin/.git/refs/tags/v0.1.1.lock"
git -C "$plugin" reset -q HEAD~1
git -C "$plugin" checkout -q -- .
run_release "$plugin" "$out" "$err"; status=$?
assert_exit_eq "tag-step-fails (rerun after undo)" "$status" 0
assert_contains "tag-step-fails (rerun after undo)" "released demo v0.1.1" "$out"

echo "All release-plugin partial-release report cases passed."
exit 0
