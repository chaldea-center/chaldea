import { Component, createRef, type KeyboardEvent, type ReactNode } from 'react';
import { QRCodeSVG } from 'qrcode.react';
import emblem from '../assets/chaldea-emblem-plate.png';
import sphere from '../assets/chaldeas-sphere.svg';
import type { ChaldeaReport, ReportGacha, ReportQuest, ReportServant } from '../types/chaldea-report';
import { ReportLayouts, type ReportLayout } from '../report/report-layout';
import type { Language } from '../types/common';
import { ReportText } from '../report/report-text';
import { LocalizedName } from '../i18n/localized-name';
import { AssetURL } from '../catalog/asset-url';
import { ItemCatalog } from '../catalog/items';
import { ReportAsset, ReportImage } from './report-image';

interface ShellProps {
  text: ReportText;
  layout: ReportLayout;
  serverTime?: number | null;
  captureLocked?: boolean;
  captureRequested?: (text: ReportText) => Promise<File | undefined>;
  layoutChanged: (layout: ReportLayout) => void;
  languageChanged: (language: Language) => void;
  children: ReactNode;
}

type ShellMenu = 'layout' | 'language';

interface ShellState {
  menu?: ShellMenu;
  captureResult?: { url: string; filename: string } | 'failed';
}

export class PageShell extends Component<ShellProps, ShellState> {
  state: ShellState = {};
  private readonly controls = createRef<HTMLDivElement>();
  private readonly layoutTrigger = createRef<HTMLButtonElement>();
  private readonly languageTrigger = createRef<HTMLButtonElement>();

  componentDidMount() {
    document.addEventListener('pointerdown', this.dismissOutside);
  }

  componentWillUnmount() {
    document.removeEventListener('pointerdown', this.dismissOutside);
    this.releaseCapture();
  }

  private releaseCapture() {
    const result = this.state.captureResult;
    if (result && result !== 'failed') URL.revokeObjectURL(result.url);
  }

  private readonly requestCapture = async () => {
    const { captureRequested, captureLocked, text } = this.props;
    if (!captureRequested || captureLocked) return;
    this.releaseCapture();
    this.setState({ menu: undefined, captureResult: undefined });
    try {
      const file = await captureRequested(text);
      if (file && this.controls.current) {
        this.setState({ captureResult: { url: URL.createObjectURL(file), filename: file.name } });
      }
    } catch {
      if (this.controls.current) this.setState({ captureResult: 'failed' });
    }
  };

  private readonly dismissOutside = (event: PointerEvent) => {
    if (this.state.menu && event.target instanceof Node && !this.controls.current?.contains(event.target)) {
      this.setState({ menu: undefined });
    }
  };

  private toggle(menu: ShellMenu) {
    this.setState(
      ({ menu: open }) => ({ menu: open === menu ? undefined : menu }),
      () => {
        this.controls.current
          ?.querySelector<HTMLButtonElement>('.masthead-menu:not([hidden]) [aria-pressed="true"]')
          ?.focus();
      },
    );
  }

  private close(menu: ShellMenu, restoreFocus: boolean) {
    this.setState(({ menu: open }) => (open === menu ? { menu: undefined } : null));
    if (restoreFocus) (menu === 'layout' ? this.layoutTrigger : this.languageTrigger).current?.focus();
  }

