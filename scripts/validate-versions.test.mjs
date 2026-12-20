// Tests for scripts/validate-versions.mjs. No network: fetch is a fake.
// Run: node --test scripts/validate-versions.test.mjs

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findProblems } from './validate-versions.mjs';

const entry = (over = {}) => ({
  name: 'demo',
  version: '1.2.3',
  source: { source: 'url', url: 'https://github.com/buvis/claude-demo.git' },
  ...over,
});

// Answers each URL with `body` (an upstream manifest, or a raw string) and
// records the URL in `calls`.
const fakeFetch = (body, calls = []) => async (url) => {
  calls.push(url);
  return { ok: true, status: 200, text: async () => (typeof body === 'string' ? body : JSON.stringify(body)) };
};

const check = (plugin, upstream, calls) => findProblems({ plugins: [plugin] }, fakeFetch(upstream, calls));

test('accepts an entry whose name and version match upstream', async () => {
  const calls = [];
  assert.deepEqual(await check(entry(), { name: 'demo', version: '1.2.3' }, calls), []);
  assert.deepEqual(calls, ['https://raw.githubusercontent.com/buvis/claude-demo/master/.claude-plugin/plugin.json']);
});

test('reports a version that differs from upstream', async () => {
  assert.deepEqual(await check(entry(), { name: 'demo', version: '1.2.4' }), ['demo: marketplace 1.2.3 != upstream 1.2.4']);
});

test('rejects a marketplace that lists no plugins', async () => {
  for (const marketplace of [{}, { plugins: [] }]) {
    assert.deepEqual(await findProblems(marketplace, fakeFetch({})), ['marketplace.json lists no plugins']);
  }
});

test('rejects a version that is missing on the two sides', async () => {
  assert.deepEqual(await check(entry({ version: undefined }), { name: 'demo' }), ['demo: no version in the marketplace entry']);
});

test('rejects a version that is missing upstream only', async () => {
  assert.deepEqual(await check(entry(), { name: 'demo' }), ['demo: marketplace 1.2.3 != upstream (missing)']);
});

test('rejects an upstream plugin with a different name', async () => {
  assert.deepEqual(await check(entry(), { name: 'warden', version: '1.2.3' }), ['demo: upstream plugin.json is named warden']);
});

test('rejects an entry that pins a ref, a commit or a subdirectory', async () => {
  for (const [key, value] of [['ref', 'v1'], ['sha', 'a'.repeat(40)], ['path', 'plugins/demo']]) {
    const calls = [];
    const pinned = entry({ source: { source: 'url', url: 'https://github.com/buvis/claude-demo.git', [key]: value } });
    assert.deepEqual(await check(pinned, { name: 'demo', version: '1.2.3' }, calls), [
      `demo: source.${key} is set, but this check reads only the root of master or main`,
    ]);
    assert.deepEqual(calls, [], key);
  }
});

test('rejects a source outside the buvis organization and does not fetch it', async () => {
  const urls = [
    'https://github.com/someone-else/claude-demo.git',
    'https://github.com/buvis-fork/claude-demo.git',
    'https://github.com.example.invalid/buvis/claude-demo.git',
    'http://github.com/buvis/claude-demo.git',
    'https://github.com/buvis/../someone-else/claude-demo.git',
    'https://github.com/buvis/x/../../someone-else/claude-demo.git',
    'https://github.com/buvis/claude-demo.git?x=1',
    'https://github.com/buvis/.git',
    'https://githubxcom/buvis/claude-demo.git',
    'http://127.0.0.1:8080/internal?x=https://github.com/buvis/claude-demo.git',
    undefined,
  ];
  for (const url of urls) {
    const calls = [];
    const problems = await check(entry({ source: { source: 'url', url } }), { name: 'demo', version: '1.2.3' }, calls);
    assert.deepEqual(problems, ['demo: source.url must be https://github.com/buvis/<repo> or <repo>.git'], String(url));
    assert.deepEqual(calls, [], String(url));
  }
});

