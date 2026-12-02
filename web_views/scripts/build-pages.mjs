import { log } from 'node:console';
import { existsSync } from 'node:fs';
import { mkdir, mkdtemp, readdir, rename, rm } from 'node:fs/promises';
import { join, relative } from 'node:path';
import { fileURLToPath, URL } from 'node:url';
import { build } from 'vite';
import { CopyArtifacts } from './copy-artifacts.mjs';
import { ReportMessageExport } from './export-messages.mjs';

class BuildPages {
  static async run(requestedPages) {
    const project = fileURLToPath(new URL('../', import.meta.url));
    const pagesDir = join(project, 'src/pages');
    const entries = await readdir(pagesDir, { withFileTypes: true });
    const availablePages = entries
      .filter((entry) => entry.isDirectory() && existsSync(join(pagesDir, entry.name, 'index.html')))
      .map((entry) => entry.name)
      .sort();
    const withExample = requestedPages.length === 1 && requestedPages[0] === '--example';
    const pageNames = withExample ? ['chaldea-report'] : requestedPages;
    const pages = pageNames.length ? [...new Set(pageNames)] : availablePages;

    for (const page of pages) {
      if (!availablePages.includes(page)) {
        throw new Error(`Unknown page: ${page}. Available pages: ${availablePages.join(', ')}`);
      }
    }

    await ReportMessageExport.run();

    const dist = join(project, 'dist');
    await mkdir(dist, { recursive: true });
    const staging = await mkdtemp(join(dist, '.build-'));

    try {
      for (const page of pages) {
        const outDir = join(staging, page);
        await build({
          root: join(pagesDir, page),
          configFile: join(project, 'vite.config.ts'),
          mode: withExample ? 'example' : 'production',
          build: { outDir, emptyOutDir: true },
        });

        const files = await readdir(outDir);
        if (files.length !== 1 || files[0] !== 'index.html') {
          throw new Error(`${page} did not build to a single HTML file`);
        }
      }

      for (const page of pages) {
        const artifact = join(dist, withExample ? `${page}.example.html` : `${page}.html`);
        await rename(join(staging, page, 'index.html'), artifact);
        if (page === 'chaldea-report' && !withExample) {
          const copied = await CopyArtifacts.copyReport(artifact);
          log(`Copied ${relative(project, artifact)} -> ${relative(project, copied)}`);
        }
      }
    } finally {
      await rm(staging, { recursive: true, force: true });
    }
  }
}

await BuildPages.run(process.argv.slice(2));
