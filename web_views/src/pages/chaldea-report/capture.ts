import { flushSync } from 'react-dom';
import type { ReportApp } from '../../report/report-app';
import type { ReportImages } from '../../report/report-images';
import { ReportShare } from '../../report/report-share';
import type { ReportText } from '../../report/report-text';

interface CaptureRequest {
  id: number;
  status: 'pending' | 'ready' | 'failed';
  base64: string;
}

interface CaptureSource {
  target: HTMLElement;
  report: ReportApp;
  images: ReportImages;
}

// Scales #app visually when a wider preset layout is shown in a narrower
// WebView. Kept top-level by explicit user approval; callers are
// ReportCapture.install (window.chaldeaReportSetPreviewScale) and ReportCapture.render.
class ReportPreviewScale {
  private static readonly unitScale = 0.9999;
  private static zoom = 1;
  private static applied = false;
  private static suspended = false;
  private static pendingZoom?: number;
  private static app?: HTMLElement;
  private static clip?: HTMLDivElement;
  private static observer?: ResizeObserver;

  private static readonly resetClipScroll = () => {
    const clip = ReportPreviewScale.clip;
    if (!clip) return;
    if (clip.scrollTop !== 0) clip.scrollTop = 0;
    if (clip.scrollLeft !== 0) clip.scrollLeft = 0;
  };

  static appRoot(): HTMLElement | null {
    return document.getElementById('app');
  }

  static set(zoom: number): boolean {
    const value = Number.isFinite(zoom) && zoom > 0 ? Math.min(zoom, 1) : 1;
    if (this.suspended) {
      this.pendingZoom = value;
      return true;
    }
    return this.apply(value);
  }

  static suspend(): number | undefined {
    this.pendingZoom = undefined;
    this.suspended = true;
    if (!this.app || !this.clip) return undefined;
    const scrollY = window.scrollY;
    this.observer?.disconnect();
    this.observer = undefined;
    this.app.style.removeProperty('transform');
    this.app.style.removeProperty('transform-origin');
    this.clip.style.height = '';
    return scrollY;
  }

  static resume(scrollY?: number) {
    const value = this.pendingZoom ?? this.zoom;
    this.pendingZoom = undefined;
    this.suspended = false;
    this.apply(value);
    if (scrollY !== undefined) window.scrollTo(0, scrollY);
  }

  // Returns false when #app is not mounted so Dart can retry instead of caching the scale.
  private static apply(value: number): boolean {
    const app = ReportPreviewScale.appRoot();
    if (!app) return false;
    this.zoom = value;
    if (value >= ReportPreviewScale.unitScale) {
      this.clear();
      return true;
    }
    // CSS zoom cannot shrink text below WebKit's minimum logical font size, so
    // use transform: scale() for uniform visual scaling instead.
    if (!this.clip || this.app !== app || !this.clip.contains(app)) {
      this.observer?.disconnect();
      this.observer = undefined;
      const clip = document.createElement('div');
      clip.id = 'chaldea-preview-clip';
      // overflow: clip is not a scroll container; hidden + scroll reset is the
      // fallback for older WebKit versions without overflow: clip.
      clip.style.cssText = 'width:100%;overflow:hidden;overflow:clip;';
      app.parentNode?.insertBefore(clip, app);
      clip.appendChild(app);
      clip.addEventListener('scroll', ReportPreviewScale.resetClipScroll, { passive: true });
      this.clip = clip;
      this.app = app;
    }
    app.style.setProperty('transform-origin', 'top left');
    app.style.setProperty('transform', `scale(${value})`);
    if (!this.observer) {
      this.observer = new ResizeObserver(() => ReportPreviewScale.updateHeight());
      this.observer.observe(app);
    }
    this.updateHeight();
    this.applied = true;
    return true;
  }

  private static clear() {
    this.observer?.disconnect();
    this.observer = undefined;
    if (this.app && this.clip) {
      this.app.style.removeProperty('transform');
      this.app.style.removeProperty('transform-origin');
      this.clip.removeEventListener('scroll', ReportPreviewScale.resetClipScroll);
      const parent = this.clip.parentNode;
      if (parent) {
        parent.insertBefore(this.app, this.clip);
        this.clip.remove();
      }
    }
    this.app = undefined;
    this.clip = undefined;
    this.applied = false;
  }

