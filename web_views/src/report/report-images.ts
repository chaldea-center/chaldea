import { createContext } from 'react';
import { AtlasRequests } from '../network/atlas-requests';
import { ReportLocalAssets } from './report-local-assets';
import { ReportData } from './report-data';

interface ImageEntry {
  url: string;
  priority: number;
  state: 'queued' | 'loading' | 'ready' | 'failed';
  data?: string;
  request?: AbortController;
}

interface ImageSubscription {
  primary?: ImageEntry;
  fallback?: ImageEntry;
  update: () => void;
}

export class ReportImages {
  static readonly context = createContext<ReportImages | undefined>(undefined);
  private static readonly concurrency = 8;
  private static readonly requestTimeoutMs = 30_000;

  private readonly entries = new Map<string, ImageEntry>();
  private readonly subscriptions = new Set<ImageSubscription>();
  private readonly waiters = new Set<() => void>();
  private loading = 0;
  private disposed = false;
  private frozen?: ReadonlyMap<string, string>;

  constructor(private readonly atlas = AtlasRequests.fromDocument(document)) {}

  subscribe(src: string | undefined, fallback: string | undefined, eager: boolean, update: () => void) {
    const primary = this.enqueue(src, eager ? 0 : 1);
    const secondary = this.enqueue(fallback, primary ? 2 : eager ? 0 : 1);
    const subscription = { primary, fallback: secondary, update };
    this.subscriptions.add(subscription);
    queueMicrotask(() => this.pump());
    return () => {
      this.subscriptions.delete(subscription);
      queueMicrotask(() => this.checkWaiters());
    };
  }

  resolve(src: string | undefined, fallback: string | undefined) {
    const primary = ReportData.imageUrl(src);
    const secondary = ReportData.imageUrl(fallback);
    const entry = primary ? this.entries.get(primary) : undefined;
    if (this.frozen) {
      const data = primary && this.frozen.get(primary);
      return data
        ? { data, usedFallback: false }
        : { data: secondary && this.frozen.get(secondary), usedFallback: true };
    }
    if (primary && entry?.state !== 'failed') return { data: entry?.data, usedFallback: false };
    return { data: secondary ? this.entries.get(secondary)?.data : undefined, usedFallback: true };
  }

  waitUntilReady(timeoutMs: number) {
    if (this.isReady()) return Promise.resolve();
    return new Promise<void>((resolve) => {
      const finish = () => {
        clearTimeout(timer);
        this.waiters.delete(check);
        resolve();
      };
      const check = () => {
        if (this.isReady()) finish();
      };
      const timer = setTimeout(finish, timeoutMs);
      this.waiters.add(check);
    });
  }

  freeze() {
    // Capture from a stable image set while pending requests continue in the background.
    const snapshot = new Map<string, string>();
    for (const [url, entry] of this.entries) {
      if (entry.data) snapshot.set(url, entry.data);
    }
    this.frozen = snapshot;
    this.updateAll();
  }

  resume() {
    this.frozen = undefined;
    this.updateAll();
  }

  dispose() {
    this.disposed = true;
    for (const entry of this.entries.values()) entry.request?.abort();
    this.entries.clear();
    this.subscriptions.clear();
    this.frozen = undefined;
    this.checkWaiters();
  }

  private enqueue(value: string | undefined, priority: number) {
    const url = ReportData.imageUrl(value);
    if (!url) return undefined;
    const existing = this.entries.get(url);
    if (existing) {
      existing.priority = Math.min(existing.priority, priority);
      return existing;
    }
    const entry: ImageEntry = { url, priority, state: 'queued' };
    this.entries.set(url, entry);
    return entry;
  }

  private isReady() {
    for (const { primary, fallback } of this.subscriptions) {
      if (primary?.state === 'ready') continue;
      if (primary && primary.state !== 'failed') return false;
      if (fallback && fallback.state !== 'ready' && fallback.state !== 'failed') return false;
    }
    return true;
  }

  private checkWaiters() {
    for (const check of this.waiters) check();
  }

  private updateAll() {
    for (const { update } of this.subscriptions) update();
  }

  private pump() {
    if (this.disposed || this.loading >= ReportImages.concurrency) return;
    const queued = [...this.entries.values()]
      .filter((entry) => entry.state === 'queued')
      .sort((a, b) => a.priority - b.priority);
    for (const entry of queued.slice(0, ReportImages.concurrency - this.loading)) {
      this.loading++;
      entry.state = 'loading';
      void this.load(entry);
    }
  }

  private async load(entry: ImageEntry) {
    const request = new AbortController();
    entry.request = request;
    const timer = setTimeout(() => request.abort(), ReportImages.requestTimeoutMs);
    try {
      // The App serves cached Atlas files through the native bridge; browsers
      // have no bridge and keep the original network path.
      let data = await ReportLocalAssets.resolve(entry.url);
      if (!data || !(await ReportImages.decode(data))) {
        if (request.signal.aborted) throw request.signal.reason;
        data = await this.download(entry.url, request.signal);
        if (!(await ReportImages.decode(data))) throw new Error('Invalid image data');
      }
      if (request.signal.aborted) throw request.signal.reason;
      entry.data = data;
      entry.state = 'ready';
    } catch {
      entry.state = 'failed';
    } finally {
      clearTimeout(timer);
      entry.request = undefined;
      this.loading--;
      if (!this.disposed) {
        for (const { primary, fallback, update } of this.subscriptions) {
          if (entry === primary && entry.state === 'failed' && fallback) {
            fallback.priority = Math.min(fallback.priority, entry.priority);
          }
          if (!this.frozen && (entry === primary || entry === fallback)) update();
        }
        this.checkWaiters();
        this.pump();
      }
    }
  }

  private async download(url: string, signal: AbortSignal) {
    const response = await fetch(this.atlas.requestUrl(url), {
      signal,
      credentials: 'omit',
      referrerPolicy: 'no-referrer',
    });
    if (!response.ok) throw new Error('Image request failed');
    const blob = await response.blob();
    if (!blob.type.startsWith('image/') || !blob.size) throw new Error('Invalid image response');
    return new Promise<string>((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () =>
        typeof reader.result === 'string' ? resolve(reader.result) : reject(new Error('Invalid image data'));
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(blob);
    });
  }

  private static async decode(data: string) {
    const image = new Image();
    image.src = data;
    try {
      await image.decode();
      return true;
    } catch {
      return false;
    }
  }
}
