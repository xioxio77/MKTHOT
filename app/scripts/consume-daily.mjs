import { projectorFingerprint, v2ContentFingerprint } from './projection-inputs.mjs';
import { assertNotClaimed } from './publication-handoff-state.mjs';
import { createEditorialAdmission, stampEditorialAdmission } from './editorial-admission.mjs';
import { checkRetiredCandidate, loadRetirementRegistry, retirementStats } from './retired-cases.mjs';
import { normalizeCanonicalUrl, urlKey as sharedUrlKey } from './url-normalization.mjs';
import { articleIdentity } from '../../site/tools/article-identity.mjs';
import { createHash } from 'node:crypto';
import { hostname } from 'node:os';
import { readFile, writeFile, rename, mkdir, readdir, open, unlink } from 'node:fs/promises';
import { resolve, dirname } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { collectionWindow } from './collection-schedule.mjs';
import { inspectCollectionWindow } from './collection-window.mjs';
import { execFileSync } from 'node:child_process';

const appRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const json = (value) => `${JSON.stringify(value, null, 2)}\n`;
const hash = (value) => createHash('sha256').update(value).digest('hex');
const readJson = async (file) => JSON.parse(await readFile(file, 'utf8'));
const optionalJson = async (file, fallback) => { try { return await readJson(file); } catch (e) { if (e.code === 'ENOENT') return fallback; throw e; } };
const atomic = async (file, value) => { const temp = `${file}.${process.pid}.tmp`; await writeFile(temp, json(value)); await rename(temp, file); };

export { normalizeCanonicalUrl };
export function urlKey(value) {
  try { return sharedUrlKey(value); }
  catch { throw new Error('non HTTP canonical URL'); }
}
export function knownUrls(documents) {
  const keys = new Set();
  for (const d of documents) for (const item of d.insights ?? d.cases ?? d.items ?? []) {
    for (const url of [item.url, item.canonicalUrl, ...(item.equivalentUrls ?? []), ...(item.sources ?? item.sourceRelationships ?? []).map(s => s.url)].filter(Boolean)) keys.add(urlKey(url));
  }
  return keys;
}
export function prepareImport(document, run, keys, sourceConfig, now, admission = null, purgedHashes = new Set(), retirementRegistry = null) {
  const next = structuredClone(document); const added = []; const skipped = [];
  if (run.status === 'BLOCKED') throw new Error(`${run.targetDay}: producer BLOCKED`);
  if (run.decisions.selected.length && !['runner','model'].every(key => typeof run.discovery?.[key] === 'string' && run.discovery[key].trim().length > 0)) {
    throw new Error(`${run.targetDay}: producer execution identity is missing`);
  }
  for (const item of run.decisions.selected) {
    if (item.intent !== undefined) throw new Error('versioned source updates must use editorial-selected-2 routing, not a legacy daily selected item');
    const key = urlKey(item.canonicalUrl);
    const derivedId = articleIdentity('item-insights.v1.json', {url:item.canonicalUrl});
    const retired = retirementRegistry
      ? checkRetiredCandidate(retirementRegistry, {
          articleId: derivedId,
          canonicalUrl: item.canonicalUrl,
          sources: item.sources,
          producerContentHash: item.contentHash,
        }, { channel: 'daily' }).blocked
      : purgedHashes.has(hash(key));
    if (keys.has(key) || retired) { skipped.push(item.canonicalUrl); continue; }
    const source = item.sourceId ?? sourceConfig.sources.find(s => s.allowedHosts.includes(new URL(item.canonicalUrl).hostname))?.sourceId;
    if (!source) throw new Error(`unknown source: ${item.canonicalUrl}`);
    const articleId = derivedId;
    const admissionReceipt = admission?.authorize({ intent:'new', articleId, canonicalUrl:item.canonicalUrl,
      producerContentHash:item.contentHash });
    const record = { articleId, url:item.canonicalUrl, source, title:item.title, displayTitle:item.displayTitle ?? item.title,
      valueType:item.valueType, themes:item.themes, category:item.category, tag:item.category,
      body:item.body, value:item.value, boundary:item.boundary,
      originalText:[...new Set(item.sources.flatMap(s => s.excerpts ?? []))], fetched:true,
      sourcePublishedAt:item.publishedAt, collectedAt:now, collectionRunId:`mkthot-daily-${run.targetDay}`,
      interpretedAt:run.discovery?.execution?.finishedAt ?? now,
      interpreter:`${run.discovery.runner}-${run.discovery.model}`, revision:item.revision,
      ...(run.discovery.execution ? {producerExecution:structuredClone(run.discovery.execution)} : {}),
      reviewSources:item.sources,
      reviewDisposition:{status:'ready',reviewedAt:now,basis:`validated-daily-run-${run.targetDay}`,reason:'生产者完成来源研究与成稿复核，消费者校验并按 canonical URL 去重。'},
      producerContentHash:item.contentHash, qualityTier:'source-reviewed',
      ...(admissionReceipt ? {admissionReceipt} : {}),
      ...(item.reviewDetailSections ? {reviewDetailSections:structuredClone(item.reviewDetailSections)} : {}),
      ...(item.learning ? {learning:structuredClone(item.learning)} : {}),
      ...(item.visualReferences ? {visualReferences:structuredClone(item.visualReferences)} : {}),
    };
    next.insights.push(stampEditorialAdmission(record,admissionReceipt)); keys.add(key); added.push(item.canonicalUrl);
  }
  if (added.length) {
    const references = next.schemaVersion === 'mkthot-item-insights-1.2.0'
      ? {articleIds:next.insights.filter(item=>added.includes(item.url)).map(item=>item.articleId)} : {urls:added};
    const batch = next.batches.find(b => b.asOf === run.targetDay);
    if (batch) {
      if(references.articleIds) {batch.articleIds.push(...references.articleIds);if(batch.urls)batch.urls.push(...added);}
      else batch.urls.push(...added);
    }
    else next.batches.push({id:`daily-${run.targetDay}`,asOf:run.targetDay,label:`每日采集 · ${run.targetDay}`,note:`经过来源与成稿复核的日更内容；来源覆盖为 ${run.status}，不代表全部到期来源均完整。`,...references});
    next.batches.sort((a,b) => a.asOf.localeCompare(b.asOf)); next.defaultBatchId=next.batches.at(-1).id;
    next.generatedAt=now;
  }
  return {document:next,added,skipped};
}


