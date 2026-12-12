import type { Projection } from './content';

const BASE_URL = ((import.meta as { env?: { BASE_URL?: string } }).env?.BASE_URL ?? '/').replace(/\/?$/, '/');
const PLAIN_URL = `${BASE_URL}data/site-projection.json`;
const COMPRESSED_URL = `${PLAIN_URL}.gz`;

class DownloadFailure extends Error {
  fallbackToPlain: boolean;
  constructor(message: string, fallbackToPlain = false) {
    super(message);
    this.fallbackToPlain = fallbackToPlain;
  }
}

type DownloadOptions = {
  signal?: AbortSignal;
  onRetry?: () => void;
  fetcher?: typeof fetch;
  timeoutMs?: number;
  decompressor?: typeof DecompressionStream | null;
};

// The deadline includes the response body and decoding, not just response headers.
async function attempt(url: string, options: DownloadOptions): Promise<Projection> {
  const controller = new AbortController();
  const external = options.signal;
  let timer: ReturnType<typeof setTimeout>;
  let onAbort: () => void = () => {};
  const interrupted = new Promise<never>((_, reject) => {
    onAbort = () => {
      controller.abort();
      reject(new DOMException('Content request cancelled', 'AbortError'));
    };
    if (external?.aborted) onAbort();
    else external?.addEventListener('abort', onAbort, { once: true });
    timer = setTimeout(() => {
      controller.abort();
      reject(new DownloadFailure('内容下载超时，请检查网络后重试。'));
    }, options.timeoutMs ?? 15_000);
  });

  const read = async () => {
    const response = await (options.fetcher ?? fetch)(url, {
      cache: 'no-cache', signal: controller.signal,
    });
    if (!response.ok) {
      void response.body?.cancel();
      throw new DownloadFailure('内容服务暂时不可用，请稍后重试。', [404, 406, 415].includes(response.status));
    }
    const bytes = await response.arrayBuffer();
    try {
      const signature = new Uint8Array(bytes, 0, Math.min(2, bytes.byteLength));
      let text: string;
      if (signature[0] === 0x1f && signature[1] === 0x8b) {
        const Decompress = options.decompressor;
        if (!Decompress) throw new Error('gzip not supported');
        text = await new Response(new Blob([bytes]).stream().pipeThrough(new Decompress('gzip'))).text();
      } else {
        // Some hosts apply Content-Encoding themselves, so fetch has already decoded it.
        text = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
      }
      const data = JSON.parse(text) as Projection;
      if (!data || !Array.isArray(data.articles) || !Array.isArray(data.batches)
        || data.counts?.total !== data.articles.length) throw new Error('invalid projection');
      return data;
    } catch {
      throw new DownloadFailure('内容没有完整载入，请重新尝试。', true);
    }
  };
  try {
    if (external?.aborted) return await interrupted;
    return await Promise.race([read(), interrupted]);
  } finally {
    clearTimeout(timer!);
    external?.removeEventListener('abort', onAbort);
  }
}

export async function downloadProjection(options: DownloadOptions = {}): Promise<Projection> {
  const decompressor = options.decompressor === undefined
    ? (typeof DecompressionStream === 'function' ? DecompressionStream : null)
    : options.decompressor;
  let url = decompressor ? COMPRESSED_URL : PLAIN_URL;
  for (let index = 0; index < 2; index++) {
    try {
      return await attempt(url, { ...options, decompressor });
    } catch (error) {
      if (options.signal?.aborted) throw error;
      if (index === 1) {
        throw error instanceof DownloadFailure ? error
          : new DownloadFailure('网络连接中断，内容未完整下载。请重新尝试。');
      }
      // Retry a transport failure on the smaller asset; use JSON for unsupported/missing assets.
      if (error instanceof DownloadFailure && error.fallbackToPlain) url = PLAIN_URL;
      options.onRetry?.();
    }
  }
  throw new Error('unreachable');
}
