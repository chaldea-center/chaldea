import js from '@eslint/js';
import tseslint from 'typescript-eslint';

export default [
  { ignores: ['archive/**', 'dist/**', 'fixtures/**', 'src/i18n/generated/**'] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: ['scripts/*.mjs'],
    languageOptions: {
      globals: { process: 'readonly' },
    },
  },
];
