# Contributing to Chaldea

## Developing

### Flutter Version

Make sure your flutter version is compatible with the version used in production. Check the deploy workflow for [web](./.github/workflows/deploy-web.yml) and [Github Release](./.github/workflows/deploy-github-release.yml).

### Bundled Report

Before running or building Flutter on a fresh checkout, set up the [Web views toolchain](./web_views/README.md) and run `pnpm --dir web_views run build:report` from the repository root. The command generates the report HTML consumed by Flutter. CI generates the same asset for tests and releases.

### Formatting

```sh
sh ./scripts/format.sh
```

It will sort imports and format dart codes. The line width is 120, configured by `formatter.page_width` in [analysis_options.yaml](./analysis_options.yaml). You might need to configure your IDE with proper settings.

Comments on imports may be messed up because of sorting imports.

### Update Json Models

```sh
sh ./scripts/build_runner.sh
```

Mainly for `JsonSerializable`, build config can be found at [build.yaml](./build.yaml).


## Code Style

### Avoid using `var` and `dynamic`

- [Flutter Style Guide](https://github.com/flutter/flutter/wiki/Style-guide-for-Flutter-repo#avoid-using-var-and-dynamic)

Specified type or `final` is preferred.
