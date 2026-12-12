import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { auditRepositoryPolicy } from './repository-policy.mjs';

const repositoryRoot = fileURLToPath(new URL('../..', import.meta.url));

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'mkthot-policy-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  for (const path of [
    'app/config',
    'app/var/workbench-private',
    'app/var/personal-recovery',
    'app/var/daily-consumption',
    'app/var/discovery-ledger',
    'docs/workstation-preview/.local',
    '.agents/skills/mkthot-case-research',
    '.agents/skills/mkthot-issue-run',
    '.agents/skills/swiftui-pro',
    'site/public',
    'site/dist',
  ]) await mkdir(join(root, path), { recursive: true });
  await writeFile(join(root, 'app/config/daily-consumer.v1.json'), '{"mode":"v2-standalone"}');
  await writeFile(join(root, '.agents/skills/mkthot-case-research/SKILL.md'), '# case');
  await writeFile(join(root, '.agents/skills/mkthot-issue-run/SKILL.md'), '# issue');
  await writeFile(join(root, '.agents/skills/swiftui-pro/SKILL.md'), '# swift');
  await writeFile(join(root, '.gitignore'), [
    'app/var/workbench-private/',
    'app/var/personal-recovery/',
    'app/var/daily-consumption/',
    'app/var/discovery-ledger/',
    'docs/workstation-preview/.local/',
    'site/dist/',
    '',
  ].join('\n'));
  execFileSync('git', ['init', '--quiet'], { cwd: root });
  return root;
}

test('the current repository satisfies the executable policy', async () => {
  assert.deepEqual(await auditRepositoryPolicy(repositoryRoot), []);
});

test('a complete isolated repository fixture passes', async t => {
  assert.deepEqual(await auditRepositoryPolicy(await fixture(t)), []);
});

test('a missing daily-consumption ignore rule fails closed', async t => {
  const root = await fixture(t);
  await writeFile(join(root, '.gitignore'), [
    'app/var/workbench-private/',
    'app/var/personal-recovery/',
    'app/var/discovery-ledger/',
    'docs/workstation-preview/.local/',
    'site/dist/',
    '',
  ].join('\n'));
  assert.ok((await auditRepositoryPolicy(root)).some(error => error.includes('app/var/daily-consumption is not covered')));
});

test('an ignored private file that was force-tracked still fails', async t => {
  const root = await fixture(t);
  const leak = join(root, 'app/var/daily-consumption/private.json');
  await writeFile(leak, '{}');
  execFileSync('git', ['add', '--force', 'app/var/daily-consumption/private.json'], { cwd: root });
  assert.ok((await auditRepositoryPolicy(root)).some(error => error.includes('app/var/daily-consumption contains tracked files')));
});

test('an untracked private path under public or dist fails', async t => {
  const root = await fixture(t);
  for (const path of ['site/public/personal-recovery/leak.json', 'site/dist/daily-consumption/leak.json']) {
    await mkdir(resolve(root, path, '..'), { recursive: true });
    await writeFile(resolve(root, path), '{}');
  }
  const errors = await auditRepositoryPolicy(root);
  assert.ok(errors.some(error => error.includes('site/public/personal-recovery/leak.json')));
  assert.ok(errors.some(error => error.includes('site/dist/daily-consumption/leak.json')));
});
