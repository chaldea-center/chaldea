import { createRoot } from 'react-dom/client';
import { ReportApp } from '../../report/report-app';
import { ReportGallery } from '../../report/report-gallery';
import '../chaldea-report/report-layout.css';
import '../chaldea-report/report-notices.css';

createRoot(document.getElementById('app') ?? document.body).render(<ReportApp view={ReportGallery} />);