  private static updateHeight() {
    const app = this.app;
    const clip = this.clip;
    if (!app || !clip || this.zoom >= ReportPreviewScale.unitScale) return;
    clip.style.height = `${Math.ceil(app.scrollHeight * this.zoom)}px`;
  }
}

export class ReportCapture {
  // SnapDOM guards Safari canvases at 16384px per side; the area budget matches
  // the documented iOS canvas limit instead of the 4096px legacy WebKit edge.
  private static readonly maxEdge = 16_384;
  private static readonly maxPixels = 16_000_000;
  private static readonly maxImageBytes = 20 * 1024 * 1024;
  private static readonly jpegQuality = 0.92;
  private static readonly chunkLength = 256 * 1024;
  private static readonly imageWaitMs = 8000;

  private active?: CaptureRequest;
  private rendering = false;

  private constructor(private readonly currentReport: () => ReportApp | null) {}

  static install(currentReport: () => ReportApp | null) {
    const capture = new ReportCapture(currentReport);
    Object.assign(window, { chaldeaReportSetPreviewScale: (zoom: number) => ReportPreviewScale.set(zoom) });
    if (ReportShare.injectedPayload(document)) {
      Object.assign(window, { chaldeaReportCapture: capture });
      return undefined;
    }
    return (text: ReportText) => capture.openPreview(text);
  }

  private source(): CaptureSource | undefined {
    const target = ReportPreviewScale.appRoot();
    const report = this.currentReport();
    const images = report?.images;
    if (report && images && target?.querySelector('main.report-root > footer')) return { target, report, images };
  }

  start(id: number, pixelRatio: number, useFlatSvg = false, useVectorSvg = false) {
    if (this.rendering) return 'busy';
    const source = this.source();
    if (!source) return 'not-ready';

    const request: CaptureRequest = { id, status: 'pending', base64: '' };
    this.active = request;
    void this.render(source, pixelRatio, ReportCapture.encode, useFlatSvg, useVectorSvg, request).then(
      (base64) => {
        request.base64 = base64;
        request.status = 'ready';
      },
      (error: unknown) => {
        if (this.active === request) {
          // A WebView error stack can include the entire injected document as a data URL.
          console.error('Unable to export the report image', error instanceof Error ? error.name : 'UnknownError');
        }
        request.status = 'failed';
      },
    );
    return 'started';
  }

  status(id: number) {
    const request = this.active;
    if (request?.id !== id) return 'unavailable';
    return request.status === 'ready' ? `ready:${request.base64.length}` : request.status;
  }

  read(id: number, offset: number) {
    const request = this.active;
    return request?.id === id && request.status === 'ready'
      ? request.base64.slice(offset, offset + ReportCapture.chunkLength)
      : '';
  }

  clear(id: number) {
    if (this.active?.id === id) this.active = undefined;
  }

  private async openPreview(text: ReportText): Promise<File | undefined> {
    const source = this.source();
    if (!source || this.rendering) throw new Error('The report is unavailable');

    // Reserve the tab in the click handler while transient user activation is available.
    const preview = window.open('', '_blank') as (Window & typeof globalThis) | null;
    const page = preview?.document;
    const status = page?.createElement('p');
    if (preview && page && status) {
      preview.opener = null;
      page.title = text.copy.screenshots;
      page.documentElement.lang = text.locale;
      const viewport = page.createElement('meta');
      viewport.name = 'viewport';
      viewport.content = 'width=device-width, initial-scale=1';
      const style = page.createElement('style');
      style.textContent =
        'body{margin:0;background:Canvas;color:CanvasText;font:1rem system-ui,sans-serif}' +
        'nav,p{padding:1rem;text-align:center}nav{position:sticky;top:0;background:Canvas}' +
        'img{display:block;margin-inline:auto;max-width:100%;height:auto}';
      page.head.append(viewport, style);
      status.setAttribute('role', 'status');
      status.textContent = `${text.copy.screenshots}…`;
      page.body.append(status);
    }

    let jpeg: Blob;
    try {
      // The SVG route preserves the reported pixel ratio on browsers that ignore CSS zoom in foreignObject.
      jpeg = await this.render(source, window.devicePixelRatio || 1, ReportCapture.encodeBlob, false, true);
    } catch (error) {
      if (status) status.textContent = `${text.copy.screenshots} · ${text.copy.failed}`;
      throw error;
    }
    const file = new File([jpeg], 'fgo-chaldea-report-web.jpg', { type: jpeg.type });
    if (!preview || !page || preview.closed) return file;
    try {
      if (preview.document !== page) return file;
      // The preview owns its URL so closing the report tab leaves saving available.
      const url = preview.URL.createObjectURL(file);
      const image = page.createElement('img');
      image.src = url;
      image.alt = text.copy.chaldea_report_title;
      const download = page.createElement('a');
      download.href = url;
      download.download = file.name;
      download.textContent = text.copy.download;
      const actions = page.createElement('nav');
      actions.append(download);
      page.body.replaceChildren(actions, image);
    } catch {
      return file;
    }
  }

