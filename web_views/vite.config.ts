import { execFileSync } from 'node:child_process';
import { basename, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';
import { viteSingleFile } from 'vite-plugin-singlefile';

export default defineConfig({
  base: './',
  publicDir: false,
  plugins: [
    {
      name: 'chaldea-message-export',
      apply: 'serve',
      configureServer(server) {
        const script = fileURLToPath(new URL('./scripts/export-messages.mjs', import.meta.url));
        const arbDir = fileURLToPath(new URL('../lib/l10n', import.meta.url));
        const webDir = fileURLToPath(new URL('./src/i18n/messages', import.meta.url));
        const exportMessages = () => execFileSync(process.execPath, [script], { stdio: 'inherit' });
        exportMessages();

        server.watcher.add(arbDir);
        const refreshMessages = (file: string) => {
          const folder = dirname(file);
          const name = basename(file);
          if (!(folder === arbDir && /^intl_.*\.arb$/.test(name)) && !(folder === webDir && name.endsWith('.json')))
            return;
          try {
            exportMessages();
          } catch {
            server.config.logger.error('Unable to update Web messages. Fix the source file and save it again.');
          }
        };
        server.watcher.on('change', refreshMessages);
      },
    },
    react(),
    viteSingleFile({ useRecommendedBuildConfig: false }),
  ],
  server: {
    fs: {
      deny: [
        '.env',
        '.env.*',
        '*.{crt,pem,key,p12,pfx,cer,der}',
        '.npmrc',
        '.yarnrc.yml',
        '**/.git/**',
        '**/fixtures/source/**',
      ],
    },
  },
  build: {
    target: ['chrome102', 'edge102', 'firefox102', 'safari15.4', 'ios15.4'],
    assetsInlineLimit: Number.MAX_SAFE_INTEGER,
    cssCodeSplit: false,
    modulePreload: false,
    sourcemap: false,
    rolldownOptions: { output: { codeSplitting: false } },
  },
});
