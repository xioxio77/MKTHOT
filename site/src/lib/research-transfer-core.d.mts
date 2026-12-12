import type { Article } from './content';
import type { MobileHandoffItem, ResearchDraftState } from './research-transfer';

type ArticleTarget = Pick<Article, 'id'>;
type FigureNumber = number | null | undefined;
export type ResearchDraftStore = {
  subscribe(listener: () => void): () => void;
  snapshot(): ResearchDraftState;
  isPersistent(): boolean;
  recoveryStatus(): { pending: true; salvaged: number; skipped: number } | null;
  confirmRecovery(): boolean;
  sync(): ResearchDraftState;
  legacyDrafts(article?: ArticleTarget): { records: MobileHandoffItem[]; pending: MobileHandoffItem[]; skipped: number };
  importLegacy(article?: ArticleTarget): number;
  recordFor(article: ArticleTarget, figureNumber?: FigureNumber, itemId?: string): MobileHandoffItem | null;
  recordsFor(article: ArticleTarget): MobileHandoffItem[];
  update(article: ArticleTarget, figureNumber: FigureNumber, changes: Partial<Pick<MobileHandoffItem, 'kind' | 'note' | 'withdrawn'>>, itemId?: string): MobileHandoffItem;
  withdraw(article: ArticleTarget, figureNumber?: FigureNumber, itemId?: string): MobileHandoffItem | null;
};
export const STORAGE_KEY: 'mkthot.mobile-handoff.v1';
export function createResearchDraftStore(storage?: Pick<Storage, 'getItem' | 'setItem'> & Partial<Pick<Storage, 'key' | 'length'>>, clock?: () => string, idFactory?: () => string): ResearchDraftStore;
export function makeMobileHandoff(records: MobileHandoffItem[], exportedAt?: string): {
  schemaVersion: 'mkthot-mobile-handoff-1'; exportedAt: string; deviceLabel: 'mobile-web'; items: MobileHandoffItem[];
};
export function isIso8601(value: unknown): boolean;