test('rejects a source of another type and does not fetch it', async () => {
  // Such an entry installs from its own fields, not from the url that the check reads.
  const url = 'https://github.com/buvis/claude-demo.git';
  const sources = [
    { source: 'github', repo: 'someone-else/claude-demo', url },
    { source: 'npm', package: 'claude-demo', url },
    { url },
    undefined,
  ];
  for (const source of sources) {
    const calls = [];
    const problems = await check(entry({ source }), { name: 'demo', version: '1.2.3' }, calls);
    assert.deepEqual(problems, ['demo: source.source must be "url"'], JSON.stringify(source));
    assert.deepEqual(calls, [], JSON.stringify(source));
  }
});

test('never repeats a response body in a problem line', async () => {
  const problems = await check(entry(), 'INTERNAL-MARKER-7f3 admin page');
  assert.deepEqual(problems, [
    'demo: invalid JSON at https://raw.githubusercontent.com/buvis/claude-demo/master/.claude-plugin/plugin.json',
  ]);
});

test('never repeats an upstream field that is not a plain value', async (t) => {
  // The status line goes to the log, not to the problem list: watch the two.
  const log = t.mock.method(console, 'log', () => {});
  const forged = '9.9.9\nok    demo             marketplace=1.2.3 upstream=1.2.3';
  assert.deepEqual(await check(entry(), { name: 'demo', version: forged }), [
    'demo: marketplace 1.2.3 != upstream (not a plain value)',
  ]);
  assert.deepEqual(await check(entry(), { name: { marker: 'INTERNAL-MARKER-7f3' }, version: '1.2.3' }), [
    'demo: upstream plugin.json is named (not a plain value)',
  ]);
  assert.deepEqual(
    log.mock.calls.map((call) => call.arguments),
    [[`DRIFT ${'demo'.padEnd(16)} marketplace=1.2.3 upstream=(not a plain value)`]],
  );
});

test('reports each bad entry, not only the first', async () => {
  const marketplace = { plugins: [entry({ version: '' }), { version: '1.2.3' }, entry({ name: 'other' })] };
  assert.deepEqual(await findProblems(marketplace, fakeFetch({ name: 'demo', version: '1.2.3' })), [
    'demo: no version in the marketplace entry',
    'an entry has no name',
    'other: upstream plugin.json is named demo',
  ]);
});

test('reads main when master has no plugin.json, and stops on another HTTP status', async () => {
  const base = 'https://raw.githubusercontent.com/buvis/claude-demo';
  const calls = [];
  const onMain = async (url) => {
    calls.push(url);
    const found = url.startsWith(`${base}/main/`);
    return { ok: found, status: found ? 200 : 404, text: async () => JSON.stringify({ name: 'demo', version: '1.2.3' }) };
  };
  assert.deepEqual(await findProblems({ plugins: [entry()] }, onMain), []);
  assert.deepEqual(calls, [`${base}/master/.claude-plugin/plugin.json`, `${base}/main/.claude-plugin/plugin.json`]);

  const broken = async () => ({ ok: false, status: 500, text: async () => 'INTERNAL-MARKER-7f3' });
  assert.deepEqual(await findProblems({ plugins: [entry()] }, broken), [
    `demo: HTTP 500 fetching ${base}/master/.claude-plugin/plugin.json`,
  ]);
});

test('exits 1 as a script when the marketplace has a problem', () => {
  const root = mkdtempSync(join(tmpdir(), 'validate-versions-'));
  try {
    mkdirSync(join(root, 'scripts'));
    mkdirSync(join(root, '.claude-plugin'));
    cpSync(fileURLToPath(new URL('./validate-versions.mjs', import.meta.url)), join(root, 'scripts', 'validate-versions.mjs'));
    writeFileSync(join(root, '.claude-plugin', 'marketplace.json'), JSON.stringify({ plugins: [] }));
    const run = spawnSync(process.execPath, [join(root, 'scripts', 'validate-versions.mjs')], { encoding: 'utf-8' });
    assert.equal(run.status, 1);
    assert.match(run.stderr, /Marketplace check failed:\n {2}marketplace\.json lists no plugins/);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});
