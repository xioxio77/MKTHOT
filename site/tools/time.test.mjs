import assert from 'node:assert/strict';
import test from 'node:test';
import {
  articleOccursInSourceMonth,
  changeTimeOf,
  editorialTimeOf,
  sortArticles,
  sourceMonthOf,
  sourceTimeOf,
} from '../src/lib/time.ts';

const fact = (value, precision = 'day', end) => ({ value, precision, basis: 'test', ...(end ? { end } : {}) });
const timeline = ({ event = null, source = null, collected = null, editorial = null } = {}) => ({
  eventOccurredAt: event ?? fact(null, 'unknown'),
  sourcePublishedAt: source ?? fact(null, 'unknown'),
  collectedAt: collected ?? fact(null, 'unknown'),
  editorialPublishedAt: editorial ?? fact(null, 'unknown'),
});
const item = (id, values = {}) => ({ id, ...values });

test('change time prefers event, then source, and never uses collection or interpreted legacy dates', () => {
  const article = item('event-first', { timeline: timeline({
    event: fact('2026-05-03'), source: fact('2026-05-07'), collected: fact('2026-10-28'),
  }) });
  assert.equal(changeTimeOf(article)?.value, '2026-05-03');
  assert.equal(changeTimeOf(item('source-fallback', { timeline: timeline({ source: fact('2026-05-07'), collected: fact('2026-10-28') }) }))?.value, '2026-05-07');
  assert.equal(changeTimeOf(item('legacy-source', { publishedAt: '2026-05-20', dateKind: 'source-published' }))?.value, '2026-05-20');
  assert.equal(changeTimeOf(item('legacy-event', { publishedAt: '2026-05-18', dateKind: 'occurred' }))?.value, '2026-05-18');
  assert.equal(changeTimeOf(item('legacy-collected', { publishedAt: '2026-10-28', dateKind: 'collected' })), null);
  assert.equal(changeTimeOf(item('legacy-interpreted', { publishedAt: '2026-10-28', dateKind: 'interpreted' })), null);
});

test('an explicit unknown timeline never falls back to a legacy publishedAt', () => {
  const explicitUnknown = item('explicit-unknown', {
    publishedAt: '2026-05-20',
    dateKind: 'source-published',
    timeline: timeline(),
  });
  assert.equal(sourceTimeOf(explicitUnknown), null);
  assert.equal(changeTimeOf(explicitUnknown), null);
  assert.equal(articleOccursInSourceMonth(explicitUnknown, '2026-05'), false);
});

test('source month uses source publication only and does not mix event or October collection dates', () => {
  const article = item('may-source', { timeline: timeline({
    event: fact('2026-04-30'), source: fact('2026-05', 'month'), collected: fact('2026-10-28'),
  }) });
  assert.equal(sourceTimeOf(article)?.value, '2026-05');
  assert.equal(sourceMonthOf(article), '2026-05');
  assert.equal(articleOccursInSourceMonth(article, '2026-05'), true);
  assert.equal(articleOccursInSourceMonth(article, '2026-04'), false);
  assert.equal(articleOccursInSourceMonth(article, '2026-10'), false);
  assert.equal(articleOccursInSourceMonth(item('legacy-event', { publishedAt: '2026-05-12', dateKind: 'occurred' }), '2026-05'), false);
});

test('range month filtering uses explicit overlap and does not invent a first day', () => {
  const ranged = item('range', { timeline: timeline({ source: fact('2026-04-28', 'range', '2026-06-02') }) });
  assert.equal(sourceMonthOf(ranged), null, 'a multi-month range has no single source month');
  assert.equal(articleOccursInSourceMonth(ranged, '2026-04'), true);
  assert.equal(articleOccursInSourceMonth(ranged, '2026-05'), true);
  assert.equal(articleOccursInSourceMonth(ranged, '2026-06'), true);
  assert.equal(articleOccursInSourceMonth(ranged, '2026-07'), false);
  const oneMonth = item('one-month-range', { timeline: timeline({ source: fact('2026-05-02', 'range', '2026-05-29') }) });
  assert.equal(sourceMonthOf(oneMonth), '2026-05');
});

