export function selectDigestIssue(issues, selectedId) {
  return issues.find((item) => item.id === selectedId) ?? issues[0] ?? null;
}

export function issuePublisherCounts(entries) {
  return entries.reduce((counts, article) => {
    const key = article.sources[0]?.publisher || '来源待核';
    counts.set(key, (counts.get(key) ?? 0) + 1);
    return counts;
  }, new Map());
}
