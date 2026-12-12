import { useEffect, useState, type ReactNode } from 'react';
import type { SiteData } from '../lib/content';
import { ResearchRecords } from './ResearchRecords';
import { Link } from '../lib/router';

type ActiveNav = 'desk' | 'case';

function storedTheme() {
  try { return localStorage.getItem('mkthot-theme') === 'dark'; }
  catch { return false; }
}

export function SiteShell({ active, data, children }: { active: ActiveNav; data: SiteData; children: ReactNode }) {
  const [dark, setDark] = useState(storedTheme);

  useEffect(() => {
    document.documentElement.dataset.theme = dark ? 'dark' : 'light';
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', dark ? '#101114' : '#F5F3EE');
    try { localStorage.setItem('mkthot-theme', dark ? 'dark' : 'light'); } catch { /* 阅读与主题切换仍继续。 */ }
  }, [dark]);
  return (
    <>
      <a className="skip-link" href="#main-content">跳到正文</a>
      <header className="site-header">
        <Link className="brand" to="/" aria-label="MKTHOT 首页">MKT<span aria-hidden="true">✦</span>HOT</Link>
        <nav aria-label="主导航">
          <Link to="/" aria-current={active === 'desk' ? 'page' : undefined}><small>01</small> 策展桌面</Link>
          <Link to="/evaluate" aria-current={active === 'case' ? 'page' : undefined}><small>02</small> 案例精读</Link>
        </nav>
        <ResearchRecords data={data} />
        <button className="theme-switch" type="button" aria-pressed={dark} onClick={() => setDark(value => !value)}>{dark ? '暖纸' : '暗室'}</button>
      </header>
      <main id="main-content">{children}</main>
      <footer className="site-footer"><b>MKT✦HOT</b><span>品牌观察与创意学习 · Web 轻阅读</span><span>手机记录需手动导出，再由 Mac 工作台导入</span></footer>
    </>
  );
}
