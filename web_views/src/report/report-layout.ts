declare global {
  interface Window {
    ChaldeaReport?: { postMessage(message: string): void };
    __CHALDEA_PREFS__?: { layout?: string };
  }
}

export class ReportLayouts {
  static readonly ids = ['master-portrait', 'chaldea-star-chart', 'companion-album'] as const;
  private static readonly storageKey = 'chaldea.report.layout';

  static initial(): ReportLayout {
    const injected = window.__CHALDEA_PREFS__?.layout;
    const layout = this.ids.find((id) => id === injected);
    if (layout) return layout;
    try {
      const stored = window.localStorage.getItem(this.storageKey);
      return this.ids.find((id) => id === stored) ?? this.ids[0];
    } catch {
      return this.ids[0];
    }
  }

  static save(layout: ReportLayout) {
    if (window.ChaldeaReport) {
      window.ChaldeaReport.postMessage(JSON.stringify({ type: 'layoutChanged', layout }));
      return;
    }
    try {
      window.localStorage.setItem(this.storageKey, layout);
    } catch {
      // Browsers can disable storage. The current report still uses the selected layout.
    }
  }
}

export type ReportLayout = (typeof ReportLayouts.ids)[number];