  private menuKeys(event: KeyboardEvent<HTMLDivElement>, menu: ShellMenu) {
    if (this.state.menu !== menu) return;
    if (event.key === 'Escape') {
      event.preventDefault();
      this.close(menu, true);
      return;
    }
    if (!['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(event.key)) return;
    const options = Array.from(event.currentTarget.querySelectorAll<HTMLButtonElement>('.masthead-menu button'));
    const index = options.findIndex((option) => option === document.activeElement);
    const next =
      event.key === 'Home'
        ? 0
        : event.key === 'End'
          ? options.length - 1
          : (Math.max(index, 0) + (event.key === 'ArrowDown' ? 1 : options.length - 1)) % options.length;
    event.preventDefault();
    options[next]?.focus();
  }

  private layoutMark(layout: ReportLayout) {
    const path: Record<ReportLayout, string> = {
      'master-portrait': 'M3 2h12v14H3z M6 5h6 M6 8h6 M6 11h4',
      'chaldea-star-chart': 'M9 2l1.6 5.4L16 9l-5.4 1.6L9 16l-1.6-5.4L2 9l5.4-1.6z',
      'companion-album': 'M2 4h14v10H2z M4 12l3-3 2 2 2-3 3 4 M11.5 7h.1',
    };
    return (
      <svg viewBox="0 0 18 18" aria-hidden="true">
        <path d={path[layout]} />
      </svg>
    );
  }

  render() {
    const { text, layout, serverTime, captureLocked, captureRequested, layoutChanged, languageChanged, children } =
      this.props;
    const { menu, captureResult } = this.state;
    return (
      <main className="report-root" lang={text.locale}>
        <header className="has-preview-controls">
          <div className="brand">
            <span className="masthead-mark">
              <img className="org-seal" src={emblem} alt="" />
            </span>
            <span className="masthead-type">
              <b>CHALDEA</b>
              <span>{text.copy.chaldea_report_title}</span>
            </span>
          </div>
          {serverTime ? (
            <time dateTime={new Date(serverTime * 1000).toISOString()}>{text.calendar.format(serverTime * 1000)}</time>
          ) : null}
          <div className="preview-controls" ref={this.controls}>
            <div
              className="masthead-picker"
              onKeyDown={(event) => this.menuKeys(event, 'layout')}
              onBlur={(event) => {
                if (event.relatedTarget && !event.currentTarget.contains(event.relatedTarget))
                  this.close('layout', false);
              }}
            >
              <button
                type="button"
                className="masthead-trigger"
                ref={this.layoutTrigger}
                disabled={captureLocked}
                aria-label={`${text.copy.report_layout} · ${text.layoutName(layout)}`}
                title={text.layoutName(layout)}
                aria-expanded={menu === 'layout'}
                aria-controls="report-layout-options"
                onClick={() => this.toggle('layout')}
              >
                {this.layoutMark(layout)}
                <span className="masthead-current">{text.layoutName(layout)}</span>
                <svg className="masthead-chevron" viewBox="0 0 12 12" aria-hidden="true">
                  <path d="m2 4 4 4 4-4" />
                </svg>
              </button>
              <div
                className="masthead-menu"
                id="report-layout-options"
                role="group"
                aria-label={text.copy.report_layout}
                hidden={menu !== 'layout'}
              >
                {ReportLayouts.ids.map((id) => (
                  <button
                    key={id}
                    type="button"
                    aria-pressed={layout === id}
                    disabled={captureLocked}
                    onClick={() => {
                      layoutChanged(id);
                      this.close('layout', true);
                    }}
                  >
                    {this.layoutMark(id)}
                    <span>{text.layoutName(id)}</span>
                  </button>
                ))}
              </div>
            </div>
            <div
              className="masthead-picker"
              onKeyDown={(event) => this.menuKeys(event, 'language')}
              onBlur={(event) => {
                if (event.relatedTarget && !event.currentTarget.contains(event.relatedTarget))
                  this.close('language', false);
              }}
            >
              <button
                type="button"
                className="masthead-trigger"
                ref={this.languageTrigger}
                disabled={captureLocked}
                aria-label={text.copy.settings_language}
                title={text.copy.settings_language}
                aria-expanded={menu === 'language'}
                aria-controls="report-language-options"
                onClick={() => this.toggle('language')}
              >
                <svg viewBox="0 0 18 18" aria-hidden="true">
                  <circle cx="9" cy="9" r="7" />
                  <ellipse cx="9" cy="9" rx="3" ry="7" />
                  <path d="M2 9h14" />
                </svg>
              </button>
              <div
                className="masthead-menu"
                id="report-language-options"
                role="group"
                aria-label={text.copy.settings_language}
                hidden={menu !== 'language'}
              >
                {ReportText.languages.map((lang) => {
                  const option = new ReportText(lang);
                  return (
                    <button
                      key={lang}
                      type="button"
                      aria-pressed={text.language === lang}
                      lang={option.locale}
                      disabled={captureLocked}
                      onClick={() => {
                        languageChanged(lang);
                        this.close('language', true);
                      }}
                    >
                      {option.copy.language}
                    </button>
                  );
                })}
              </div>
            </div>
            {captureRequested ? (
              <div className="masthead-picker masthead-capture">
                <button
                  type="button"
                  className="masthead-trigger"
                  disabled={captureLocked}
                  aria-busy={captureLocked}
                  aria-label={text.copy.screenshots}
                  title={text.copy.screenshots}
                  onClick={() => {
                    void this.requestCapture();
                  }}
                >
                  <svg viewBox="0 0 18 18" aria-hidden="true">
                    <path d="M2 5.5h3l1.5-2h5l1.5 2h3v9H2z" />
                    <circle cx="9" cy="10" r="2.5" />
                  </svg>
                </button>
                {captureResult ? (
                  <div className="masthead-menu masthead-capture-result" role="status">
                    {captureResult === 'failed' ? (
                      `${text.copy.screenshots} · ${text.copy.failed}`
                    ) : (
                      <a href={captureResult.url} download={captureResult.filename}>
                        {text.copy.download}
                      </a>
                    )}
                  </div>
                ) : null}
              </div>
            ) : null}
          </div>
        </header>
        {children}
      </main>
    );
  }
}

type Motif = 'companion' | 'grand' | 'collection' | 'enhancement' | 'bond' | 'quest' | 'resource' | 'summon';

export class Section extends Component<{ title: string; scope: string; motif: Motif; children: ReactNode }> {
  render() {
    const { title, scope, motif, children } = this.props;
    const paths: Record<Motif, string> = {
      companion: 'M6 3h9l-1 13H5z M4 7H2l1 12h10 M8 9l2-2 2 2-2 3z',
      grand: 'M4.5 13.5 2 6l4.5 3L10 4l3.5 5L18 6l-2.5 7.5z M5 16.5h10',
      collection: 'M10 5Q6 2 2 4v12q4-2 8 1 4-3 8-1V4q-4-2-8 1v12',
      enhancement: 'M6.5 13.5 15 5l3-1-1 3-8.5 8.5 M5 12l5 5 M6.5 13.5 3 17l2 2 3.5-3.5 M3.5 9V3m-2 2 2-2 2 2',
      bond: 'M8 6l-2-2-4 4 5 5 5-5-2-2 M12 14l2 2 4-4-5-5-5 5 2 2',
      quest: 'M2 6l5-3 6 3 5-3v13l-5 2-6-3-5 3z M7 3v12m6-9v12',
      resource: 'M2 8l4-5h8l4 5-8 10z M2 8h16 M7 8l3 10 3-10-3-5z',
      summon: 'M3 4l8-2 2 5 M6 7l10-2 2 12-10 2z M12 8l1 2 2 1-2 1-1 2-1-2-2-1 2-1z',
    };
    return (
      <section className="block">
        <div className="section-head">
          <h2>
            <svg className="section-mark" viewBox="0 0 20 20" aria-hidden="true">
              <path
                d={paths[motif]}
                fill="none"
                stroke="currentColor"
                strokeWidth={1.3}
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </svg>
            {title}
          </h2>
          <small>{scope}</small>
        </div>
        {children}
      </section>
    );
  }
}

export class Card extends Component<{ children: ReactNode; className?: string; route?: string }> {
  render() {
    return (
      <figure className={this.props.className} data-route={this.props.route}>
        {this.props.children}
      </figure>
    );
  }
}

export class Badge {
  static Master({ grade, text }: { grade: ChaldeaReport['master']['magusGrade']; text: ReportText }) {
    if (!grade) return null;
    const name =
      grade === 'pride'
        ? { zh: '典位', zh_Hant: '典位', ja: '典位', en: 'Pride', ko: '전위' }
        : { zh: '开位', zh_Hant: '開位', ja: '開位', en: 'Cause', ko: '개위' };
    return (
      <ReportImage src={AssetURL.magusGrade(grade)} className="magus-grade" alt={name[text.language]} eager optional />
    );
  }

  static Roles({
    roles,
    text,
    onPhoto,
  }: {
    roles: readonly ('push' | 'favorite')[];
    text: ReportText;
    onPhoto?: boolean;
  }) {
    return (
      <span className={`roles servant-roles${onPhoto ? ' roles-on-photo' : ''}`}>
        {roles.map((role) => (
          <span className="role-tag" key={role}>
            <ReportImage alt="" optional src={AssetURL.servantRole(role)} />
            {role === 'push' ? text.copy.chaldea_report_push : text.copy.chaldea_report_favorite}
          </span>
        ))}
      </span>
    );
  }
}

export class Hero extends Component<{
  data: ChaldeaReport;
  text: ReportText;
  layout: ReportLayout;
  compact?: boolean;
}> {
  render() {
    const { data, text, layout, compact } = this.props;
    const { master } = data;
    const profile = text.copy.report_profile;
    const album = layout === 'companion-album';
    const friendCode = /^(\d{0,3})([*∗]+)(\d{0,3})$/.exec(master.friendCodeMasked);
    const currencies = [
      ['stone', text.copy.report_master_stone],
      ['summonTicket', text.copy.report_master_ticket],
      ['quartzFragment', text.copy.report_master_fragment],
    ] as const;
    const currencyList = (
      <dl className={`master-currencies master-currencies-${album ? 'wide' : 'inline'}`}>
        {currencies.map(([item, label]) => (
          <div key={item}>
            <dt>
              <ReportImage className="currency-icon" src={ItemCatalog.icon(item)} alt={label} />
            </dt>
            <dd>{text.count(master[item])}</dd>
          </div>
        ))}
      </dl>
    );
    return (
      <section className={`hero${compact ? ' hero-compact' : ''}`}>
        <div className="figure-frame">
          {layout === 'chaldea-star-chart' && !compact ? <img className="chaldeas-sphere" src={sphere} alt="" /> : null}
          <div className={`bust${compact ? ' face-fallback' : ''}`}>
            <ReportImage
              src={compact ? master.face : master.figure}
              fallback={compact ? undefined : master.face}
              className="master-figure"
              alt={master.name}
              eager
              key={`${master.figure}${master.face}${compact}`}
            />
          </div>
        </div>
        <div className={friendCode ? 'identity has-friend-code' : 'identity'}>
          <p className="minor">
            {data.region.toUpperCase()} / {profile}
          </p>
          <div className="master-signature">
            <h1 className="master-name">{master.name || '–'}</h1>
            <Badge.Master grade={master.magusGrade} text={text} />
          </div>
          {friendCode ? (
            <p className="master-friend-code">
              <span className="friend-code-label">ID</span>{' '}
              <span className="friend-code-value">
                {friendCode[1]}
                <span className="friend-code-mask">{friendCode[2].replaceAll('*', '∗')}</span>
                {friendCode[3]}
              </span>
            </p>
          ) : null}
          <dl className="master-facts">
            <div>
              <dt>{text.copy.level}</dt>
              <dd>Lv. {text.count(master.lv)}</dd>
            </div>
            {master.createdAt ? (
              <div>
                <dt>{text.copy.date}</dt>
                <dd>{text.calendar.format(master.createdAt * 1000)}</dd>
              </div>
            ) : null}
          </dl>
          {album ? null : currencyList}
        </div>
        {album ? currencyList : null}
      </section>
    );
  }
}

export class Stat extends Component<{ data: ChaldeaReport; text: ReportText }> {
  render() {
    const { data, text } = this.props;
    const { master } = data;
    const items = [
      [
        text.copy.chaldea_report_account_created,
        master.ageDays,
        text.copy.chaldea_report_total_days,
        master.createdAt ? text.calendarAge(master.createdAt, master.ageDays) : undefined,
      ],
      [text.copy.chaldea_report_total_login, master.totalLogin, text.copy.chaldea_report_total_days],
      [text.copy.chaldea_report_total_svts, data.svtCollections.owned, text.servants],
    ] as const;
    return (
      <div className="stats">
        {items.map(([label, value, unit, detail]) => (
          <div className="stat" key={label}>
            <span>{label}</span>
            <div className="stat-reading">
              <strong>
                {text.count(value)}
                <small>{unit}</small>
              </strong>
              {detail && <small className="calendar-age">{detail}</small>}
            </div>
          </div>
        ))}
      </div>
    );
  }
}

interface ServantRowProps {
  servant: ReportServant;
  roles: readonly ('push' | 'favorite')[];
  text: ReportText;
  onPhoto?: boolean;
  horizontal?: boolean;
}

export class RecordRow {
  static Title({ title, className = '', heading = false }: { title: string; className?: string; heading?: boolean }) {
    const Tag = heading ? 'h3' : 'p';
    const line = title
      .replace(/[\r\n\u2028\u2029]+/g, ' ')
      .replace(/[ \t]+/g, ' ')
      .trim();
    return (
      <Tag className={`record-title ${className}`} title={line}>
        {line || '–'}
      </Tag>
    );
  }

  static Servant({ servant, roles, text, onPhoto, horizontal }: ServantRowProps) {
    const name = LocalizedName.resolve(servant.names, text.language) ?? String(servant.svtId);
    return (
      <Card className={`servant${horizontal ? ' servant-horizontal' : ''}`} route={`svt/${servant.svtId}`}>
        <div className="portrait">
          <ReportImage src={servant.image} className="photo" alt={name} eager />
          <ReportImage src={servant.classIcon} className="class-overlay" alt={text.copy.svt_class} optional />
          <ReportImage src={servant.rarityIcon} className="rarity-overlay" alt={text.copy.rarity} optional />
          {onPhoto ? <Badge.Roles roles={roles} onPhoto text={text} /> : null}
        </div>
        <figcaption className="servant-label">
          {!onPhoto ? <Badge.Roles roles={roles} text={text} /> : null}
          <RecordRow.Title title={name} heading />
          <p className="meta">
            Lv. <strong>{servant.lv}</strong> · NP <strong>{servant.tdLv}</strong>
          </p>
          <p className="meta">
            {text.copy.bond} <strong>{servant.bondLv}</strong> / {servant.maxBondLv}
          </p>
        </figcaption>
      </Card>
    );
  }

  static Quest({
    quest,
    label,
    failed,
    text,
  }: {
    quest: ReportQuest;
    label: string;
    failed: boolean;
    text: ReportText;
  }) {
    const name = LocalizedName.resolve(quest.names, text.language) ?? String(quest.questId);
    return (
      <div className="quest" data-route={`quest/${quest.questId}`}>
        <div className="thumb">
          <ReportImage src={quest.spotImage} alt="" fallback={AssetURL.battleCommon('img_arrow_under')} />
        </div>
        <div>
          <small className="roles">{label}</small>
          <RecordRow.Title title={name} />
        </div>
        <b className="count">
          {text.count(failed ? quest.failNum : quest.successNum)}
          <small className="report-unit">{text.copy.chaldea_report_times}</small>
        </b>
      </div>
    );
  }

  static Pool({
    pool,
    index,
    text,
    background = true,
  }: {
    pool: ReportGacha;
    index: number;
    text: ReportText;
    background?: boolean;
  }) {
    const range =
      pool.openedAt > 0 && pool.closedAt >= pool.openedAt
        ? text.calendarRange(pool.openedAt * 1000, pool.closedAt * 1000)
        : undefined;
    const banner = AssetURL.summonBanner(pool.imageId, text.region);
    const count = text.count(pool.pulls);
    const countWidth = Math.max(30, count.length * 9);
    return (
      <li data-route={`gacha/${pool.gachaId}`}>
        <ReportAsset src={background ? AssetURL.summonBackground : undefined}>
          {(src) => (
            <div
              className={`banner-media${background ? ' has-banner-background' : ''}`}
              style={src ? { backgroundImage: `url("${src}")` } : undefined}
            >
              <ReportImage src={banner} alt="" eager />
              <b className="pool-rank">{text.count(index + 1)}</b>
              <div className="pool-caption">
                <RecordRow.Title title={pool.name} className="pool-name" />
                {range ? <p className="pool-dates">{range}</p> : null}
              </div>
            </div>
          )}
        </ReportAsset>
        <div className="pool-medal">
          <span className="pool-ribbon" aria-hidden="true" />
          <strong className="pool-count">
            <svg viewBox={`0 0 ${countWidth} 16`} role="img" aria-label={count}>
              <text x={countWidth / 2} y={13} textAnchor="middle">
                {count}
              </text>
            </svg>
            <small>{text.copy.summon_pull_unit}</small>
          </strong>
        </div>
      </li>
    );
  }
}

export class Footer extends Component<{ data: ChaldeaReport; text: ReportText }> {
  render() {
    const { data, text } = this.props;
    const docsUrl =
      text.language === 'zh' || text.language === 'zh_Hant'
        ? 'https://docs.chaldea.center/zh/'
        : 'https://docs.chaldea.center';
    const { appVer, serverTime, generatedAt } = data.build;
    const sourceTime = serverTime ? new Date(serverTime * 1000) : undefined;
    const reportTime = new Date(generatedAt * 1000);
    const sourceDay = sourceTime && text.calendar.format(sourceTime);
    const reportDay = text.calendar.format(reportTime);
    const times = [
      [text.copy.report_footer_data_time, sourceTime, sourceDay],
      [text.copy.report_footer_report_time, sourceDay === reportDay ? undefined : reportTime, reportDay],
    ] as const;
    return (
      <footer className="report-footer">
        <QRCodeSVG className="report-footer-qr" value={docsUrl} title={docsUrl} level="Q" marginSize={4} size={82} />
        <div className="report-footer-meta">
          <p className="report-footer-signature">
            <span>
              <strong>Chaldea</strong> {appVer}
            </span>
            <a href={docsUrl}>docs.chaldea.center</a>
          </p>
          <p className="report-footer-source">{text.copy.report_footer_source}</p>
        </div>
        <dl className="report-footer-times">
          {times.map(([label, date, day]) =>
            date ? (
              <div key={label}>
                <dt>{label}</dt>
                <dd>
                  <time dateTime={date.toISOString()}>{day}</time>
                </dd>
              </div>
            ) : null,
          )}
        </dl>
      </footer>
    );
  }
}
