# buvis-plugins

Claude Code plugin marketplace for buvis org.

To install a plugin, run these two commands in Claude Code:

```text
/plugin marketplace add buvis/claude-plugins
/plugin install <name>@buvis-plugins
```

`<name>` is a plugin name from
[`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json), for
example `warden`.

Also home of the shared release tooling: each plugin repo's `dev/bin/release`
is a thin shim around [`scripts/release-plugin`](scripts/release-plugin) here,
which bumps the plugin, tags it, publishes its GitHub Release, and updates its entry in
[`.claude-plugin/marketplace.json`](.claude-plugin/marketplace.json) - never
any other plugin's entry. Plugin development expects this repo cloned at
`../claude-plugins`, beside the plugin repos. A release stops before any
change unless that clone is on `master` and equal to `origin/master`. It also
stops before any change when the plugin repo has an unpushed release commit
or the new tag exists already, and prints how to recover.

`scripts/validate-versions.mjs` (run by CI) checks the name and the version of
every marketplace entry against the plugin's upstream `plugin.json`. It accepts
only sources under `https://github.com/buvis/`.
