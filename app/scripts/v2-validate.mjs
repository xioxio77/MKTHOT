import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { lstat, readFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assertNotRetired, loadRetirementRegistry } from './retired-cases.mjs';
import { validateResearchDossier } from '../../site/tools/validate-projection.mjs';

export async function validateV2({ caseArgument, appRoot: appRootInput, contentRoot: contentRootInput, desktopRoot: desktopRootInput } = {}) {
  const appRoot = resolve(appRootInput ?? process.env.MKTHOT_APP_ROOT ?? resolve(dirname(fileURLToPath(import.meta.url)), '..'));
  const contentRoot = resolve(contentRootInput ?? process.env.MKTHOT_CONTENT_DIR ?? resolve(appRoot, 'content'));
  const caseRoot = resolve(contentRoot, 'research-cases');
  const desktopRoot = resolve(desktopRootInput ?? process.env.MKTHOT_DESKTOP_DIR ?? resolve(appRoot, '../desktop'));
  const filePattern = /^[A-Za-z0-9][A-Za-z0-9._-]*\.json$/;
  if (caseArgument && (!filePattern.test(caseArgument) || caseArgument === 'index.json')) throw new Error('invalid --case filename');

  const readJson = async path => {
    const raw = await readFile(path, 'utf8');
    try { return JSON.parse(raw); } catch (error) { throw new Error(`${path}: ${error.message}`); }
  };
  const index = await readJson(resolve(caseRoot, 'index.json'));
  if (!Array.isArray(index?.cases) || !index.cases.length) throw new Error('research-cases/index.json: cases must be a non-empty array');
  const candidate = caseArgument ? await readJson(resolve(caseRoot, caseArgument)) : null;
  const indexedByFile = caseArgument ? index.cases.find(entry => entry.file === caseArgument) : null;
  if (caseArgument && indexedByFile && indexedByFile.id !== candidate.id) throw new Error(`research-cases/${caseArgument}: id differs from index (${indexedByFile.id})`);
  if (caseArgument && !indexedByFile) {
    const idCollision = index.cases.find(entry => entry.id === candidate.id);
    if (idCollision) throw new Error(`research-cases/${caseArgument}: id ${candidate.id} already belongs to ${idCollision.file}`);
  }
  const entries = caseArgument ? [{ file: caseArgument, id: candidate.id }] : index.cases;
  const auditEntries = [...index.cases, ...(caseArgument && !indexedByFile ? entries : [])];
  const seenIDs = new Set();
  const seenFiles = new Set();
  for (const entry of auditEntries) {
    if (!entry || !filePattern.test(entry.file) || entry.file === 'index.json') throw new Error('research-cases/index.json: invalid case filename');
    if (seenIDs.has(entry.id)) throw new Error(`research-cases/index.json: duplicate id ${entry.id}`);
    if (seenFiles.has(entry.file)) throw new Error(`research-cases/index.json: duplicate file ${entry.file}`);
    seenIDs.add(entry.id);
    seenFiles.add(entry.file);
  }
  const dossiersByFile = new Map();
  for (const entry of entries) {
    const fileLabel = `research-cases/${entry.file}`;
    const dossier = validateResearchDossier(await readJson(resolve(caseRoot, entry.file)), fileLabel);
    if (dossier.id !== entry.id) throw new Error(`${fileLabel}: id differs from index (${entry.id})`);
    dossiersByFile.set(entry.file, dossier);
  }
  const visualOrder = await readJson(resolve(appRoot, 'config/research-visual-order.v1.json'));
  if (visualOrder?.schemaVersion !== 'mkthot-research-visual-order-1') throw new Error('config/research-visual-order.v1.json: invalid schemaVersion');
  const rightsByHash = new Map();
  for (const entry of auditEntries) {
    const fileLabel = `research-cases/${entry.file}`;
    const dossier = dossiersByFile.get(entry.file)
      ?? validateResearchDossier(await readJson(resolve(caseRoot, entry.file)), fileLabel);
    const baseline = visualOrder.cases?.[dossier.id];
    if (!Array.isArray(baseline) || new Set(baseline).size !== baseline.length || baseline.length !== dossier.visualReferences.length) throw new Error(`${fileLabel}: visual order baseline is missing, incomplete or contains duplicate asset`);
    for (const [position, reference] of dossier.visualReferences.entries()) {
      if (baseline[position] !== reference.asset) throw new Error(`${fileLabel}: visual order mismatch at figure ${position + 1}`);
      const materialPath = resolve(caseRoot, 'materials', reference.asset);
      const strictLocal = process.env.MKTHOT_STRICT_LOCAL_MEDIA === '1';
      let stat;
      try { stat = await lstat(materialPath); }
      catch (error) {
        if (error.code === 'ENOENT' && reference.displayRights === 'local-study' && !strictLocal) {
          const priorRight = rightsByHash.get(reference.sha256);
          if (priorRight && priorRight !== reference.displayRights) {
            throw new Error(`${fileLabel}: visualReferences[${position}] reuses material bytes with conflicting displayRights (${priorRight} vs ${reference.displayRights})`);
          }
          rightsByHash.set(reference.sha256, reference.displayRights);
          continue;
        }
        throw new Error(`${fileLabel}: visualReferences[${position}].asset ${reference.asset}: ${error.message}`);
      }
      if (stat.isSymbolicLink() || !stat.isFile()) throw new Error(`${fileLabel}: visualReferences[${position}].asset is not a regular file`);
      const actualHash = createHash('sha256').update(await readFile(materialPath)).digest('hex');
      if (actualHash !== reference.sha256) throw new Error(`${fileLabel}: visualReferences[${position}].sha256 mismatch`);
      const priorRight = rightsByHash.get(actualHash);
      if (priorRight && priorRight !== reference.displayRights) {
        throw new Error(`${fileLabel}: visualReferences[${position}] reuses material bytes with conflicting displayRights (${priorRight} vs ${reference.displayRights})`);
      }
      rightsByHash.set(actualHash, reference.displayRights);
    }
  }

  const swiftArguments = ['run', '--disable-sandbox', '--package-path', desktopRoot, 'MKTHOTV2Validator', caseRoot];
  if (caseArgument) swiftArguments.push(caseArgument);
  const moduleCache = resolve(desktopRoot, '.build/module-cache');
  const swiftRows = JSON.parse(execFileSync('/usr/bin/swift', swiftArguments, {
    cwd: desktopRoot, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, CLANG_MODULE_CACHE_PATH: moduleCache, SWIFTPM_MODULECACHE_OVERRIDE: moduleCache },
  }));
  const swiftByFile = new Map(swiftRows.map(row => [row.file, row]));
  const purged = await readJson(resolve(appRoot, 'config/purged-selection-hashes.v1.json'));
  if (!Array.isArray(purged.urlKeySha256) || purged.urlKeySha256.length < 370
    || new Set(purged.urlKeySha256).size !== purged.urlKeySha256.length
    || purged.urlKeySha256.some(hash => !/^[a-f0-9]{64}$/.test(hash))) {
    throw new Error('config/purged-selection-hashes.v1.json: expected 370 unique sha256 hashes');
  }
  const retirementRegistry = await loadRetirementRegistry(appRoot);
  const results = [];
  for (const entry of entries) {
    const fileLabel = `research-cases/${entry.file}`;
    const dossier = dossiersByFile.get(entry.file);
    const swift = swiftByFile.get(entry.file);
    if (!swift || swift.id !== dossier.id) throw new Error(`${fileLabel}: Swift decoder did not return the indexed case`);
    if (dossier.contentHash !== swift.hash) throw new Error(`${fileLabel}: contentHash mismatch, Swift calculated ${swift.hash}`);
    assertNotRetired(retirementRegistry, {
      articleId: dossier.id,
      contentHash: dossier.contentHash,
      sources: [
        ...dossier.sources.map(source => source.url).filter(Boolean),
        ...dossier.visualReferences.flatMap(reference => [reference.url, reference.sourcePageUrl]).filter(Boolean),
      ],
    }, { channel: 'v2-validation' });
    results.push({ file: entry.file, id: dossier.id, contentHash: swift.hash, figures: dossier.visualReferences.length });
  }

  const result = { valid: true, cases: results.length, mode: caseArgument ? 'single' : 'all', results };
  return result;
}

if (resolve(process.argv[1] ?? '') === fileURLToPath(import.meta.url)) {
  try {
    const options = process.argv.slice(2).filter(argument => argument.startsWith('--case='));
    if (options.length > 1) throw new Error('provide at most one --case=<slug>.json');
    const caseArgument = options.length ? options[0].slice('--case='.length) : undefined;
    if (options.length && !caseArgument) throw new Error('--case requires a non-empty .json filename');
    console.log(JSON.stringify(await validateV2({ caseArgument }), null, 2));
  }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