test('timestamps use Asia Shanghai for month boundaries and compare by real instant', () => {
  const crossesIntoJune = item('crosses-into-june', { timeline: timeline({
    source: fact('2026-05-31T16:30:00Z', 'timestamp'),
  }) });
  assert.equal(sourceMonthOf(crossesIntoJune), '2026-06');
  assert.equal(articleOccursInSourceMonth(crossesIntoJune, '2026-05'), false);
  assert.equal(articleOccursInSourceMonth(crossesIntoJune, '2026-06'), true);

  const laterInstantWithEarlierWrittenDate = item('later-real-instant', { timeline: timeline({
    event: fact('2026-05-31T20:00:00-04:00', 'timestamp'),
  }) });
  const earlierInstantWithLaterWrittenDate = item('earlier-real-instant', { timeline: timeline({
    event: fact('2026-06-01T01:00:00+08:00', 'timestamp'),
  }) });
  assert.deepEqual(sortArticles([earlierInstantWithLaterWrittenDate, laterInstantWithEarlierWrittenDate], 'change-desc').map(({ id }) => id), [
    'later-real-instant', 'earlier-real-instant',
  ]);

  const sameInstantA = item('same-a', { timeline: timeline({ event: fact('2026-06-01T00:30:00+08:00', 'timestamp') }) });
  const sameInstantB = item('same-b', { timeline: timeline({ event: fact('2026-05-31T16:30:00Z', 'timestamp') }) });
  assert.deepEqual(sortArticles([sameInstantB, sameInstantA], 'change-desc').map(({ id }) => id), ['same-b', 'same-a']);
});

test('recent-change sorting uses explicit range end, keeps month precision stable, and puts unknown last', () => {
  const articles = [
    item('unknown'),
    item('may-month', { timeline: timeline({ event: fact('2026-05', 'month') }) }),
    item('may-day', { timeline: timeline({ event: fact('2026-05-20') }) }),
    item('june-range', { timeline: timeline({ event: fact('2026-04-20', 'range', '2026-06-02') }) }),
    item('april', { timeline: timeline({ source: fact('2026-04-30') }) }),
  ];
  assert.deepEqual(sortArticles(articles, 'change-desc').map(({ id }) => id), [
    'june-range', 'may-day', 'may-month', 'april', 'unknown',
  ]);
  assert.deepEqual(sortArticles(articles, 'relevance').map(({ id }) => id), articles.map(({ id }) => id));
});

test('mixed month and day precision has a deterministic transitive order', () => {
  const dayOne = item('day-one', { timeline: timeline({ event: fact('2026-05-01') }) });
  const monthOnly = item('month-only', { timeline: timeline({ event: fact('2026-05', 'month') }) });
  const dayThirty = item('day-thirty', { timeline: timeline({ event: fact('2026-05-30') }) });
  assert.deepEqual(sortArticles([dayOne, monthOnly, dayThirty], 'change-desc').map(({ id }) => id), [
    'day-thirty', 'day-one', 'month-only',
  ]);
});

test('recently-added sorting only uses editorialPublishedAt and keeps unknown last', () => {
  const articles = [
    item('source-new-editorial-unknown', { timeline: timeline({ source: fact('2026-10-28') }) }),
    item('added-may', { timeline: timeline({ editorial: fact('2026-05-10') }) }),
    item('added-october', { timeline: timeline({ editorial: fact('2026-10-28T04:00:00Z', 'timestamp') }) }),
  ];
  assert.equal(editorialTimeOf(articles[0]), null);
  assert.deepEqual(sortArticles(articles, 'added-desc').map(({ id }) => id), [
    'added-october', 'added-may', 'source-new-editorial-unknown',
  ]);
});

test('the month filter includes only articles published by a source in that month', () => {
  const articles = [
    item('october-brief', { timeline: timeline({ source: fact('2026-10-02') }) }),
    item('crosses-midnight', { timeline: timeline({ source: fact('2026-09-30T16:10:00Z', 'timestamp') }) }),
    item('event-only-in-october', { timeline: timeline({ event: fact('2026-10-01'), source: fact('2026-09-25') }) }),
    item('collected-in-october', { timeline: timeline({ collected: fact('2026-10-05') }) }),
  ];
  const october = articles.filter(article => articleOccursInSourceMonth(article, '2026-10'));
  assert.deepEqual(october.map(article => article.id), ['october-brief', 'crosses-midnight']);
  assert.ok(october.every(article => sourceMonthOf(article) === '2026-10'));
});

test('legacy timestamps without a timezone and impossible calendar days stay out of month filters', () => {
 assert.equal(sourceTimeOf(item('no-zone',{publishedAt:'2026-05-31T23:30:00',dateKind:'source-published'})),null);
 assert.equal(sourceMonthOf(item('bad-day',{publishedAt:'2026-02-30',dateKind:'source-published'})),null);
});
