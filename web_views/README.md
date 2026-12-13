# web_views

Web-based read-only and shareable views for a small set of visual pages in Chaldea.
This is a supplement to the Flutter app, not the Flutter web entry point (`web/` at the repository root).

## Purpose

Flutter is not an efficient medium for highly art-directed report pages. This subproject renders
selected pages with web technology so that:

- visual design can iterate faster;
- one artifact can be rendered inside the app and published as a shareable page;
- the native Flutter report remains available alongside the WebView report.

## Scope

- First page: `chaldea-report`. Data comes from the existing Flutter report; layout and visual
  design are rebuilt from scratch.
- The report is account-wide first. Only sections that genuinely have a yearly dimension
  (for example this year's pulls or bond progress) show a current-year highlight; it is not a
  yearly-only report.
- Readers can switch between report layouts that emphasize different parts of the same account.
  Each layout uses the same data and preserves the scope of every metric.
- Preferred primary hue family: **blue**. Exact hue, saturation, and accent colors are decided
  during the design rounds.
- `pnpm run dev` opens the report preview from the development server's root path.
  The preview can load a sanitized local JP account snapshot. See the
  [local fixture guide](docs/fixtures.md) for generation and storage.
- Android, iOS, and macOS offer both reports from the import page. Other platforms open the native report.
- Phase 1 is read-only. Clickable elements only carry `data-route` attributes.
- Each page is built once as a single self-contained HTML file and reused locally and online.

## Non-goals

- Replacing the whole Flutter UI.
- A backend for short links, revocation, or access control.
- An offline image pipeline; images come from the public CDN.
- WebView embedding in the Flutter web build during phase 1.
- Click callbacks during phase 1.

## Documentation

| Document | Contents |
|---|---|
| [docs/handoff.md](docs/handoff.md) | Start here: reading order, next steps, design option gates |
| [AGENTS.md](AGENTS.md) | Agent rules, approval gates, definition of done |
| [docs/architecture.md](docs/architecture.md) | Delivery model, platform support, crypto, hosting, CI, versioning |
| [docs/data-contract.md](docs/data-contract.md) | Payload schema, naming, privacy, masking, validation, field mapping |
| [docs/design-system.md](docs/design-system.md) | Art direction, tokens, component whitelist, browser matrix, i18n |
| [docs/scaffold.md](docs/scaffold.md) | Phase 0 toolchain, build, artifact and CI specification |
| [docs/fixtures.md](docs/fixtures.md) | Local sample data and design archives |
| [docs/app-integration.md](docs/app-integration.md) | App report entry, Flutter WebView wrapper, share host mapping |
| [docs/decisions.md](docs/decisions.md) | Decision log and open items |
| [docs/roadmap.md](docs/roadmap.md) | Current status, phases, exit criteria |

Project status is tracked in [docs/roadmap.md](docs/roadmap.md) only. This README describes stable intent.

## Key constraints

- One self-contained HTML artifact serves both the in-app WebView and the hosted page.
- No `userId`, device data, or raw friend codes in payloads; friend codes are length-preserving masked.
- Payload wire format is gzip + AES-256-GCM + base64url. Encryption resists casual tampering,
  not determined attackers.
- Node/Vite/TypeScript configuration lives under `web_views/`; the repository root must not gain
  a `package.json` or `node_modules`.
- Visual consistency relies on tokens, a component whitelist, stylelint, and review in the
  report preview. See [AGENTS.md](AGENTS.md) for the project rules.
- Pages must use real game visuals — master figure/face, gacha banners, quest spot images,
  servant status art (`extraAssets.status`, not the small icon), and item icons. Text-only stat
  blocks are not acceptable as the main visual.

## Layout

```text
web_views/
  AGENTS.md
  README.md
  docs/
  package.json
  vite.config.ts
  src/
    pages/chaldea-report/
    assets/
    catalog/
    components/
    report/
    tokens/
    i18n/
    types/
  scripts/              # build, messages and example data
  archive/              # local design studies, git-ignored
  fixtures/             # local sample data and source snapshots, git-ignored
  dist/                 # generated, git-ignored
```