export function targetDayStatus(runDays, nowValue=new Date().toISOString(), maxDelayHours=4, schedule) {
  if (schedule) return collectionWindow(nowValue, schedule, runDays, maxDelayHours);
  // Legacy fixtures/configurations keep the pre-cutover daily contract.
  const now = new Date(nowValue);
  if (!Number.isFinite(now.getTime())) throw new Error('invalid now');
  const local = new Date(now.getTime() + 8*3600000);
  const localDay = local.toISOString().slice(0,10);
  const targetDay = new Date(Date.parse(localDay+'T00:00:00Z')-86400000).toISOString().slice(0,10);
  const dueAt = Date.parse(localDay+'T08:00:00+08:00');
  const missingTargetRun = !runDays.includes(targetDay);
  const delayHours = Math.max(0,(now.getTime()-dueAt)/3600000);
  return { targetDay, missingTargetRun, targetRunStatus: !missingTargetRun?'present':now.getTime()<dueAt?'not-due':delayHours>=maxDelayHours?'overdue':'missing', delayHours: missingTargetRun?Number(delayHours.toFixed(2)):0 };
}

async function defaultV2Preflight(root) {
  const { validateV2 } = await import('./v2-validate.mjs');
  return validateV2({appRoot:root, contentRoot:resolve(root, 'content'), desktopRoot:resolve(root, '../desktop')});
}

