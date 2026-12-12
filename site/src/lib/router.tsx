import { useEffect, useSyncExternalStore, type AnchorHTMLAttributes, type ReactNode } from 'react';

export type Route = { pathname: string; search: string };

const listeners = new Set<() => void>();
const scrollByPath = new Map<string, number>();
let current: Route = readLocation();

const STATIC_ENTRYPOINTS = new Set(['/evaluate', '/progress', '/archive', '/qualified']);

function basePrefix() {
  const raw = (import.meta as { env?: { BASE_URL?: string } }).env?.BASE_URL ?? '/';
  if (!raw || raw === '/') return '';
  return raw.endsWith('/') ? raw.slice(0, -1) : raw;
}

function stripBase(pathname: string) {
  const prefix = basePrefix();
  if (!prefix) return pathname;
  if (pathname === prefix) return '/';
  if (pathname.startsWith(prefix + '/')) return pathname.slice(prefix.length) || '/';
  return pathname;
}

export function normalizePublicPathname(value: string) {
  let pathname = stripBase(value || '/');
  if (pathname === '/index.html') return '/';
  if (pathname.endsWith('/index.html')) pathname = pathname.slice(0, -'/index.html'.length) || '/';
  else if (pathname.endsWith('.html')) pathname = pathname.slice(0, -'.html'.length) || '/';
  if (pathname.length > 1 && pathname.endsWith('/')) pathname = pathname.slice(0, -1);
  return pathname;
}

export function publicPathname(value: string) {
  const pathname = normalizePublicPathname(value);
  if (pathname === '/') return '/';
  if (STATIC_ENTRYPOINTS.has(pathname) || /^\/(evaluate|events|editions|study)\/[^/]+$/.test(pathname)) return `${pathname}.html`;
  return pathname;
}

export function publicHref(to: string) {
  const base = 'https://mkthot.invalid';
  const url = new URL(to, base);
  if (url.origin !== base) return to;
  url.pathname = `${basePrefix()}${publicPathname(url.pathname)}`;
  return `${url.pathname}${url.search}${url.hash}`;
}

export function routeKey(pathname: string, search = '') {
  return `${normalizePublicPathname(pathname)}${search}`;
}

export function locationRouteKey() {
  return routeKey(window.location.pathname, window.location.search);
}

export function readLocation(): Route {
  return { pathname: normalizePublicPathname(window.location.pathname), search: window.location.search };
}

function emit() {
  current = readLocation();
  for (const listener of listeners) listener();
}

export function navigate(to: string) {
  const next = new URL(to, window.location.origin);
  if (next.origin !== window.location.origin) return false;
  const nextPathname = normalizePublicPathname(next.pathname);
  const pathnameChanged = nextPathname !== current.pathname;
  scrollByPath.set(`${current.pathname}${current.search}`, window.scrollY);
  window.history.pushState({}, '', publicHref(`${next.pathname}${next.search}${next.hash}`));
  emit();
  if (pathnameChanged) window.scrollTo({ top: 0 });
  return true;
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

export function useRoute(): Route {
  return useSyncExternalStore(subscribe, () => current, () => current);
}

export function usePopstate() {
  useEffect(() => {
    const onPop = () => {
      emit();
      const saved = scrollByPath.get(`${current.pathname}${current.search}`);
      window.scrollTo({ top: saved ?? 0 });
    };
    window.addEventListener('popstate', onPop);
    return () => window.removeEventListener('popstate', onPop);
  }, []);
}

export function rememberScroll(key: string) {
  scrollByPath.set(key, window.scrollY);
}

export function restoreScroll(key: string) {
  const saved = scrollByPath.get(key);
  if (typeof saved === 'number') window.scrollTo({ top: saved });
}

type LinkProps = Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href'> & { to: string; children: ReactNode };

// 保留原生链接语义：中键、Cmd/Ctrl/Shift 与新窗口交给浏览器。
export function Link({ to, children, ...rest }: LinkProps) {
  const href = publicHref(to);
  return (
    <a
      href={href}
      onClick={(event) => {
        if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        if (rest.target && rest.target !== '_self') return;
        const url = new URL(href, window.location.origin);
        if (url.origin !== window.location.origin) return;
        event.preventDefault();
        navigate(to);
      }}
      {...rest}
    >
      {children}
    </a>
  );
}
