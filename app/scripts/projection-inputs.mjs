import {readFile} from 'node:fs/promises';
import {constants} from 'node:fs';
import {resolve, dirname} from 'node:path';
import {createHash} from 'node:crypto';
const hash = value => createHash('sha256').update(value).digest('hex');
// The projector also supports legacy inputs with no V2 index. Once an index exists,
// its ordered membership and each registered file are required inputs.
export async function researchCaseHashes(root) {
  const dir = resolve(root, 'content/research-cases');
  const read = name => readFile(resolve(dir, name), {flag: constants.O_RDONLY | constants.O_NOFOLLOW});
  let indexBytes;
  try { indexBytes = await read('index.json'); }
  catch (error) { if (error.code === 'ENOENT') return []; throw error; }
  const index = JSON.parse(indexBytes);
  if (!Array.isArray(index?.cases)) throw new Error('research-cases/index.json requires a cases array');
  const rows = [['research-cases/index.json', hash(indexBytes)]];
  for (const entry of index.cases) {
    const file = entry?.file;
    if (typeof file !== 'string' || /[\\/]/.test(file) || file === 'index.json' || !file.endsWith('.json')) {
      throw new Error('invalid research case filename in index.json');
    }
    const caseBytes = await read(file);
    rows.push([`research-cases/${file}`, hash(caseBytes)]);
    const dossier = JSON.parse(caseBytes);
    for (const reference of dossier.visualReferences ?? []) {
      const asset = reference?.asset;
      if (typeof asset !== 'string' || /[\\/]/.test(asset) || !/^[A-Za-z0-9][A-Za-z0-9._-]*\.(?:png|jpe?g|webp)$/i.test(asset)) {
        throw new Error(`invalid research material filename in ${file}`);
      }
      const strictLocal = process.env.MKTHOT_STRICT_LOCAL_MEDIA === '1';
      try {
        rows.push([`research-cases/materials/${asset}`, hash(await read(`materials/${asset}`))]);
      } catch (error) {
        if (error.code === 'ENOENT' && reference?.displayRights === 'local-study' && !strictLocal && /^[a-f0-9]{64}$/.test(reference?.sha256 ?? '')) {
          rows.push([`research-cases/materials/${asset}`, reference.sha256]);
        } else {
          throw error;
        }
      }
    }
  }
  return rows;
}

export async function v2ContentFingerprint(root) {
  const rows = await researchCaseHashes(root);
  if (!rows.length) throw new Error('V2 standalone mode requires content/research-cases/index.json');
  for (const [label, path] of [
    ['research-visual-order', resolve(root, 'config/research-visual-order.v1.json')],
    ['purged-selection-hashes', resolve(root, 'config/purged-selection-hashes.v1.json')],
  ]) rows.push([label, hash(await readFile(path))]);
  return hash(JSON.stringify(rows));
}

export async function projectorFingerprint(root, projectorPath) {
  const main = hash(await readFile(projectorPath)); const rows = [['projector',main]];
  for (const [label,path] of [
    ['digest-contract',resolve(dirname(projectorPath),'digest-contract.mjs')],
    ['digest-issues',resolve(root,'content/digest-issues.v1.json')],
    ['canonical-url',resolve(root,'scripts/consume-daily.mjs')],
    ['identity',resolve(dirname(projectorPath),'article-identity.mjs')],
    ['research-contract',resolve(dirname(projectorPath),'research-contract.mjs')],
    ['projection-validator',resolve(dirname(projectorPath),'validate-projection.mjs')],
    ['deep-reading-contract',resolve(dirname(projectorPath),'deep-reading-contract.mjs')],
    ['learning-model',resolve(root,'config/learning-model.v1.json')],
    ['research-visual-order',resolve(root,'config/research-visual-order.v1.json')],
    ['relations',resolve(root,'content/content-relations.v1.json')],
    ['reading-guide',resolve(root,'content/home-curation.v1.json')],
    ['publication-edition',resolve(root,'scripts/publication-edition.mjs')],
    ['item-insights-contract',resolve(root,'server/item-insights.mjs')],
  ]) {
    try { rows.push([label,hash(await readFile(path))]); }
    catch(error) { if(error.code!=='ENOENT') throw error; }
  }
  rows.push(...await researchCaseHashes(root));
  return rows.length===1 ? main : hash(JSON.stringify(rows));
}
