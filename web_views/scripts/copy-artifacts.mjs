import { copyFile, mkdir, mkdtemp, rename, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath, URL } from 'node:url';

export class CopyArtifacts {
  static async copyReport(source) {
    const destination = fileURLToPath(new URL('../../res/web/', import.meta.url));
    await mkdir(destination, { recursive: true });
    const staging = await mkdtemp(join(destination, '.copy-'));
    const filename = 'chaldea-report.html';

    try {
      const pending = join(staging, filename);
      await copyFile(source, pending);
      await rename(pending, join(destination, filename));
      return join(destination, filename);
    } finally {
      await rm(staging, { recursive: true, force: true });
    }
  }
}
