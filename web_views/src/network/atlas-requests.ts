import { AssetURL } from '../catalog/asset-url';

interface AtlasProxy {
  api: boolean;
  assets: boolean;
}

export class AtlasRequests {
  static readonly assetHosts = {
    origin: AssetURL.atlasHost,
    proxy: 'static.atlas.chaldea.center',
  } as const;

  private static readonly apiHosts = {
    origin: 'api.atlasacademy.io',
    proxy: 'api.atlas.chaldea.center',
  } as const;

  private readonly proxy: AtlasProxy;

  constructor(proxy: AtlasProxy = { api: false, assets: false }) {
    this.proxy = proxy;
  }

  static fromDocument(document: Document) {
    const flags = document.querySelector<HTMLMetaElement>('meta[name="chaldea-atlas-proxy"]')?.content.split(' ');
    return new AtlasRequests({ api: flags?.includes('api') ?? false, assets: flags?.includes('assets') ?? false });
  }

  static isAssetUrl(value: string) {
    try {
      const url = new URL(value);
      return url.protocol === 'https:' && (url.host === this.assetHosts.origin || url.host === this.assetHosts.proxy);
    } catch {
      return false;
    }
  }

  // Atlas mirrors serve the same paths. Use the origin URL as the identity across both hosts.
  static canonicalAssetUrl(url: URL) {
    if (url.host === this.assetHosts.proxy) url.host = this.assetHosts.origin;
    return url.href;
  }

  requestUrl(value: string) {
    const url = new URL(value);
    if (url.protocol !== 'https:' || url.username || url.password) return value;
    const { assetHosts, apiHosts } = AtlasRequests;
    if (url.host === assetHosts.origin || url.host === assetHosts.proxy) {
      url.host = this.proxy.assets ? assetHosts.proxy : assetHosts.origin;
    } else if (url.host === apiHosts.origin || url.host === apiHosts.proxy) {
      url.host = this.proxy.api ? apiHosts.proxy : apiHosts.origin;
    } else {
      return value;
    }
    return url.href;
  }
}