  private async render<Result>(
    { target, report, images }: CaptureSource,
    pixelRatio: number,
    encode: (canvas: HTMLCanvasElement) => Result | Promise<Result>,
    useFlatSvg: boolean,
    useVectorSvg: boolean,
    request?: CaptureRequest,
  ) {
    this.rendering = true;
    const scrollY = ReportPreviewScale.suspend();
    try {
      flushSync(() => report.setCaptureLocked(true));
      await images.waitUntilReady(ReportCapture.imageWaitMs);
      if ((request && this.active !== request) || this.currentReport()?.images !== images)
        throw new Error('The report was replaced');
      // Commit the image snapshot before SnapDOM reads the report DOM and its computed backgrounds.
      flushSync(() => images.freeze());
      return await ReportCapture.rasterize(target, pixelRatio, useFlatSvg, useVectorSvg, encode);
    } finally {
      images.resume();
      ReportPreviewScale.resume(scrollY);
      if (this.currentReport() === report) report.setCaptureLocked(false);
      this.rendering = false;
    }
  }

  private static async rasterize<Result>(
    target: HTMLElement,
    pixelRatio: number,
    useFlatSvg: boolean,
    useVectorSvg: boolean,
    encode: (canvas: HTMLCanvasElement) => Result | Promise<Result>,
  ) {
    const { snapdom } = await import('@zumer/snapdom');
    const report = target.querySelector<HTMLElement>('main.report-root');
    const masthead = report?.querySelector<HTMLElement>(':scope > header');
    if (!report || !masthead) throw new Error('The report has no masthead');

    const bounds = report.getBoundingClientRect();
    const brandTop =
      masthead.querySelector('.brand')?.getBoundingClientRect().top ?? masthead.getBoundingClientRect().top;
    // 刊头上方留 24 px（含刊头内距），让四角装饰框与刊头之间保有呼吸。
    const trimTop = Math.max(0, Math.floor(brandTop - bounds.top - 24));
    // 导出图按内容盒裁剪（页面 gutter 不进图）：内容四周只留 outer 的纸边，
    // 四角框再从图片边缘内缩 inset。于是「框→图片边缘 = inset」「框→内容 = outer − inset」，
    // 两者都小（约 4–6 px 与 10–13 px），且只随宽度轻微变化，不随页面 gutter 波动。
    const rootStyle = getComputedStyle(report);
    const outer = Math.round(Math.min(20, Math.max(14, bounds.width * 0.014)));
    const inset = Math.round(Math.min(6, Math.max(4, bounds.width * 0.004)));
    const padL = parseFloat(rootStyle.paddingLeft) || 0;
    const padR = parseFloat(rootStyle.paddingRight) || 0;
    const padB = parseFloat(rootStyle.paddingBottom) || 0;
    const width = Math.ceil(bounds.width - padL - padR + outer * 2);
    const height = Math.ceil(bounds.height - trimTop - padB + outer);
    if (width <= 0 || height <= 0) throw new Error('The report has no capture area');

    const backgroundColor = ReportCapture.backgroundColor();
    const accent = getComputedStyle(report).getPropertyValue('--accent').trim();
    const frame = { left: inset, right: width - inset, top: inset, bottom: height - inset };
    const capture = await snapdom(target, {
      backgroundColor,
      clip: { x: bounds.left + padL - outer + window.scrollX, y: bounds.top + window.scrollY + trimTop, width, height },
      exclude: '.preview-controls',
      excludeMode: 'remove',
      outerShadows: false,
      embedFonts: false,
      plugins: [
        {
          name: 'report-masthead',
          beforeRender: ({ clone }) => {
            const masthead = clone?.querySelector<HTMLElement>('main > header');
            if (masthead) {
              masthead.style.display = 'flex';
              masthead.style.flexWrap = 'nowrap';
              masthead.style.justifyContent = 'space-between';
              const date = masthead.querySelector('time');
              if (date) {
                date.style.inlineSize = 'auto';
                date.style.textAlign = 'end';
              }
            }
          },
        },
      ],
    });
    // Keep the capture for retries; SnapDOM only re-rasterizes on each call.
    const svg = useFlatSvg ? await capture.toBlob({ format: 'svg' }) : undefined;
    const targetDpr = Math.min(
      pixelRatio,
      ReportCapture.maxEdge / width,
      ReportCapture.maxEdge / height,
      Math.sqrt(ReportCapture.maxPixels / (width * height)),
    );

    let dpr = targetDpr;
    let failure: unknown;
    for (let attempt = 0; attempt < 3; attempt++) {
      const size = { width: Math.max(1, Math.round(width * dpr)), height: Math.max(1, Math.round(height * dpr)) };
      try {
        const canvas = svg
          ? await ReportCapture.drawFlatSvg(svg, size, backgroundColor)
          : useVectorSvg
            ? await ReportCapture.drawVector(capture, size, backgroundColor)
            : await capture.toCanvas({ dpr });
        try {
          ReportCapture.paintBackground(canvas, backgroundColor);
          ReportCapture.paintFrame(canvas, frame, width, height, accent);
          return await encode(canvas);
        } finally {
          canvas.width = 0;
          canvas.height = 0;
        }
      } catch (error) {
        failure = error;
        dpr *= 0.75;
        if (dpr * height < 1) break;
      }
    }
    throw failure instanceof Error ? failure : new Error('Unable to export the report image');
  }

