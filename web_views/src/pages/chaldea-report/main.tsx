import { createRef } from 'react';
import { createRoot } from 'react-dom/client';
import { ReportApp } from '../../report/report-app';
import { ReportView } from '../../report/report-view';
import { ReportCapture } from './capture';
import '../chaldea-report/report-layout.css';
import './report-notices.css';
import './report-reading.css';

if (
  typeof AbortController === 'function' &&
  typeof TextDecoder === 'function' &&
  typeof TextEncoder === 'function' &&
  typeof URLSearchParams === 'function' &&
  typeof Array.prototype.at === 'function'
) {
  const report = createRef<ReportApp>();
  const captureRequested = ReportCapture.install(() => report.current);
  const [loadExample] =
    import.meta.env.DEV || import.meta.env.MODE === 'example'
      ? Object.values(
          import.meta.glob<string>('../../../fixtures/chaldea-report.example.json', {
            query: '?raw',
            import: 'default',
          }),
        )
      : [];
  createRoot(document.getElementById('app') ?? document.body).render(
    <ReportApp
      ref={report}
      view={ReportView}
      rememberLayout
      loadExample={loadExample}
      captureRequested={captureRequested}
    />,
  );
}
