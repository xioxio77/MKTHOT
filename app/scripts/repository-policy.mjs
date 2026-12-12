import { readdir, readFile, stat } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { resolve, relative } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const protectedPaths = [
  'app/var/workbench-private',
  'app/var/personal-recovery',
  'app/var/daily-consumption',
  'app/var/discovery-ledger',
  'docs/workstation-preview/.local',
];

const publicRoots = ['site/public', 'site/dist'];
const privateSegment = /(?:^|\/)(?:workbench-private|personal-recovery|daily-consumption|discovery-ledger|private-case-visuals|\.local)(?:\/|$)/;

function git(root, args) {
  return spawnSync('git', args, { cwd: root, encoding: 'utf8' });
}

async function directoryNames(path) {
  return (await readdir(path, { withFileTypes: true }))
    .filter(entry => entry.isDirectory())
    .map(entry => entry.name)
    .sort();
}

async function walk(path, root, result = []) {
  let entries;
  try {
    entries = await readdir(path, { withFileTypes: true });
  } catch (error) {
    if (error.code === 'ENOENT') return result;
    throw error;
  }
  for (const entry of entries) {
    const child = resolve(path, entry.name);
    result.push(relative(root, child).replaceAll('\\', '/'));
    if (entry.isDirectory()) await walk(child, root, result);
  }
  return result;
}

export async function auditRepositoryPolicy(repositoryRoot) {
  const root = resolve(repositoryRoot);
  const violations = [];
  const config = JSON.parse(await readFile(resolve(root, 'app/config/daily-consumer.v1.json'), 'utf8'));
  if (config.mode !== 'v2-standalone') violations.push('daily-consumer mode must be v2-standalone');
  if (Object.hasOwn(config, 'producerRoot')) violations.push('daily-consumer must not bind a producerRoot');

  const skillsRoot = resolve(root, '.agents/skills');
  const skills = await directoryNames(skillsRoot);
  const expectedSkills = ['mkthot-case-research', 'mkthot-issue-run', 'swiftui-pro'];
  if (JSON.stringify(skills) !== JSON.stringify(expectedSkills)) {
    violations.push('active skill directories must be ' + expectedSkills.join(', ') + '; got ' + skills.join(', '));
  }
  for (const skill of skills) {
    try {
      if (!(await stat(resolve(skillsRoot, skill, 'SKILL.md'))).isFile()) violations.push(skill + '/SKILL.md is not a file');
    } catch {
      violations.push(skill + '/SKILL.md is missing');
    }
  }

  for (const path of protectedPaths) {
    if (git(root, ['check-ignore', '--no-index', '--quiet', path]).status !== 0) {
      violations.push(path + ' is not covered by .gitignore');
    }
    const tracked = git(root, ['ls-files', '--', path]);
    if (tracked.status !== 0) violations.push('cannot inspect tracked files under ' + path);
    else if (tracked.stdout.trim()) violations.push(path + ' contains tracked files');
  }

  for (const publicRoot of publicRoots) {
    for (const path of await walk(resolve(root, publicRoot), root)) {
      if (privateSegment.test(path)) violations.push(path + ' places private state under ' + publicRoot);
    }
  }
  return violations;
}

async function main() {
  const repositoryRoot = fileURLToPath(new URL('../..', import.meta.url));
  const violations = await auditRepositoryPolicy(repositoryRoot);
  if (violations.length) throw new Error('repository policy failed:\n- ' + violations.join('\n- '));
  console.log('repository policy passed');
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  await main();
}
