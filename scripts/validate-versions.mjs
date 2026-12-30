// Fail if any version in marketplace.json drifts from the plugin's real
// upstream .claude-plugin/plugin.json. This is the safety net for the bug where
// a release once stamped one plugin's version onto every entry in the list.
//
// Run locally:  node scripts/validate-versions.mjs
// Test:         node --test scripts/validate-versions.test.mjs
// In CI:        .github/workflows/validate-versions.yml
//
// Zero dependencies: needs Node 18+ for global fetch.

import { realpathSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

// The check fetches what the manifest names, so it accepts buvis repos only.
// A green result then means "same version as the buvis repo".
const SOURCE_URL = /^https:\/\/github\.com\/buvis\/[A-Za-z0-9][A-Za-z0-9._-]*$/;

// "https://github.com/buvis/claude-warden.git" + branch ->
// "https://raw.githubusercontent.com/buvis/claude-warden/<branch>/.claude-plugin/plugin.json"
function rawPluginUrl(repoUrl, branch) {
  const base = repoUrl.replace(/\.git$/, '').replace('github.com', 'raw.githubusercontent.com');
  return `${base}/${branch}/.claude-plugin/plugin.json`;
}

// Reads the manifest at a release tag only. No fallback to a branch.
async function tagManifest(repoUrl, ref, fetchFn) {
  const url = rawPluginUrl(repoUrl, ref);
  const res = await fetchFn(url);
  if (res.ok) {
    try {
      return JSON.parse(await res.text());
    } catch {
      throw new Error(`invalid JSON at ${url}`);
    }
  }
  if (res.status === 404) throw new Error(`tag ${show(ref)} or its plugin.json not found for ${repoUrl}`);
  throw new Error(`HTTP ${res.status} fetching ${url}`);
}

async function upstreamManifest(repoUrl, fetchFn) {
  for (const branch of ['master', 'main']) {
    const url = rawPluginUrl(repoUrl, branch);
    const res = await fetchFn(url);
    if (res.ok) {
      try {
        return JSON.parse(await res.text());
      } catch {
        // Not the parser message: it quotes the response body.
        throw new Error(`invalid JSON at ${url}`);
      }
    }
    if (res.status !== 404) {
      throw new Error(`HTTP ${res.status} fetching ${url}`);
    }
  }
  throw new Error(`plugin.json not found on master or main for ${repoUrl}`);
}

// A value from upstream goes into the output only in this form, so a crafted
// plugin.json cannot write a line of its own.
const show = (value) => {
  if (value === undefined) return '(missing)';
  return typeof value === 'string' && /^[\w.+-]{1,64}$/.test(value) ? value : '(not a plain value)';
};

async function entryProblem(plugin, fetchFn) {
  if (typeof plugin.version !== 'string' || plugin.version === '') return 'no version in the marketplace entry';
  // Another source type installs from its own fields (repo, package), not from the url that this check reads.
  if (plugin.source?.source !== 'url') return 'source.source must be "url"';
  if (!SOURCE_URL.test(plugin.source.url ?? '')) return 'source.url must be https://github.com/buvis/<repo> or <repo>.git';
  const pin = ['sha', 'path'].find((key) => plugin.source[key] !== undefined);
  if (pin) return `source.${pin} is set, but this check reads only the root of master or main`;
  const { ref } = plugin.source;
  if (ref !== undefined && ref !== `v${plugin.version}`) return `source.ref must be v${plugin.version}`;
  let upstream;
  try {
    upstream = ref === undefined
      ? await upstreamManifest(plugin.source.url, fetchFn)
      : await tagManifest(plugin.source.url, ref, fetchFn);
  } catch (err) {
    return err.message;
  }
  if (upstream?.name !== plugin.name) return `upstream plugin.json is named ${show(upstream?.name)}`;
  const status = upstream.version === plugin.version ? 'ok' : 'DRIFT';
  console.log(`${status.padEnd(5)} ${plugin.name.padEnd(16)} marketplace=${plugin.version} upstream=${show(upstream.version)}`);
  if (upstream.version !== plugin.version) return `marketplace ${plugin.version} != upstream ${show(upstream.version)}`;
  return null;
}

// Returns one line for each problem. An empty list means the marketplace is valid.
export async function findProblems(marketplace, fetchFn = fetch) {
  const plugins = marketplace?.plugins;
  if (!Array.isArray(plugins) || plugins.length === 0) return ['marketplace.json lists no plugins'];
  const problems = [];
  for (const plugin of plugins) {
    if (typeof plugin?.name !== 'string' || plugin.name === '') {
      problems.push('an entry has no name');
      continue;
    }
    const problem = await entryProblem(plugin, fetchFn);
    if (problem) problems.push(`${plugin.name}: ${problem}`);
  }
  return problems;
}

// Run the check only as a script, not when the test imports this file.
if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = join(dirname(fileURLToPath(import.meta.url)), '..');
  const marketplace = JSON.parse(await readFile(join(root, '.claude-plugin', 'marketplace.json'), 'utf-8'));
  const problems = await findProblems(marketplace);
  if (problems.length > 0) {
    console.error(`\nMarketplace check failed:\n  ${problems.join('\n  ')}`);
    process.exit(1);
  }
  console.log('\nAll marketplace versions match upstream plugin.json.');
}
