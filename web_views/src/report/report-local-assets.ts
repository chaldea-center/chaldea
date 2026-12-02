import { AtlasRequests } from '../network/atlas-requests';

interface PendingRequest {
  parts: string[];
  resolve: (data: string | undefined) => void;
  timer: number;
}

declare global {
  interface Window {
    ChaldeaAssets?: { postMessage(message: string): void };
    __chaldeaAssets?: {
      chunk(id: number, part: string): void;
      finish(id: number): void;
      miss(id: number): void;
    };
  }
}

/**
 * Reads Atlas images from the App's icon cache through the native
 * `ChaldeaAssets` channel. Browsers do not provide the channel, so callers
 * must keep the network request as fallback.
 */
export class ReportLocalAssets {
  private static readonly timeoutMs = 5000;
  private static readonly pending = new Map<number, PendingRequest>();
  private static nextId = 1;

  private static get channel() {
    return window.ChaldeaAssets;
  }

  static resolve(url: string): Promise<string | undefined> {
    const channel = this.channel;
    if (!channel || !AtlasRequests.isAssetUrl(url)) return Promise.resolve(undefined);
    this.install();
    const id = this.nextId++;
    return new Promise((resolve) => {
      const timer = window.setTimeout(() => {
        this.pending.delete(id);
        resolve(undefined);
      }, this.timeoutMs);
      this.pending.set(id, { parts: [], resolve, timer });
      try {
        channel.postMessage(JSON.stringify({ id, url }));
      } catch {
        window.clearTimeout(timer);
        this.pending.delete(id);
        resolve(undefined);
      }
    });
  }

  private static install() {
    if (window.__chaldeaAssets) return;
    window.__chaldeaAssets = {
      chunk: (id, part) => { this.pending.get(id)?.parts.push(part); },
      finish: (id) => {
        const request = this.take(id);
        request?.resolve(request.parts.length ? request.parts.join('') : undefined);
      },
      miss: (id) => this.take(id)?.resolve(undefined),
    };
  }

  private static take(id: number) {
    const request = this.pending.get(id);
    if (!request) return undefined;
    window.clearTimeout(request.timer);
    this.pending.delete(id);
    return request;
  }
}
