// Tests for scripts/validate-versions.mjs. No network: fetch is a fake.
// Run: node --test scripts/validate-versions.test.mjs

import { test } from 'node:test';
import assert from 'node:assert/strict';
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
  assert.deepEqual(await check(entry(), { name: 'demo' }), ['demo: marketplace 1.2.3 != upstream undefined']);
});

test('rejects an upstream plugin with a different name', async () => {
  assert.deepEqual(await check(entry(), { name: 'warden', version: '1.2.3' }), ['demo: upstream plugin.json is named "warden"']);
});

test('rejects an entry that sets source.ref', async () => {
  const calls = [];
  const pinned = entry({ source: { source: 'url', url: 'https://github.com/buvis/claude-demo.git', ref: 'v1' } });
  assert.deepEqual(await check(pinned, { name: 'demo', version: '1.2.3' }, calls), [
    'demo: source.ref is set, but this check reads only master or main',
  ]);
  assert.deepEqual(calls, []);
});

test('rejects a source outside the buvis organization and does not fetch it', async () => {
  const urls = [
    'https://github.com/someone-else/claude-demo.git',
    'https://github.com/buvis-fork/claude-demo.git',
    'https://github.com.example.invalid/buvis/claude-demo.git',
    'http://github.com/buvis/claude-demo.git',
    'https://github.com/buvis/../someone-else/claude-demo.git',
    'http://127.0.0.1:8080/internal?x=https://github.com/buvis/claude-demo.git',
    undefined,
  ];
  for (const url of urls) {
    const calls = [];
    const problems = await check(entry({ source: { source: 'url', url } }), { name: 'demo', version: '1.2.3' }, calls);
    assert.deepEqual(problems, ['demo: source.url must be https://github.com/buvis/<repo>.git'], String(url));
    assert.deepEqual(calls, [], String(url));
  }
});

test('never repeats a response body in a problem line', async () => {
  const problems = await check(entry(), 'INTERNAL-MARKER-7f3 admin page');
  assert.deepEqual(problems, [
    'demo: invalid JSON at https://raw.githubusercontent.com/buvis/claude-demo/master/.claude-plugin/plugin.json',
  ]);
});
