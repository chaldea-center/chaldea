import type { ChaldeaReport } from '../types/chaldea-report';
import { ReportData } from './report-data';

export class ReportShareError extends Error {
  readonly reason: 'version' | 'browser' | 'link';

  constructor(reason: ReportShareError['reason']) {
    super(reason);
    this.reason = reason;
  }
}

export class ReportShare {
  private static readonly page = 'chaldea-report';
  private static readonly version = '1';
  private static readonly maxJsonBytes = 32768;
  private static readonly maxLegacyUrlLength = 4096;
  // Public keys mirrored by Dart's ReportShareCodec. Keep old keys for previously generated links.
  private static readonly keys = new Map([['k1', '5c2d59e68747cd734785aa9737284efcb6c63817fe5e3695e2027e70fa72dba7']]);

  static async decode(url: URL): Promise<ChaldeaReport> {
    const canonicalPath = `/view/${this.page}/`;
    const fallbackPath = `/view/${this.page}.html`;
    if (
      url.pathname !== canonicalPath &&
      url.pathname !== fallbackPath &&
      !(import.meta.env?.DEV && url.pathname === `/src/pages/${this.page}/`)
    ) {
      throw new ReportShareError('link');
    }
    const fragment = url.hash.slice(1);
    // A legacy link keeps the same budget when moved to the mirror or the file path.
    const canonicalUrl = new URL(url);
    if (url.hostname === 'cn.chaldea.center') canonicalUrl.hostname = 'chaldea.center';
    if (url.pathname === fallbackPath) canonicalUrl.pathname = canonicalPath;
    if (canonicalUrl.href.length > this.maxLegacyUrlLength || fragment.split('&').length !== 3) {
      throw new ReportShareError('link');
    }
    const params = new URLSearchParams(fragment);
    const version = params.get('v');
    const kid = params.get('kid');
    const data = params.get('d');
    const keyHex = kid === null ? undefined : this.keys.get(kid);
    if (!version || !kid || !data || !keyHex) throw new ReportShareError('link');
    if (version !== this.version) throw new ReportShareError('version');
    if (!globalThis.crypto?.subtle || typeof DecompressionStream === 'undefined') throw new ReportShareError('browser');

    try {
      const bytes = this.base64(data);
      if (bytes.length <= 28) throw new Error('Incomplete report data');
      const keyBytes = Uint8Array.from(keyHex.match(/../g) ?? [], (part) => Number.parseInt(part, 16));
      const key = await crypto.subtle.importKey('raw', keyBytes, 'AES-GCM', false, ['decrypt']);
      const compressed = await crypto.subtle.decrypt(
        {
          name: 'AES-GCM',
          iv: bytes.subarray(0, 12),
          tagLength: 128,
          additionalData: new TextEncoder().encode(`chaldea|v=${version}|kid=${kid}|page=${this.page}`),
        },
        key,
        bytes.subarray(12),
      );

      const reader = new Blob([compressed]).stream().pipeThrough(new DecompressionStream('gzip')).getReader();
      const json = new Uint8Array(this.maxJsonBytes);
      let size = 0;
      try {
        for (;;) {
          const { done, value } = await reader.read();
          if (done) break;
          if (size + value.byteLength > json.byteLength) throw new Error('Report JSON is too large');
          json.set(value, size);
          size += value.byteLength;
        }
      } finally {
        await reader.cancel().catch(() => undefined);
        reader.releaseLock();
      }
      return this.parse(json.subarray(0, size));
    } catch {
      throw new ReportShareError('link');
    }
  }

  static readInjected(encoded: string): ChaldeaReport {
    if (encoded.length > 2_666_668) throw new Error('Injected report is too large');
    return this.parse(this.base64(encoded.replace(/=+$/, '')));
  }

  static injectedPayload(document: Document): string | undefined {
    const encoded = document.getElementById('chaldea-payload')?.textContent?.trim();
    return encoded && !/^__[A-Z0-9_]+__$/.test(encoded) ? encoded : undefined;
  }

  private static parse(bytes: Uint8Array): ChaldeaReport {
    return ReportData.parse(JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes)));
  }

  private static base64(value: string): Uint8Array<ArrayBuffer> {
    if (!/^[\w-]+$/.test(value)) throw new Error('Invalid base64url');
    const encoded = value.replace(/-/g, '+').replace(/_/g, '/');
    const binary = atob(encoded);
    if (btoa(binary).replace(/=+$/, '') !== encoded) throw new Error('Invalid base64url');
    return Uint8Array.from(binary, (char) => char.charCodeAt(0));
  }
}