async function syncV2({root, configuration, state, statePath, projectionPath, projectorPath, validatorPath, project, apply, now, v2Preflight}) {
  const projectorHash = await projectorFingerprint(root, projectorPath);
  const sourceHashes = [await v2ContentFingerprint(root)];
  let actualProjectionHash;
  try { actualProjectionHash = hash(await readFile(projectionPath)); }
  catch (error) { if (error.code !== 'ENOENT') throw error; }
  const projectionStatus = JSON.stringify(state.sourceHashes) === JSON.stringify(sourceHashes)
    && state.projectorHash === projectorHash && state.projectionHash === actualProjectionHash
    ? 'local-synced' : 'needs-sync';
  const report = { mode: apply ? 'apply' : 'read-only', contentMode: 'v2-standalone', runs: [], pending: 0,
    added: 0, projectionStatus, publication: state.publication ?? {status:'awaiting-preparation'} };
  if (!apply) return report;
  try {
    await (v2Preflight ?? defaultV2Preflight)(root);
    if (projectionStatus === 'local-synced') {
      if (sourceHashes[0] !== await v2ContentFingerprint(root)) throw new Error('V2 inputs changed during sync; rerun after the writer finishes');
      return {...report, status:'unchanged'};
    }
    if (project) await project();
    else {
      const env = {...process.env, MKTHOT_APP_ROOT:root, MKTHOT_CONTENT_DIR:resolve(root, 'content'),
        MKTHOT_DESKTOP_DIR:resolve(root, '../desktop'), MKTHOT_PROJECTION_FILE:projectionPath,
        MKTHOT_PUBLIC_IMAGES_DIR:resolve(root, configuration.site?.siteDirectory ?? '../site', 'public/images'),
        MKTHOT_CONSUMER_CONFIG:resolve(root, 'config/daily-consumer.v1.json')};
      execFileSync(process.execPath, [projectorPath], {stdio:'pipe', env});
      execFileSync(process.execPath, [validatorPath, projectionPath], {stdio:'pipe', env});
    }
    const finalProjectorHash = await projectorFingerprint(root, projectorPath);
    const finalSourceHashes = [await v2ContentFingerprint(root)];
    if (finalProjectorHash !== projectorHash || JSON.stringify(finalSourceHashes) !== JSON.stringify(sourceHashes)) {
      throw new Error('V2 inputs changed during sync; rerun after the writer finishes');
    }
    state.sourceHashes = sourceHashes;
    state.projectorHash = projectorHash;
    state.projectionHash = hash(await readFile(projectionPath));
    state.scheduleHash = null;
    state.updatedAt = now;
    state.lastError = null;
    state.publication = {status:'awaiting-preparation', previous:state.publication?.status === 'published'
      ? state.publication : state.publication?.previous ?? null};
    await atomic(statePath, state);
    return {...report, status:'local-synced', projectionStatus:'local-synced', publication:state.publication};
  } catch (error) {
    state.lastError = error.message;
    state.updatedAt = now;
    await atomic(statePath, state);
    throw error;
  }
}

