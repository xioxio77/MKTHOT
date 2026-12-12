import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { cp, mkdtemp, readFile, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
function swiftCompatibleJSON(value) {
  const normalize = (input, key = '') => {
    if (input === null || input === undefined || key === 'contentHash') return undefined;
    if (Array.isArray(input)) return input.map(item => normalize(item)).filter(item => item !== undefined);
    if (typeof input !== 'object') return input;
    return Object.fromEntries(Object.keys(input).sort().flatMap(childKey => {
      const child = normalize(input[childKey], childKey);
      return child === undefined ? [] : [[childKey, child]];
    }));
  };
  return JSON.stringify(normalize(value));
}

test('JS cross-check matches Swift canonical bytes for five cases and optional/null/Chinese/slash boundaries', async t => {
  const appRoot = resolve(fileURLToPath(new URL('..', import.meta.url)));
  const desktopRoot = resolve(appRoot, '../desktop');
  const sourceRoot = resolve(appRoot, 'content/research-cases');
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-v2-hash-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const index = JSON.parse(await readFile(join(sourceRoot, 'index.json')));
  for (const entry of index.cases) await cp(join(sourceRoot, entry.file), join(dir, entry.file));
  const edge = JSON.parse(await readFile(join(sourceRoot, index.cases[0].file)));
  edge.id = 'fixture-null-chinese-slash';
  edge.contentHash = null;
  edge.revision = null;
  delete edge.evidenceBoundary;
  edge.dek = '中文与斜杠 https://example.com/a/b 会按 Swift JSONEncoder 原字节编码。';
  edge.webEdition.body += '\n\n边界样本保留中文、/slash/ 与可选键缺省。';
  await writeFile(join(dir, 'edge.json'), JSON.stringify(edge));
  index.cases.push({ id: edge.id, file: 'edge.json' });
  await writeFile(join(dir, 'index.json'), JSON.stringify(index));
  const moduleCache = resolve(desktopRoot, '.build/module-cache');
  const stdout = execFileSync('/usr/bin/swift', ['run', '--disable-sandbox', '--package-path', desktopRoot, 'MKTHOTV2Validator', dir, '--include-canonical'], {
    cwd: desktopRoot, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, CLANG_MODULE_CACHE_PATH: moduleCache, SWIFTPM_MODULECACHE_OVERRIDE: moduleCache },
  });
  const rows = JSON.parse(stdout);
  assert.equal(rows.length, index.cases.length);
  for (const row of rows) {
    const source = JSON.parse(await readFile(join(dir, row.file)));
    const js = swiftCompatibleJSON(source);
    const bytes = Buffer.from(js, 'utf8');
    assert.deepEqual(bytes, Buffer.from(row.canonicalJSON, 'utf8'), `${row.file} canonical bytes differ`);
    assert.equal(createHash('sha256').update(bytes).digest('hex'), row.hash, row.file);
  }
});

test('--case rejects collisions, index mismatch and symlink escape without changing the formal index', async t => {
  const repositoryRoot = resolve(fileURLToPath(new URL('../..', import.meta.url)));
  const sourceApp = resolve(repositoryRoot, 'app');
  const desktopRoot = resolve(repositoryRoot, 'desktop');
  const dir = await mkdtemp(join(tmpdir(), 'mkthot-v2-case-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const appRoot = join(dir, 'app');
  const caseRoot = join(appRoot, 'content/research-cases');
  await cp(resolve(sourceApp, 'content/research-cases'), caseRoot, { recursive: true });
  await cp(resolve(sourceApp, 'config'), join(appRoot, 'config'), { recursive: true });
  const originalIndex = await readFile(join(caseRoot, 'index.json'), 'utf8');
  const index = JSON.parse(originalIndex);
  const nike = JSON.parse(await readFile(join(caseRoot, index.cases[0].file)));
  const run = file => execFileSync(process.execPath, [fileURLToPath(new URL('./v2-validate.mjs', import.meta.url)), `--case=${file}`], {
    encoding: 'utf8', stdio: 'pipe',
    env: { ...process.env, MKTHOT_APP_ROOT: appRoot, MKTHOT_CONTENT_DIR: join(appRoot, 'content'), MKTHOT_DESKTOP_DIR: desktopRoot },
  });

  assert.throws(() => run(''), /--case requires a non-empty/);

  await writeFile(join(caseRoot, 'collision.json'), JSON.stringify(nike));
  assert.throws(() => run('collision.json'), /id .* already belongs to nike\.json/);

  const mismatch = { ...nike, id: 'fixture-index-mismatch' };
  await writeFile(join(caseRoot, 'nike.json'), JSON.stringify(mismatch));
  assert.throws(() => run('nike.json'), /nike\.json: id differs from index/);
  await writeFile(join(caseRoot, 'nike.json'), JSON.stringify(nike));

  const orderPath = join(appRoot, 'config/research-visual-order.v1.json');
  const order = JSON.parse(await readFile(orderPath));
  const outside = join(dir, 'outside.json');
  const escaped = { ...nike, id: 'fixture-symlink-escape' };
  await writeFile(outside, JSON.stringify(escaped));
  await symlink(outside, join(caseRoot, 'escape.json'));
  order.cases[escaped.id] = escaped.visualReferences.map(reference => reference.asset);
  await writeFile(orderPath, JSON.stringify(order));
  assert.throws(() => run('escape.json'), /unsafeFileName|unsafe file/i);

  const rightsConflict = structuredClone(nike);
  rightsConflict.id = 'fixture-rights-conflict';
  rightsConflict.visualReferences = rightsConflict.visualReferences.map(reference => ({ ...reference, displayRights: 'local-study' }));
  await writeFile(join(caseRoot, 'rights-conflict.json'), JSON.stringify(rightsConflict));
  order.cases[rightsConflict.id] = rightsConflict.visualReferences.map(reference => reference.asset);
  await writeFile(orderPath, JSON.stringify(order));
  assert.throws(() => run('rights-conflict.json'), /conflicting displayRights/);

  const duplicate = structuredClone(nike);
  duplicate.id = 'fixture-duplicate-asset';
  duplicate.visualReferences = [duplicate.visualReferences[0], { ...duplicate.visualReferences[0], label: '重复图' }];
  await writeFile(join(caseRoot, 'duplicate.json'), JSON.stringify(duplicate));
  order.cases[duplicate.id] = duplicate.visualReferences.map(reference => reference.asset);
  await writeFile(orderPath, JSON.stringify(order));
  assert.throws(() => run('duplicate.json'), /duplicate asset/);
  assert.equal(await readFile(join(caseRoot, 'index.json'), 'utf8'), originalIndex);
});
