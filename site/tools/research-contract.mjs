const check = (condition, message) => { if (!condition) throw new Error(message); };
export const TIME_AXES = ['eventOccurredAt', 'sourcePublishedAt', 'collectedAt', 'editorialPublishedAt'];
const isDay = value => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && Number.isFinite(Date.parse(value)) && new Date(value).toISOString().slice(0, 10) === value;
export function validateDateFact(fact) {
  check(fact && typeof fact.basis === 'string' && fact.basis.trim().length >= 4, 'date basis required');
  const { value, precision } = fact;
  if (precision === 'unknown') check(value === null && fact.end === undefined, 'unknown date must be null');
  else if (precision === 'month') check(/^\d{4}-(0[1-9]|1[0-2])$/.test(value ?? ''), 'invalid month');
  else if (precision === 'day') check(isDay(value), 'invalid calendar day');
  else if (precision === 'timestamp') check(typeof value === 'string' && /T.*(?:Z|[+-]\d{2}:\d{2})$/.test(value) && isDay(value.slice(0,10)) && Number.isFinite(Date.parse(value)), 'timestamp needs valid date and timezone');
  else if (precision === 'range') check(isDay(value) && isDay(fact.end) && value <= fact.end, 'invalid date range');
  else throw new Error('unknown date precision');
  check(Object.keys(fact).every(k => ['value','precision','basis','end'].includes(k)), 'unsupported date field');
  return fact;
}
export function validateResearchFields(item, contract) {
  if (item.visualReferences !== undefined) {
    check(Array.isArray(item.visualReferences), 'invalid visual references');
    for (const ref of item.visualReferences) {
      check(ref && typeof ref.label === 'string' && ref.label.trim() && /^https?:\/\//.test(ref.url ?? ''), 'visual source required');
      check(typeof ref.observation === 'string' && ref.observation.length >= 20 && isDay(ref.observedAt), 'visual observation required');
      check(ref.displayRights === 'source-link-only' && Object.keys(ref).every(k => ['label','url','observation','observedAt','displayRights'].includes(k)), 'visual assets cannot be republished through this contract');
    }
  }
  if (item.learning !== undefined) {
    const l = item.learning;
    check(l && contract.tasks.some(t => t.id === l.primaryTask), 'unknown primary task');
    check(contract.researchTracks.includes(l.researchTrack) && contract.readingForms.includes(l.readingForm), 'unknown research track or reading form');
    check(typeof l.question === 'string' && l.question.trim().length >= 8, 'learning question required');
    check(Array.isArray(l.mechanisms) && l.mechanisms.length > 0 && l.mechanisms.every(s => typeof s === 'string' && s.trim().length >= 2), 'learning mechanisms required');
    check(Object.keys(l).every(k => ['primaryTask','question','mechanisms','researchTrack','readingForm'].includes(k)), 'unsupported learning field');
  }
  if (item.timeline !== undefined) {
    check(item.timeline && Object.keys(item.timeline).length === TIME_AXES.length && TIME_AXES.every(k => k in item.timeline), 'four independent time axes required');
    TIME_AXES.forEach(k => validateDateFact(item.timeline[k]));
  }
  if (item.reviewDetailSections !== undefined) {
    check(Array.isArray(item.reviewDetailSections), 'invalid detail sections');
    for (const section of item.reviewDetailSections) {
      check(typeof section.title === 'string' && section.title.trim(), 'detail title required');
      check((section.paragraphs?.length || section.items?.length) && Object.keys(section).every(k => ['title','paragraphs','items'].includes(k)), 'empty or unsupported detail section');
      for (const key of ['paragraphs', 'items']) if (section[key] !== undefined) check(Array.isArray(section[key]) && section[key].every(s => typeof s === 'string' && s.trim().length >= (key === 'items' ? 4 : 20)), 'invalid detail text');
    }
  }
  return item;
}
export function validateRelations(document, articles) {
  check(document.schemaVersion === 'mkthot-content-relations-1' && Array.isArray(document.events), 'invalid relations document');
  const articleIds = new Set(articles.map(a => a.id)); const eventIds = new Set();
  for (const event of document.events) {
    check(/^[a-z0-9][a-z0-9-]*$/.test(event.id) && !eventIds.has(event.id), 'invalid or duplicate event id'); eventIds.add(event.id);
    check(typeof event.title === 'string' && event.title.trim() && typeof event.basis === 'string' && event.basis.length >= 10, 'event title and evidence basis required');
    check(Array.isArray(event.members) && event.members.length >= 1 && new Set(event.members.map(m => m.articleId)).size === event.members.length, 'event needs distinct members');
    for (const member of event.members) check(articleIds.has(member.articleId) && typeof member.role === 'string' && member.role.trim(), 'event member is missing');
    check(Array.isArray(event.evidenceUrls) && event.evidenceUrls.length > 0 && event.evidenceUrls.every(u => /^https?:\/\//.test(u)), 'event evidence required');
    validateDateFact(event.occurredAt);
    if (event.reviewHistory !== undefined) {
      check(Array.isArray(event.reviewHistory) && event.reviewHistory.length >= 2, 'review history needs earlier and later decisions');
      for (const entry of event.reviewHistory) {
        check(isDay(entry.date) && ['reject-visual','reject-evidence','reject-value','selected'].includes(entry.decision), 'invalid historical decision');
        check(typeof entry.reason === 'string' && entry.reason.length >= 10 && /^https?:\/\//.test(entry.sourceUrl ?? ''), 'historical evidence required');
      }
    }
  }
  return document;
}
