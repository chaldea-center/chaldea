# AGENTS.md — web_views

本目录是 Chaldea 的 Web 视图子项目，为少数视觉型页面提供只读/分享渲染。
它是 Flutter App 的补充；**不是** Flutter web 入口（根目录的 `web/` 才是）。

## 先读

按顺序阅读，不要凭记忆改设计或数据契约：

1. 根目录 [`../AGENTS.md`](../AGENTS.md)
2. [`docs/handoff.md`](docs/handoff.md)（新会话从这里开始）
3. [`docs/architecture.md`](docs/architecture.md)
4. [`docs/data-contract.md`](docs/data-contract.md)
5. [`docs/design-system.md`](docs/design-system.md)
6. [`docs/scaffold.md`](docs/scaffold.md)
7. [`docs/app-integration.md`](docs/app-integration.md)
8. 需要解释“为什么”时读 [`docs/decisions.md`](docs/decisions.md)
9. 需要状态时读 [`docs/roadmap.md`](docs/roadmap.md)

## 范围与阶段

项目进度以 [`docs/roadmap.md`](docs/roadmap.md) 的 Status 为唯一来源；本文件不维护状态。

- 第一个页面是 `chaldea-report`；`gacha` 后置。
- App 报告的正式入口及平台回退见 [App 报告入口](docs/app-integration.md#2-app-报告入口)。
- 未经用户明确批准，不要创建 `package.json`、`src/`、`dist`，不要安装依赖或初始化脚手架。

## 硬约束

- **工具链隔离**：Node / Vite / TypeScript / lint 配置只放在本目录；根目录不出现 `package.json`、`node_modules`、`dist`。
- **产物只读**：`../res/web/*.html` 由构建脚本生成并由 Git 忽略；CI 在 Flutter 测试和发布之前生成并传递报告产物。
- **无真实数据**：fixture 必须是合成或脱敏数据，不提交任何真实用户数据、好友码、userId。
- **契约变更需批准**：共享 tokens、payload wire format、AAD 组成、加密参数、线上 URL 路径，任何变更都要升版本并取得用户确认。
- **phase 1 无回调**：只允许埋 `data-route` 属性，不挂事件、不做 `postMessage`、不做自定义 scheme 跳转。
- **web 端兜底**：Flutter web 继续使用原 Flutter 页面；不要为 web 端加 iframe 通信。
- **本地化**：仅 5 个官方语言 `ja / zh / zh_Hant / en / ko`；语言切换只改本地状态，不改 URL。新增 ARB key 前先确认。
- **默认浅色**：视觉为独立美术方向、浅色为规范；加深色变体需先确认，不得在页面里临时发明配色。
- **不要 commit**：用户自己决定提交时机；本目录文档与产物都可能处于未提交状态。
- **参考站不复制**：`https://stats.fate-go.top/` 只能提炼原则，不得复制布局、代码、素材、配色或字体。
- **设计闸门**：按 [`docs/handoff.md`](docs/handoff.md) 的 Step 0–7 执行；未通过设计闸门不要进入生产实现。
- **本地预览数据**：报告预览与历史样稿共用 `fixtures/chaldea-report.example.json`。样例生成与本地归档入口见 [`docs/fixtures.md`](docs/fixtures.md)。`fixtures/` 和 `archive/` 均由 Git 忽略。
- **视觉资产**：设计和实现使用真实游戏素材，包括 `master.figure`、`master.face`、卡池 `banner`、
  关卡 `spotImage`、`svts[].image`（`extraAssets.status` 立绘）和前端固定素材表中的道具图标。
  禁止纯文字堆砌；小 icon 不能替代 status 立绘。

## 技术栈

- Vite + React + TypeScript
- CSS Modules + 设计 tokens（不引入 MUI/AntD 等自带视觉语言的 UI 库）
- `vite-plugin-singlefile`：每个页面输出一个自包含 HTML
- 图表自绘 SVG（柱状、环图），不引入 Chart.js / ECharts
- stylelint + eslint

在 `web_views/` 运行本地工具链：

```bash
nvm use
pnpm install --frozen-lockfile
pnpm run dev          # 根路径打开正式报告预览，读取本地样例 JSON
pnpm run dev:report   # 启动同一开发服务，浏览器直接打开报告预览
pnpm run build        # 输出 dist/<page>.html，并复制报告到 ../res/web/
pnpm run lint
pnpm run typecheck
pnpm run i18n:export   # 手动刷新文案。构建、开发和类型检查会自动生成
```

## 页面与组件规则

- 页面只能组合组件白名单中的组件：`PageShell`、`Section`、`Card`、`Stat`、`Chart`、`Badge`、`RecordRow`、`Hero`、`Footer`。
- 新增视觉原语先加入组件库，再用报告预览核对实际使用的变体。
- 允许每页通过 `page-theme.css` 覆盖 `--accent`、Hero 背景/纹理、图表色板；**不允许**页面内出现裸 hex、任意 `font-size`、非 token 阴影、`!important`。
- 所有颜色、间距、圆角、字号必须来自 tokens；stylelint 会阻止裸值（`tokens.css` 与 `page-theme.css` 例外）。

## 数据规则

- Dart 和 TypeScript 使用相同的 payload 业务短名，保留用于区分的 ID。字段名及来源见 [数据契约](docs/data-contract.md)。
- 实体携带内容 ID 与随数据变化的图片 URL。固定道具和图鉴职阶图标按前端目录中的 ID 在运行时拼接 URL。
- 不传 `userId`、设备信息、原始 `friendCode`；好友码只传长度保持的遮罩值。
- 分享链接默认只含聚合数据；逐条记录不进入公开 URL。
- 渲染不可信 payload 时必须校验 schema；只通过 React 文本节点输出，禁止 `dangerouslySetInnerHTML`。

## 加密规则

- URL 形态：`/view/<page>/#v=1&kid=k1&d=<base64url(nonce||ciphertext||tag)>`。
- AAD 固定为 `chaldea|v=<v>|kid=<kid>|page=<page>`；`lang` 在加密 payload 内，**不得**进入 URL 或 AAD。
- 算法：`JSON → gzip → AES-256-GCM → base64url`；nonce 12 字节随机；tag 128-bit。
- 本地 App 内渲染注入**明文 JSON**（非 secure context，不依赖 `crypto.subtle`）；线上分享页才走加密。
- 密钥可被提取，只防随手篡改；不要声称这是访问控制。

## 完成标准（每次改动）

1. `pnpm run build` 成功，`../res/web` 产物与源码一致。
2. 使用报告预览和适用的脱敏样例核对新增或修改的组件。
3. 5 个官方语言的文案齐全（共享文案来自 ARB allowlist，页面专属文案在 `src/i18n/messages/`）。
4. 没有裸色值、任意字号、真实用户数据。
5. 变更说明包含：改了什么、为什么、验证过什么、哪些平台未验证。

## UI 验证

- 设计迭代默认检查一个浏览器和一套版式。排查布局 bug 或最终验收时再覆盖 Chromium、WebKit 和三套版式。
- 按需截图，避免反复截取。批量截图前须取得用户批准。

## 需要先确认的操作

- 初始化脚手架、添加依赖
- 修改共享 tokens 或组件 API
- 修改 payload 字段 / wire format / AAD / 加密参数
- 修改线上路径、域名、部署配置
- 新增 ARB key
- 接入 App、替换默认入口、加入点击回调

## 注释语言

代码注释默认英文；文档使用中文。
