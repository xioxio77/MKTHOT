import { consume } from './consume-daily.mjs';
import { readFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const scripts = dirname(fileURLToPath(import.meta.url));
const appRoot = resolve(scripts, '..');
try {
  const config = JSON.parse(await readFile(resolve(appRoot, 'config/daily-consumer.v1.json'), 'utf8'));
  if (config.mode !== 'v2-standalone') throw new Error('v2:sync requires daily-consumer mode v2-standalone');
  const result = await consume({apply:true});
  process.stdout.write(`${JSON.stringify(result, null, 2)}\n`);
} catch (error) {
  process.stderr.write(`${error.message}\n`);
  process.exitCode = 1;
}
