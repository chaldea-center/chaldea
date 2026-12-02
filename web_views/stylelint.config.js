export default {
  extends: ['stylelint-config-standard'],
  rules: {
    'media-feature-range-notation': 'prefix',
    'declaration-no-important': true,
    'color-no-hex': true,
    'color-named': 'never',
    'declaration-property-value-disallowed-list': {
      '/.*/': [
        '/\\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color|color-mix|light-dark|device-cmyk)\\(/',
      ],
    },
  },
  overrides: [
    {
      files: ['src/**/*.module.css'],
      rules: {
        'selector-pseudo-class-no-unknown': [true, { ignorePseudoClasses: ['global'] }],
      },
    },
    {
      files: ['src/pages/chaldea-report/report-layout.css'],
      rules: {
        // Each report layout layers its overrides over the shared primitives.
        'no-descending-specificity': null,
        'no-duplicate-selectors': null,
      },
    },
    {
      files: ['src/tokens/tokens.css', 'src/**/page-theme.css'],
      rules: {
        'color-no-hex': null,
        'color-named': null,
        'declaration-property-value-disallowed-list': null,
      },
    },
    {
      files: ['src/tokens/tokens.css'],
      rules: {
        'custom-property-empty-line-before': null,
        'value-keyword-case': ['lower', { ignoreKeywords: ['BlinkMacSystemFont', 'Georgia'] }],
      },
    },
  ],
};