export async function consume({root=appRoot, producerRoot, apply=false, project, v2Preflight, now: nowInput=new Date().toISOString()} = {}) {
  const configuration = await readJson(resolve(root,'config/daily-consumer.v1.json'));
  if (configuration.mode !== undefined && configuration.mode !== 'v2-standalone') {
    throw new Error(`unsupported consumer mode: ${configuration.mode}`);
  }
  producerRoot ??= configuration.producerRoot;
  // 站点已迁到仓库根的静态站；路径由配置声明，不再绑死某个站点实现。
  const sitePaths = configuration.site ?? {};
  const projectorPath = resolve(root, sitePaths.projector ?? '../site/tools/project-content.mjs');
  const validatorPath = resolve(root, sitePaths.projectorValidator ?? '../site/tools/validate-projection.mjs');
  const projectionPath = resolve(root, sitePaths.projectionFile ?? '../site/public/data/site-projection.json');
  const contentPath = resolve(root,'content/item-insights.v1.json');
  const stateDir = resolve(root,'var/daily-consumption');
  const statePath = resolve(stateDir,'latest.json');
  let state;
  let lock;
  if (apply) {
    await mkdir(stateDir,{recursive:true});
    const lockPath=resolve(stateDir,'consumer.lock');
    try { lock=await open(lockPath,'wx'); }
    catch(error) {
      if(error.code!=='EEXIST') throw error;
      const raw=await readFile(lockPath,'utf8'); const owner=JSON.parse(raw);
      if(owner.host!==hostname() || !Number.isSafeInteger(owner.pid) || owner.pid<=0) throw new Error('consumer lock owner cannot be verified');
      let exited=false;
      try { process.kill(owner.pid,0); } catch(e) { if(e.code==='ESRCH') exited=true; else throw e; }
      if(!exited) throw new Error(`consumer still running: ${owner.pid}`);
      if(await readFile(lockPath,'utf8')!==raw) throw new Error('consumer lock changed');
      await rename(lockPath,`${lockPath}.stale-${Date.now()}`);
      lock=await open(lockPath,'wx');
    }
    await lock.writeFile(json({pid:process.pid,host:hostname(),startedAt:new Date().toISOString()}));
  }
  try {
  if (apply) await assertNotClaimed(root);
  state = await optionalJson(statePath,{runs:{}});
  if (apply && ['requesting','deploying'].includes(state.publication?.status)) throw new Error('reconcile in-flight deployment before consuming new content');
  if (configuration.mode === 'v2-standalone') {
    return await syncV2({root, configuration, state, statePath, projectionPath, projectorPath, validatorPath,
      project, apply, v2Preflight, now:nowInput});
  }
  const inputs = ['item-insights','personal-mvp-case-content','evaluation-backfill'].map(n => resolve(root,`content/${n}.v1.json`));
  const bytes = await Promise.all(inputs.map(p => readFile(p,'utf8')));
  const documents = bytes.map(b=>JSON.parse(b));
  let document = documents[0]; const keys=knownUrls(documents);
  const purgedFile = await optionalJson(resolve(root, configuration.purgedUrlHashesFile ?? 'config/purged-selection-hashes.v1.json'), { urlKeySha256: [] });
  const purgedHashes = new Set(purgedFile?.urlKeySha256 ?? []);
  const retirementRegistry = await loadRetirementRegistry(root, {
    retiredCasesFile: configuration.retiredCasesFile ?? 'config/retired-cases.v1.json',
    purgedHashesFile: configuration.purgedUrlHashesFile ?? 'config/purged-selection-hashes.v1.json',
  });
  const isRetiredCandidate = (item) => checkRetiredCandidate(retirementRegistry, {
    articleId: articleIdentity('item-insights.v1.json', { url: item.canonicalUrl }),
    canonicalUrl: item.canonicalUrl,
    sources: item.sources,
    producerContentHash: item.contentHash,
  }, { channel: 'daily' }).blocked;
  const admission = createEditorialAdmission({configuration,documents,now:nowInput});
  const sourceConfig=await readJson(resolve(producerRoot,'config/sources.v1.json'));
  const runDirs=(await readdir(resolve(producerRoot,'runs'))).filter(d => /^\d{4}-\d{2}-\d{2}$/.test(d)).sort();
  const cycle = configuration.schedule ? await inspectCollectionWindow({root, producerRoot, now:nowInput}) : targetDayStatus(runDirs, nowInput, configuration.maxDelayHours ?? 4);
  const curatedMode = configuration.editorialAdmission?.mode==='curated'
    && configuration.editorialAdmission?.automaticAdmission===false;
  const windowIncomplete = Boolean(!curatedMode && configuration.schedule && cycle.isDue && cycle.missingTargetRun);
  const processedDays = new Set();
  const report={mode:apply?'apply':'read-only',runs:[],pending:0,added:0,publication:state.publication ?? 'awaiting-publication-approval',retirement:retirementStats(retirementRegistry,{purgedFile}),...cycle};
  if(curatedMode) {
    report.collectionMode='curated'; report.automaticPaused=true;
    report.scheduleObservation={targetRunStatus:cycle.targetRunStatus,missingTargetDays:cycle.missingTargetDays,
      incompleteTargetDays:cycle.incompleteTargetDays};
    report.targetRunStatus='paused'; report.delayHours=0;
  }
  report.publicationDelayHours = state.publication?.status === 'published' ? 0 : state.updatedAt ? Math.max(0, Number(((Date.parse(nowInput)-Date.parse(state.updatedAt))/3600000).toFixed(2))) : null;
  const sourceHashes = bytes.map(hash);
  const scheduleHash = hash(JSON.stringify(configuration.schedule ?? null));
  const projectorHash = await projectorFingerprint(root, projectorPath);
  let actualProjectionHash;
  try { actualProjectionHash=hash(await readFile(projectionPath)); } catch (e) { if(e.code!=='ENOENT') throw e; }
  report.projectionStatus = JSON.stringify(state.sourceHashes)===JSON.stringify(sourceHashes) && state.projectorHash===projectorHash && state.projectionHash===actualProjectionHash && (!configuration.schedule || state.scheduleHash===scheduleHash) ? 'local-synced' : 'needs-sync';
  if (process.argv.includes('--urls')) report.knownCanonicalUrls=[...keys].sort();
  if (process.argv.includes('--identities')) report.sourceIdentities=document.insights.map(item=>({articleId:item.articleId,url:item.url,eventId:item.eventId??null,revision:item.revision??null,recordHash:hash(JSON.stringify(item)),lastObservation:item.sourceObservations?.at(-1)??null}));
  const now=nowInput;
    for (const day of runDirs) {
      if (configuration.schedule && (cycle.isDue ? day > cycle.targetDay : day >= configuration.schedule.anchorDay)) { report.runs.push({targetDay:day,status:'not-due'}); continue; }
      if (windowIncomplete && cycle.targetDays.includes(day)) { report.runs.push({targetDay:day,status:'awaiting-window'}); report.pending++; continue; }
      if (!curatedMode && configuration.schedule && cycle.incompleteTargetDays?.includes(day)) { report.runs.push({targetDay:day,status:'incomplete'}); report.pending++; continue; }
      const runPath=resolve(producerRoot,'runs',day,'daily-run.json');
      const raw=await readFile(runPath,'utf8'); const runHash=hash(raw); const run=JSON.parse(raw);
      if(run.targetDay!==day) throw new Error(`${day}: directory/day mismatch`);
      const prior=state.runs[day];
      // A changed producer artifact must be reviewed, never overwrite an already consumed revision.
      if(prior?.runHash && prior.runHash!==runHash) throw new Error(`${day}: producer changed after consumption; review required`);
      const missing=run.decisions.selected.filter(i=>!keys.has(urlKey(i.canonicalUrl)) && !isRetiredCandidate(i));
      for (const item of missing) admission.authorize({intent:'new',
        articleId:articleIdentity('item-insights.v1.json',{url:item.canonicalUrl}),canonicalUrl:item.canonicalUrl,
        producerContentHash:item.contentHash});
      const status=prior?.status==='local-synced' && !missing.length ? 'local-synced' : 'pending';
      report.runs.push({targetDay:day,producerStatus:run.status,selected:run.decisions.selected.length,missing:missing.length,status});
      if(status==='local-synced') continue;
      report.pending++;
      if(!apply) continue;
      execFileSync(process.execPath,[resolve(producerRoot,'scripts/validate-run.mjs'),runPath],{stdio:'pipe'});
      const result=prepareImport(document,run,keys,sourceConfig,now,admission,purgedHashes,retirementRegistry); document=result.document; report.added+=result.added.length;
      processedDays.add(day);
      state.runs[day]={runHash,status:'prepared',producerStatus:run.status,selected:run.decisions.selected.length,added:[...new Set([...(prior?.added ?? []),...result.added])],duplicates:result.skipped.filter(url=>!(prior?.added ?? []).includes(url)),updatedAt:now};
    }
    report.admission=admission.summary();
    if(!apply) return report;
    if(windowIncomplete && !processedDays.size) {report.status='awaiting-window'; return report;}
    if(!report.pending && report.projectionStatus==='local-synced') { report.status='unchanged'; return report; }
    const {validateItemInsights}=await import(pathToFileURL(resolve(root,'server/item-insights.mjs'))); validateItemInsights(document);
    if(Buffer.byteLength(json(document))>10*1024*1024) throw new Error('content size limit');
    for(let i=0;i<inputs.length;i++) if(await readFile(inputs[i],'utf8')!==bytes[i]) throw new Error(`concurrent writer: ${inputs[i]}`);
    for(const [day, row] of Object.entries(state.runs)) if(hash(await readFile(resolve(producerRoot,'runs',day,'daily-run.json')))!==row.runHash) throw new Error(`${day}: producer changed during preparation`);
    // Persist prepared receipt before the content commit; reentry can deduplicate a interrupted commit.
    state.updatedAt=now; await atomic(statePath,state);
    if(report.added) {
      await writeFile(resolve(stateDir,`before-${now.replaceAll(':','-')}.json`),bytes[0],{flag:'wx'});
      await atomic(contentPath,document);
    }
    try {
      if(project) await project();
      else {
        execFileSync(process.execPath,[projectorPath],{stdio:'pipe'});
        execFileSync(process.execPath,[validatorPath,projectionPath],{stdio:'pipe'});
      }
      for(const day of processedDays) state.runs[day].status='local-synced';
      state.projectionHash=hash(await readFile(projectionPath));
      state.sourceHashes=[hash(await readFile(contentPath)),...sourceHashes.slice(1)]; state.projectorHash=projectorHash; state.scheduleHash=scheduleHash;
      state.lastError=null; state.publication={status:'awaiting-preparation',previous:state.publication?.status==='published'?state.publication:state.publication?.previous ?? null}; report.publication=state.publication; await atomic(statePath,state); report.status='local-synced'; report.projectionStatus='local-synced';
      for(const row of report.runs) if(processedDays.has(row.targetDay)) row.status=state.runs[row.targetDay].status;
      report.pending=report.runs.filter(row=>['pending','awaiting-window','incomplete'].includes(row.status)).length;
    } catch(error) { state.lastError=error.message; await atomic(statePath,state); throw error; }
    return report;
  } finally { if(lock) {await lock.close();await unlink(resolve(stateDir,'consumer.lock'));} }
}
if(process.argv[1] && resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  consume({apply:process.argv.includes('--apply'), now:process.argv.find(arg=>arg.startsWith('--now='))?.slice(6)??new Date().toISOString()}).then(result=>console.log(JSON.stringify(result,null,2))).catch(error=>{console.error(error.message);process.exitCode=1;});
}
