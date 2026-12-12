import { fileURLToPath } from 'node:url';
import { access, cp, mkdir, readFile, writeFile } from 'node:fs/promises';
import { constants } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { resolve } from 'node:path';

export async function createSixthCaseFixture(targetRoot) {
  const root = resolve(targetRoot);
  try {
    await access(root, constants.F_OK);
    throw new Error(`fixture target already exists: ${root}`);
  } catch (error) {
    if (error.code !== 'ENOENT') throw error;
  }
  const repositoryRoot = resolve(fileURLToPath(new URL('../..', import.meta.url)));
  const sourceApp = resolve(repositoryRoot, 'app');
  const appRoot = resolve(root, 'app');
  const caseRoot = resolve(appRoot, 'content/research-cases');
  await mkdir(resolve(appRoot, 'content'), { recursive: true });
  await cp(resolve(sourceApp, 'content/research-cases'), caseRoot, { recursive: true });
  await cp(resolve(sourceApp, 'config'), resolve(appRoot, 'config'), { recursive: true });
  const index = JSON.parse(await readFile(resolve(caseRoot, 'index.json')));
  const source = JSON.parse(await readFile(resolve(caseRoot, index.cases[0].file)));
  const file = 'sixth-fixture.json';
  source.id = 'fixture-sixth-complete-case';
  source.revision = 'v2-fixture-r1';
  source.contentHash = null;
  source.title = '完整合成第六案：双端读取与深链验收';
  source.dek = '这是一份只在隔离目录使用的完整合成案例，用来确认第六案可被 Web 与 Swift 同时读取，并且不会影响原有五案。';
  source.question = '一份完整的新案怎样在写入正式索引前通过同一套双端合同？';
  const withoutFigureAnchors = text => text.replaceAll('Nike', '合成品牌').replace(/\[\s*图\s*\d+\s*\]/g, '合成物料');
  source.sections = source.sections.map(section => ({ ...section, paragraphs: section.paragraphs.map(withoutFigureAnchors) }));
  source.evidenceBoundary = withoutFigureAnchors(source.evidenceBoundary);
  source.visualReferences = [];
  source.webEdition = {
    representativeAsset: '',
    body: '合成第六案先保留完整的来源、章节、渠道与判断边界，再由公开投影只取网页轻阅读所需字段。它没有图片，代表图明确留空。\n\n这份样本只服务于隔离验收。Web 首页应出现六案，详情深链应可直达，Swift CaseRepository.loadCases() 应一次读出六案，原有五案的 ID 与内容保持不变。',
  };
  await writeFile(resolve(caseRoot, file), `${JSON.stringify(source, null, 2)}\n`);
  const desktopRoot = resolve(repositoryRoot, 'desktop');
  const moduleCache = resolve(desktopRoot, '.build/module-cache');
  const [row] = JSON.parse(execFileSync('/usr/bin/swift', ['run', '--disable-sandbox', '--package-path', desktopRoot, 'MKTHOTV2Validator', caseRoot, file], {
    cwd: desktopRoot, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024,
    env: { ...process.env, CLANG_MODULE_CACHE_PATH: moduleCache, SWIFTPM_MODULECACHE_OVERRIDE: moduleCache },
  }));
  source.contentHash = row.hash;
  await writeFile(resolve(caseRoot, file), `${JSON.stringify(source, null, 2)}\n`);
  index.cases.push({ id: source.id, file });
  await writeFile(resolve(caseRoot, 'index.json'), `${JSON.stringify(index, null, 2)}\n`);
  const orderPath = resolve(appRoot, 'config/research-visual-order.v1.json');
  const order = JSON.parse(await readFile(orderPath));
  order.cases[source.id] = [];
  await writeFile(orderPath, `${JSON.stringify(order, null, 2)}\n`);
  return { root, appRoot, caseRoot, id: source.id, file, contentHash: row.hash };
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  if (!process.argv[2]) throw new Error('usage: node site/tools/v2-sixth-case-fixture.mjs TARGET_ROOT');
  console.log(JSON.stringify(await createSixthCaseFixture(process.argv[2]), null, 2));
}
