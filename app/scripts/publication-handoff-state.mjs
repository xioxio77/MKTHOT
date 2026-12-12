import { createHash } from 'node:crypto';
import { readFile, writeFile, rename, mkdir, readdir, lstat, open, unlink } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { hostname } from 'node:os';

export const sha = value => createHash('sha256').update(value).digest('hex');
export const stateDirectory = root => resolve(root, 'var/daily-consumption');
export const handoffPath = root => join(stateDirectory(root), 'handoff.json');
export async function readHandoff(root) {
  try { return JSON.parse(await readFile(handoffPath(root), 'utf8')); }
  catch (error) { if (error.code === 'ENOENT') return null; throw error; }
}
export async function saveHandoff(root, value) {
  await mkdir(stateDirectory(root), { recursive: true });
  const temporary = `${handoffPath(root)}.${process.pid}.tmp`;
  await writeFile(temporary, `${JSON.stringify(value, null, 2)}\n`, { mode: 0o600 });
  await rename(temporary, handoffPath(root));
}
export async function assertNotClaimed(root) {
  const signal = await readHandoff(root);
  if (signal?.status === 'claimed') throw new Error('An external publisher owns a claimed publication; reconcile its saved actionId before editing or consuming');
}
export async function withConsumerLock(root, fn) {
  await mkdir(stateDirectory(root), { recursive: true });
  const file = join(stateDirectory(root), 'consumer.lock');
  const lock = await open(file, 'wx');
  try {
    await lock.writeFile(JSON.stringify({ pid: process.pid, host: hostname(), startedAt: new Date().toISOString(), operation: 'publication-handoff' }));
    return await fn();
  } finally { await lock.close(); await unlink(file); }
}
export async function artifactFingerprint(directory) {
  const rows = [];
  async function walk(relative = '') {
    const names = (await readdir(join(directory, relative))).sort();
    for (const name of names) {
      const item = join(relative, name); const full = join(directory, item); const stat = await lstat(full);
      if (stat.isSymbolicLink()) throw new Error('publish artifact must not contain symlinks');
      if (stat.isDirectory()) await walk(item);
      else if (stat.isFile()) rows.push([item, sha(await readFile(full))]);
      else throw new Error('unsupported publish artifact entry');
    }
  }
  await walk();
  if (!rows.some(([name]) => name === 'index.html')) throw new Error('publish artifact index.html is missing');
  return sha(JSON.stringify(rows));
}
