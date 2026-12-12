import { readFile, readdir } from 'node:fs/promises';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { collectionWindow } from './collection-schedule.mjs';
const appRoot=resolve(dirname(fileURLToPath(import.meta.url)),'..');
export async function inspectCollectionWindow({root=appRoot,now=new Date().toISOString(),producerRoot}={}) {
 const config=JSON.parse(await readFile(resolve(root,'config/daily-consumer.v1.json'),'utf8'));
 producerRoot??=config.producerRoot;
 const names=(await readdir(resolve(producerRoot,'runs'))).filter(day=>/^\d{4}-\d{2}-\d{2}$/.test(day));
 const completeDays=[], incompleteDays=[];
 for(const day of names) {
  let run;
  try {run=JSON.parse(await readFile(resolve(producerRoot,'runs',day,'daily-run.json'),'utf8'));}
  catch(error){if(error.code==='ENOENT'||error instanceof SyntaxError){incompleteDays.push(day);continue;}throw error;}
  if(run.targetDay===day && ['READY','PARTIAL'].includes(run.status) && Array.isArray(run.decisions?.selected) && Array.isArray(run.decisions?.rejected))completeDays.push(day);
  else incompleteDays.push(day);
 }
 const window=collectionWindow(now,config.schedule,completeDays,config.maxDelayHours??4);
 return {...window, incompleteTargetDays:window.targetDays.filter(day=>incompleteDays.includes(day)), existingArtifactPolicy:'existing complete artifacts must pass validate:run before reuse; never overwrite consumed runs', schedule:config.schedule};
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
 const now=process.argv.find(arg=>arg.startsWith('--now='))?.slice(6)??new Date().toISOString();
 inspectCollectionWindow({now}).then(result=>console.log(JSON.stringify(result,null,2))).catch(error=>{console.error(error.message);process.exitCode=1;});
}
