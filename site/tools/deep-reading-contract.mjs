import {createHash} from 'node:crypto';
const contentOf = item => ({title:item.displayTitle ?? item.title,body:item.body ?? item.articleNarrative,
 value:item.value,boundary:item.boundary,details:item.reviewDetailSections ?? [],sources:item.reviewSources ?? item.sourceRelationships ?? item.sources,
 learning:item.learning ?? null,visualReferences:item.visualReferences ?? []});
export const editorialDigest = item => createHash('sha256').update(JSON.stringify(contentOf(item))).digest('hex');
export function stampDeepReview(item,basis,reason){
 return {status:'keep',reviewedAt:new Date().toISOString(),basis,reason,standardVersion:'deep-reading-1',reviewedRevision:item.revision,approvedContentHash:editorialDigest(item)};
}
export function validateDeepReading(item){
 const review=item.reviewDisposition;
 const selection=item.selectionReview;
 if(selection){
   const retained=selection.decision==='retain';
   if(!['retain','exclude'].includes(selection.decision) ||
      !['first','normal'].includes(selection.priority) ||
      (!retained && selection.priority==='first') ||
      !selection.reason?.trim() || !selection.basis?.trim()) {
     throw Error('invalid editorial selection');
   }
   if(!retained && ['keep','ready'].includes(review?.status)) {
     throw Error('excluded article cannot enter formal reading');
   }
 }
 if(!review||!['keep','ready'].includes(review.status))return;
 if(review.standardVersion!=='deep-reading-1'||review.reviewedRevision!==item.revision||review.approvedContentHash!==editorialDigest(item))throw Error(`deep-reading review missing or stale: ${item.articleId ?? item.id ?? item.url}`);
 if(!Array.isArray(item.reviewDetailSections)||!item.reviewDetailSections.length||item.reviewDetailSections.some(s=>!s.title||!(s.paragraphs?.length||s.items?.length)))throw Error('deep-reading detail missing');
 if(!(item.reviewSources ?? item.sourceRelationships ?? item.sources)?.length)throw Error('deep-reading source missing');
}