  private static async drawVector(
    capture: { toSvg(options: { width: number; height: number }): Promise<HTMLImageElement> },
    size: { width: number; height: number },
    backgroundColor: string,
  ) {
    // WebKit rasterizes SnapDOM's SVG at its intrinsic size, so size the SVG to
    // the output instead of upscaling a CSS-pixel raster in the canvas.
    const image = await capture.toSvg(size);
    // SnapDOM scales the page with CSS zoom, which iOS WKWebView ignores inside
    // a foreignObject and leaves the page at CSS size in a much larger image.
    // A transform is honored and keeps the layout width untouched.
    let target = image;
    const source = image.src;
    const comma = source.indexOf(',');
    if (comma > 0 && source.startsWith('data:image/svg')) {
      try {
        const svg = decodeURIComponent(source.slice(comma + 1));
        const scaled = svg.replace(/zoom\s*:\s*([\d.]+)\s*!important/g, 'transform:scale($1);transform-origin:0 0');
        if (scaled !== svg) target = await ReportCapture.loadSvg(scaled);
      } catch {
        // Fall back to SnapDOM's own image if the SVG cannot be rewritten.
      }
    }
    const canvas = document.createElement('canvas');
    canvas.width = size.width;
    canvas.height = size.height;
    const context = canvas.getContext('2d');
    if (!context) throw new Error('Report canvas is unavailable');
    context.fillStyle = backgroundColor;
    context.fillRect(0, 0, size.width, size.height);
    context.drawImage(target, 0, 0, size.width, size.height);
    return canvas;
  }

  private static async loadSvg(svg: string) {
    const image = new Image();
    image.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
    await image.decode();
    return image;
  }

  private static backgroundColor() {
    const value = getComputedStyle(document.body).backgroundColor;
    return !value || value === 'transparent' || value === 'rgba(0, 0, 0, 0)' ? '#ffffff' : value;
  }

