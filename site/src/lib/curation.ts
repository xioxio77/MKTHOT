import type { Article } from './content';
// Rotate across reviewed deep cases by Shanghai calendar week, without fixed brand IDs.
export function classicReading(articles: Article[], now = new Date()): Article[] {
  const candidates = articles.filter(a => a.source?.analysisDepth === 'deep').sort((a,b) => a.id.localeCompare(b.id));
  if (!candidates.length) return [];
  const shanghaiDay = new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Shanghai',year:'numeric',month:'2-digit',day:'2-digit'}).format(now);
  const week = Math.floor(Date.parse(`${shanghaiDay}T00:00:00Z`) / (7 * 86400000));
  const offset = ((week % candidates.length) + candidates.length) % candidates.length;
  return Array.from({length:Math.min(4,candidates.length)},(_,i)=>candidates[(offset+i)%candidates.length]);
}
