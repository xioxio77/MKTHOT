export type FeedbackReason = string;

export const FEEDBACK_REASON_OPTIONS: { id: FeedbackReason; decision: 'keep' | 'drop'; label: string }[] = [
  { id: 'material-fit', decision: 'keep', label: '材料选得准' },
  { id: 'has-judgement', decision: 'keep', label: '解读给了可迁移判断' },
  { id: 'traceable', decision: 'keep', label: '来源与边界可核对' },
  { id: 'reads-well', decision: 'keep', label: '有进入感，不像摘要' },
  { id: 'useful-to-me', decision: 'keep', label: '对我现在的活有用' },
  { id: 'wrong-material', decision: 'drop', label: '材料选错' },
  { id: 'summary-only', decision: 'drop', label: '正文像摘要' },
  { id: 'no-judgement', decision: 'drop', label: '没有判断，只复述' },
  { id: 'weak-source', decision: 'drop', label: '来源不足或裸链接' },
  { id: 'false-causal', decision: 'drop', label: '把同期结果写成因果' },
  { id: 'not-relevant', decision: 'drop', label: '与我无关' },
  { id: 'ai-noise', decision: 'drop', label: '泛 AI 噪音' },
  { id: 'topic-fatigue', decision: 'drop', label: '主题重复疲劳' },
];

export function reasonOptionsFor(decision: 'keep' | 'drop' | null) {
  return decision ? FEEDBACK_REASON_OPTIONS.filter((option) => option.decision === decision) : [];
}

export function reasonLabel(id: FeedbackReason) {
  return FEEDBACK_REASON_OPTIONS.find((option) => option.id === id)?.label ?? id;
}
