import { flushSync } from 'react-dom';
import type { ReportApp } from '../../report/report-app';
import type { ReportImages } from '../../report/report-images';
import { ReportShare } from '../../report/report-share';

interface CaptureRequest {
  id: number;
  status: 'pending' | 'ready' | 'failed';
  base64: string;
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
    if (ReportShare.injectedPayload(document)) {
      Object.assign(window, { chaldeaReportCapture: new ReportCapture(currentReport) });
    }
  }

  start(id: number, pixelRatio: number, useFlatSvg = false, useVectorSvg = false) {
    if (this.rendering) return 'busy';
    const target = document.getElementById('app');
    const report = this.currentReport();
    const images = report?.images;
    if (!report || !images || !target?.querySelector('main.report-root > footer')) return 'not-ready';

    const request: CaptureRequest = { id, status: 'pending', base64: '' };
    this.active = request;
    this.rendering = true;
    void this.render(target, pixelRatio, useFlatSvg, useVectorSvg, report, images, request).then((base64) => {
      request.base64 = base64;
      request.status = 'ready';
    }, (error: unknown) => {
      if (this.active === request) {
        // A WebView error stack can include the entire injected document as a data URL.
        console.error('Unable to export the report image', error instanceof Error ? error.name : 'UnknownError');
      }
      request.status = 'failed';
    }).finally(() => { this.rendering = false; });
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
      ? request.base64.slice(offset, offset + ReportCapture.chunkLength) : '';
  }

  clear(id: number) {
    if (this.active?.id === id) this.active = undefined;
  }

  private async render(
    target: HTMLElement, pixelRatio: number, useFlatSvg: boolean, useVectorSvg: boolean,
    report: ReportApp, images: ReportImages, request: CaptureRequest,
  ) {
    try {
      flushSync(() => report.setCaptureLocked(true));
      await images.waitUntilReady(ReportCapture.imageWaitMs);
      if (this.active !== request || this.currentReport()?.images !== images) throw new Error('The report was replaced');
      // Commit the image snapshot before SnapDOM reads the report DOM and its computed backgrounds.
      flushSync(() => images.freeze());
      return await ReportCapture.rasterize(target, pixelRatio, useFlatSvg, useVectorSvg);
    } finally {
      images.resume();
      if (this.currentReport() === report) report.setCaptureLocked(false);
    }
  }

  private static async rasterize(target: HTMLElement, pixelRatio: number, useFlatSvg: boolean, useVectorSvg: boolean) {
    const { snapdom } = await import('@zumer/snapdom');
    const bounds = target.getBoundingClientRect();
    const width = Math.ceil(bounds.width);
    const height = Math.ceil(bounds.height);
    if (width <= 0 || height <= 0) throw new Error('The report has no capture area');

    const backgroundColor = ReportCapture.backgroundColor();
    const capture = await snapdom(target, {
      backgroundColor,
      exclude: '.preview-controls',
      excludeMode: 'remove',
      outerShadows: false,
      embedFonts: false,
      plugins: [{
        name: 'report-masthead',
        beforeRender: ({ clone }) => {
          const masthead = clone?.querySelector<HTMLElement>('main > header');
          if (masthead) masthead.style.gridTemplateColumns = 'minmax(0, 1fr) auto';
        },
      }],
    });
    // Keep the capture for retries; SnapDOM only re-rasterizes on each call.
    const svg = useFlatSvg ? await capture.toBlob({ format: 'svg' }) : undefined;
    const targetDpr = Math.min(pixelRatio, ReportCapture.maxEdge / width, ReportCapture.maxEdge / height,
      Math.sqrt(ReportCapture.maxPixels / (width * height)));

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
          return ReportCapture.encode(canvas);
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
    size: { width: number; height: number }, backgroundColor: string,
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
        const scaled = svg.replace(/zoom\s*:\s*([\d.]+)\s*!important/g,
          'transform:scale($1);transform-origin:0 0');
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
