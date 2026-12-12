import type { Article, DigestIssue } from './content';
export function selectDigestIssue(issues: DigestIssue[], selectedId: string): DigestIssue | null;
export function issuePublisherCounts(entries: Article[]): Map<string, number>;
