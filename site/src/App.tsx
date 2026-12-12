import { useEffect, useState } from 'react';
import { SiteShell } from './components/SiteShell';
import { fetchSiteData, type SiteData } from './lib/content';
import { Link, usePopstate, useRoute } from './lib/router';
import { ArticleDetail } from './pages/ArticleDetail';
import { Today } from './pages/Today';

type State = { kind: 'loading'; retrying?: boolean } | { kind: 'error'; message: string } | { kind: 'ready'; data: SiteData };

function detailId(pathname: string) {
  const match = pathname.match(/^\/evaluate\/([^/]+)$/);
  if (!match) return null;
  try { return decodeURIComponent(match[1]); }
  catch { return null; }
}

export function App() {
  const route = useRoute();
  const [state, setState] = useState<State>({ kind: 'loading' });
  const [loadAttempt, setLoadAttempt] = useState(0);
  usePopstate();

  useEffect(() => {
    const controller = new AbortController();
    setState({ kind: 'loading' });
    fetchSiteData({ signal: controller.signal, onRetry: () => {
      if (!controller.signal.aborted) setState({ kind: 'loading', retrying: true });
    }})
      .then(data => { if (!controller.signal.aborted) setState({ kind: 'ready', data }); })
      .catch((error: unknown) => {
        if (!controller.signal.aborted) setState({ kind: 'error', message: error instanceof Error ? error.message : '内容暂时无法读取' });
      });
    return () => controller.abort();
  }, [loadAttempt]);

  const { pathname } = route;
  const id = detailId(pathname);
  const title = pathname === '/' ? '策展桌面' : pathname === '/evaluate' ? '案例精读'
    : state.kind === 'ready' ? (id && state.data.articleById.get(id)?.title) || '无此文章' : '案例精读';
  useEffect(() => { document.title = `${title} · MKTHOT`; }, [title]);

  if (state.kind === 'loading') return <main className="boot" role="status">{state.retrying ? '连接较慢，正在重试…' : '正在打开策展桌面…'}</main>;
  if (state.kind === 'error') return <main className="boot"><h1>内容暂时无法读取</h1><p>{state.message}</p><button className="hard-link" type="button" onClick={() => setLoadAttempt(value => value + 1)}>重新载入</button></main>;

  const { data } = state;
  return <SiteShell active={pathname === '/' ? 'desk' : 'case'} data={data}>
    {pathname === '/' || pathname === '/evaluate' ? <Today data={data} catalogue={pathname === '/evaluate'} />
      : id ? <ArticleDetail key={id} data={data} id={id} />
      : <div className="missing-page"><span className="eyebrow">404</span><h1>无此文章</h1><p>这个旧入口已退出 V2 阅读站。</p><Link className="hard-link" to="/evaluate">查看现行案例 →</Link></div>}
  </SiteShell>;
}
