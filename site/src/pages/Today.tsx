import { MaterialGallery } from '../components/MaterialGallery';
import { LegacyDrafts } from '../components/ResearchPrompt';
import { RecordCount } from '../components/ResearchRecords';
import { Link } from '../lib/router';
import type { Article, SiteData } from '../lib/content';

function articleHref(article: Article) {
  return `/evaluate/${encodeURIComponent(article.id)}`;
}

export function Today({ data, catalogue = false }: { data: SiteData; catalogue?: boolean }) {
  const articles = data.articles.filter(article => article.webEdition?.body);
  const lead = articles[0];

  const start = catalogue ? 0 : 1;
  return (
    <div className="editorial-page">
      <header className="editorial-intro">
        <div>
          <span className="eyebrow">{catalogue ? 'V2 · CASE INDEX' : 'MKTHOT · EDITORIAL DESK'}</span>
          <h1>{catalogue ? '案例精读' : '原作展墙'}</h1>
        </div>
        <p><strong>{String(articles.length).padStart(2, '0')} 案</strong>{catalogue
          ? ' · 每案 1–2 分钟，先看画面，再读做法与代价。'
          : ' · 看一幅原作，带走一个判断。'}</p>
      </header>
      <LegacyDrafts />

      {!catalogue && lead ? <section className="lead-case" aria-labelledby="lead-title">
        <div className="lead-copy">
          <span className="case-number">CASE 01 / {String(articles.length).padStart(2, '0')} <RecordCount article={lead} /></span>
          <h2 id="lead-title"><Link to={articleHref(lead)}>{lead.title}</Link></h2>
          <p>{lead.whyWorth}</p>
          <Link className="hard-link" to={articleHref(lead)}>进入精读 <span aria-hidden="true">↗</span></Link>
        </div>
        <Link className="lead-art" to={articleHref(lead)} aria-label={`阅读${lead.title}`}><MaterialGallery article={lead} compact priority /></Link>
      </section> : null}

      <section className="case-index" aria-labelledby="case-index-title">
        <header><span className="eyebrow">CURATED INDEX</span><h2 id="case-index-title">{catalogue ? '全部案例' : '策展索引'}</h2></header>
        <div className="case-grid">
          {articles.slice(start).map((article, index) => <article className="case-tile" key={article.id}>
            <Link to={articleHref(article)} aria-label={`阅读：${article.title}`}>
              <span className="case-number">{String(start + index + 1).padStart(2, '0')}</span>
              <MaterialGallery article={article} compact />
              <div className="tile-copy">
                <RecordCount article={article} />
                <h3>{article.title}</h3>
                <p>{article.whyWorth}</p>
                <div>{article.themes.slice(0, 3).map(theme => <span key={theme}>{theme}</span>)}<b aria-hidden="true">↗</b></div>
              </div>
            </Link>
          </article>)}
        </div>
      </section>
    </div>
  );
}