  private static paintBackground(canvas: HTMLCanvasElement, backgroundColor: string) {
    // JPEG has no alpha channel; paint the page background behind the captured pixels.
    const context = canvas.getContext('2d');
    if (!context) return;
    context.save();
    context.globalCompositeOperation = 'destination-over';
    context.fillStyle = backgroundColor;
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.restore();
  }

  private static paintFrame(
    canvas: HTMLCanvasElement,
    frame: { left: number; right: number; top: number; bottom: number },
    width: number,
    height: number,
    accent: string,
  ) {
    const context = canvas.getContext('2d');
    if (!context) return;
    const { left, right, top, bottom } = frame;
    const arm = width < 700 ? 27 : 34;
    const ruleWidth = Math.min((right - left) * 0.38, 320);
    const ruleStart = (left + right - ruleWidth) / 2;

    context.save();
    context.scale(canvas.width / width, canvas.height / height);
    context.fillStyle = accent;

    const rule = context.createLinearGradient(ruleStart, 0, ruleStart + ruleWidth, 0);
    rule.addColorStop(0, 'transparent');
    rule.addColorStop(0.26, accent);
    rule.addColorStop(0.74, accent);
    rule.addColorStop(1, 'transparent');
    context.globalAlpha = 0.37;
    context.fillStyle = rule;
    context.fillRect(ruleStart, top, ruleWidth, 1);
    context.fillRect(ruleStart, bottom - 1, ruleWidth, 1);

    for (const x of [left, right]) {
      for (const y of [top, bottom]) {
        context.save();
        context.translate(x, y);
        context.scale(x === left ? 1 : -1, y === top ? 1 : -1);
        context.globalAlpha = 0.66;
        context.fillStyle = accent;
        context.fillRect(0, 0, arm, 2);
        context.fillRect(0, 2, 2, arm - 2);
        context.globalAlpha = 0.48;
        context.fillRect(5, 10, 1, 11);
        context.fillRect(10, 5, 11, 1);
        context.fillRect(arm + 2, 0, 2, 2);
        context.fillRect(0, arm + 2, 2, 2);
        context.globalAlpha = 0.66;
        context.translate(5, 5);
        context.rotate(Math.PI / 4);
        context.fillRect(-1.5, -1.5, 3, 3);
        context.restore();
      }
    }
    context.restore();
  }

  private static encode(canvas: HTMLCanvasElement) {
    // A data URL avoids WebKit's FileReader failing on a canvas blob while offline.
    const data = canvas.toDataURL('image/jpeg', ReportCapture.jpegQuality);
    const prefix = 'data:image/jpeg;base64,';
    const maxLength = prefix.length + Math.ceil(ReportCapture.maxImageBytes / 3) * 4;
    if (!data.startsWith(prefix) || data.length <= prefix.length || data.length > maxLength) {
      throw new Error('The report image is invalid or too large');
    }
    return data.slice(prefix.length);
  }

  private static encodeBlob(canvas: HTMLCanvasElement) {
    return new Promise<Blob>((resolve, reject) => {
      canvas.toBlob(
        (blob) => {
          if (blob?.type === 'image/jpeg' && blob.size > 0 && blob.size <= ReportCapture.maxImageBytes) {
            resolve(blob);
          } else {
            reject(new Error('The report image is invalid or too large'));
          }
        },
        'image/jpeg',
        ReportCapture.jpegQuality,
      );
    });
  }

  private static async drawFlatSvg(svg: Blob, size: { width: number; height: number }, backgroundColor: string) {
    // SnapDOM's standalone SVG removes its internal CSS zoom, which can double positions in Retina WKWebView.
    // A data URL keeps the canvas readable when the injected HTML has an opaque origin.
    const image = new Image();
    image.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(await svg.text())}`;
    await image.decode();

    const canvas = document.createElement('canvas');
    canvas.width = size.width;
    canvas.height = size.height;
    const context = canvas.getContext('2d');
    if (!context) throw new Error('Report canvas is unavailable');
    context.fillStyle = backgroundColor;
    context.fillRect(0, 0, size.width, size.height);
    context.drawImage(image, 0, 0, size.width, size.height);
    return canvas;
  }
}
