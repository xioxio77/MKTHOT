import { useState, type ReactNode } from 'react';
import { MaterialGallery } from '../components/MaterialGallery';
import { ResearchPrompt } from '../components/ResearchPrompt';
import { Link } from '../lib/router';
import { valueTypeLabel, type SiteData } from '../lib/content';

function renderInline(text: string): ReactNode[] {
  const output: ReactNode[] = [];
  const pattern = /(\[\s*图\s*(\d+)\s*\]|\`([^\`]+)\`)/g;
  let cursor = 0;
  let match: RegExpExecArray | null;
  while ((match = pattern.exec(text))) {
    if (match.index > cursor) output.push(text.slice(cursor, match.index));
    if (match[2]) {
      const n = Number(match[2]);
      output.push(<a className="figure-anchor" href={`#figure-${n}`} key={`f-${match.index}`}>[ 图 {String(n).padStart(2, '0')} ]</a>);
    } else {
      const codedFigure = match[3].match(/^\[\s*图\s*(\d+)\s*\]$/);
      if (codedFigure) {
        const n = Number(codedFigure[1]);
        output.push(<a className="figure-anchor" href={`#figure-${n}`} key={`cf-${match.index}`}>[ 图 {String(n).padStart(2, '0')} ]</a>);
      } else output.push(<code key={`c-${match.index}`}>{match[3]}</code>);
    }
    cursor = pattern.lastIndex;
  }
  if (cursor < text.length) output.push(text.slice(cursor));
  return output;
}

function MissingArticle() {
  return <div className="missing-page">
    <span className="eyebrow">404 · EDITORIAL RECORD</span>
    <h1>无此文章</h1>
    <p>这条链接没有对应的现行案例。它可能来自已经退出阅读池的历史版本。</p>
    <Link className="hard-link" to="/evaluate">查看现行案例 →</Link>
  </div>;
}

export function ArticleDetail({ data, id }: { data: SiteData; id: string }) {
  const [selectedFigure, setSelectedFigure] = useState<number | null>(null);
  function noteFigure(figure: number) {
    setSelectedFigure(figure);
    const prompt = document.getElementById('research-prompt');
    prompt?.focus({ preventScroll: true });
    prompt?.scrollIntoView({ block: 'start' });
  }
  const article = data.articleById.get(id);
  if (!article?.webEdition) return <MissingArticle />;

  const sequence = data.articles.filter(item => item.webEdition?.body);
  const index = sequence.findIndex(item => item.id === article.id);
  const previous = index > 0 ? sequence[index - 1] : null;
  const next = index >= 0 && index < sequence.length - 1 ? sequence[index + 1] : null;
  const paragraphs = article.webEdition.body.split(/\n\s*\n/).filter(Boolean);

  return <div className="reader-page">
    <Link className="back-link" to="/evaluate">← 返回案例精读</Link>
    <article>
      <header className="reader-head">
        <div className="reader-meta"><span>{String(index + 1).padStart(2, '0')} / {String(sequence.length).padStart(2, '0')}</span><span>{valueTypeLabel(article.valueType)}</span><span>{article.revision}</span></div>
        <h1>{article.title}</h1>
        <p>{article.whyWorth}</p>
        <div className="reader-themes">{article.themes.map(theme => <span key={theme}>{theme}</span>)}</div>
      </header>

      <MaterialGallery article={article} onNote={noteFigure} mode="representative" />
      <section className="web-edition" aria-label="案例精读正文">
        {paragraphs.map((paragraph, paragraphIndex) => <p key={paragraphIndex}>{renderInline(paragraph)}</p>)}
      </section>

      <MaterialGallery article={article} onNote={noteFigure} mode="remaining" />
      <ResearchPrompt article={article} selectedFigure={selectedFigure} onSelect={setSelectedFigure} />

      <aside className="evidence-boundary">
        <span className="eyebrow">EVIDENCE BOUNDARY</span>
        <h2>证据边界</h2>
        <p>{renderInline(article.boundary)}</p>
      </aside>

      <section className="public-sources" id="sources">
        <header><span className="eyebrow">PUBLIC SOURCES</span><h2>公开来源</h2></header>
        <ol>{article.sources.map(({ publisher, title, url }, sourceIndex) => <li key={`${url}-${sourceIndex}`}>
          <span>{String(sourceIndex + 1).padStart(2, '0')}</span>
          <a href={url} target="_blank" rel="noreferrer"><strong>{title}</strong><small>{publisher} ↗</small></a>
        </li>)}</ol>
      </section>
    </article>
    <nav className="reader-nav" aria-label="案例切换">
      {previous ? <Link to={`/evaluate/${previous.id}`}><span>上一篇</span><strong>{previous.title}</strong></Link> : <span />}
      {next ? <Link to={`/evaluate/${next.id}`}><span>下一篇</span><strong>{next.title}</strong></Link> : <span />}
    </nav>
  </div>;
}
