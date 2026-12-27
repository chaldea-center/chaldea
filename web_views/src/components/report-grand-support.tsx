import { Component } from 'react';
import type { ReportGrandSupport } from '../types/chaldea-report';
import type { Region, Url } from '../types/common';
import type { ReportText } from '../report/report-text';
import { AssetURL } from '../catalog/asset-url';
import { ReportAsset } from './report-image';
import { Section } from './report-parts';
import styles from './report-grand-support.module.css';

interface GrandSupportProps {
  slots?: ReportGrandSupport[];
  region: Region;
  pushUserSvtId?: number | null;
  text: ReportText;
}

export class GrandSupport extends Component<GrandSupportProps, { wide: boolean }> {
  private static readonly firstGraphId = 10001;
  private static readonly baseSlotCount = 9;
  private static readonly extendedSlotCount = 11;
  private static readonly sideInset = 18;
  private static readonly pitch = 110;
  private static readonly cardWidth = 118;
  private static readonly cardHeight = 444;
  private static readonly backgroundInset = 15;
  private static readonly backgroundBevel = 12;
  private static readonly wideBreakpoint = 701;
  private static readonly wideQuery = `(min-width: ${GrandSupport.wideBreakpoint}px)`;
  private media?: MediaQueryList;
  state = { wide: GrandSupport.matchesWide() };

  componentDidMount() {
    this.media = window.matchMedia?.(GrandSupport.wideQuery);
    this.media?.addEventListener('change', this.handleMediaChange);
  }

  componentWillUnmount() {
    this.media?.removeEventListener('change', this.handleMediaChange);
  }

  private static matchesWide() {
    return window.matchMedia?.(GrandSupport.wideQuery)?.matches ?? window.innerWidth >= GrandSupport.wideBreakpoint;
  }

  private handleMediaChange = (event: MediaQueryListEvent) => {
    this.setState({ wide: event.matches });
  };

  render() {
    const { slots, text } = this.props;
    if (!slots?.length) return null;
    const byId = new Map(slots.map((slot) => [slot.grandGraphId, slot]));
    const { wide } = this.state;
    const extended =
      byId.has(GrandSupport.firstGraphId + GrandSupport.baseSlotCount) ||
      byId.has(GrandSupport.firstGraphId + GrandSupport.baseSlotCount + 1);
    const visibleSlotCount = extended ? GrandSupport.extendedSlotCount : GrandSupport.baseSlotCount;
    const singleRow = wide || !extended;
    const perRow = singleRow ? visibleSlotCount : 6;
    const width =
      perRow * GrandSupport.pitch - (GrandSupport.pitch - GrandSupport.cardWidth) + GrandSupport.sideInset * 2;
    const height = singleRow ? 572 : 1114;
    const innerEdge = this.beveledOutline(width, height, GrandSupport.backgroundInset, GrandSupport.backgroundBevel);
    return (
      <Section title={text.copy.chaldea_report_grand_graph} scope="GRAND GRAPH" motif="grand">
        <div className={styles.board} data-grand-support>
          <svg
            viewBox={`0 0 ${width} ${height}`}
            width={width}
            height={height}
            style={{ maxWidth: wide ? undefined : width }}
          >
            <defs>
              <filter
                id="report-grand-number-halo"
                x={-8}
                y={202}
                width={134}
                height={249}
                filterUnits="userSpaceOnUse"
              >
                <feGaussianBlur stdDeviation={0.2} />
              </filter>
              <clipPath id="report-grand-inner-frame">
                <path d={innerEdge} />
              </clipPath>
            </defs>
            <path
              d={this.beveledOutline(width, height, 4, 16)}
              className={styles['frame-outer-line']}
              vectorEffect="non-scaling-stroke"
              aria-hidden="true"
            />
            <g clipPath="url(#report-grand-inner-frame)">{this.backdrop(width, height, singleRow)}</g>
            <path
              d={innerEdge}
              className={styles['frame-inner-line']}
              vectorEffect="non-scaling-stroke"
              aria-hidden="true"
            />
            {Array.from({ length: visibleSlotCount }, (_, index) =>
              this.slot(index, width, singleRow, visibleSlotCount, byId.get(GrandSupport.firstGraphId + index)),
            )}
          </svg>
        </div>
      </Section>
    );
  }

  private beveledOutline(width: number, height: number, edge: number, bevel: number) {
    const right = width - edge;
    const bottom = height - edge;
    return `M${edge + bevel} ${edge} H${right - bevel} L${right} ${edge + bevel}
      V${bottom - bevel} L${right - bevel} ${bottom} H${edge + bevel}
      L${edge} ${bottom - bevel} V${edge + bevel} Z`;
  }

  private slot(index: number, width: number, singleRow: boolean, visibleSlotCount: number, slot?: ReportGrandSupport) {
    const second = !singleRow && index >= 6;
    const count = singleRow ? visibleSlotCount : second ? 5 : 6;
    const x =
      (width - GrandSupport.cardWidth - (count - 1) * GrandSupport.pitch) / 2 +
      (second ? index - 6 : index) * GrandSupport.pitch;
    const y = 96 + (second ? 542 : 0);
    const style = index < 9 ? index + 1 : index - 1;
    const released = index < 9 || this.props.region === 'jp' || slot;
    const file = `formation_grand_${released ? 'blank' : 'locked_support'}_${String(style).padStart(2, '0')}`;
    return (
      <g key={index} transform={`translate(${x} ${y})`} data-grand-slot={index + 1} data-ready={Boolean(slot)}>
        {this.image(
          AssetURL.grandServantList(`icon_class_${slot ? 'on' : 'off'}${String(style).padStart(3, '0')}`),
          27,
          -74,
          64,
          64,
        )}
        {slot
          ? this.card(slot)
          : this.image(AssetURL.grandServantList(file), 0, 0, GrandSupport.cardWidth, GrandSupport.cardHeight)}
      </g>
    );
  }

  private card(slot: ReportGrandSupport) {
    const { svt } = slot;
    const { cardWidth: width, cardHeight: height } = GrandSupport;
    const frame = [10002, 10000, 10000, 10000, 10001, 10001, 10003, 10003][slot.frameType] ?? 10000;
    const iconId = slot.grandClassId === 10038 || slot.grandClassId === 10040 ? 10033 : slot.grandClassId;
    const numberId = `report-grand-numbers-${slot.grandGraphId}`;
    const levels = (values: (number | null)[]) => values.map((lv) => lv || '–').join('/');
    const stats = (value: number | null) => (value === null ? '–' : this.props.text.count(value));
    return (
      <>
        {this.image(AssetURL.grandServantList(`formation_grand_framebg_${frame}`), 0, 0, width, height)}
        {this.image(svt.narrowFigure, 7, 7, 104, 261)}
        {this.image(AssetURL.grandServantList(`formation_grand_frame_${frame}`), 0, 0, width, height)}
        {iconId ? (
          <>
            {this.image(AssetURL.classIconAtlas(`class3_${iconId}`), 4, 2, 41, 41)}
            {this.image(AssetURL.classIconAtlas(`class3_txt_${iconId}`), 1, 36, 50, 12)}
          </>
        ) : null}
        {slot.equips.map((equip, index) => {
          const equipHeight = 46;
          const y = 254 + index * equipHeight;
          const blank = AssetURL.grandServantList(`formation_blank_grand_0${index + 2}`);
          const face = equip ? AssetURL.equipFace(equip.equipId, this.props.region) : blank;
          return (
            <g key={index}>
              {this.image(face, 6, y, 106, equipHeight, blank)}
              {index === 1 && equip
                ? this.image(
                    slot.equip2SkillChange
                      ? AssetURL.eventUi('func_group_icon_385')
                      : AssetURL.battleCommon('img_bond_category'),
                    8,
                    y + 2,
                    17,
                    17,
                  )
                : null}
              {equip?.limitCount === 4
                ? this.image(AssetURL.battleCommon('icon_limit_on'), 98, y + equipHeight - 16, 14, 14)
                : null}
            </g>
          );
        })}
        {this.image(AssetURL.eventAtlas('icon_skill_mini'), 6, 222, 15, 15)}
        {this.image(AssetURL.battleCommon('icon_nplv'), 82, 222, 16, 16)}
        {this.image(AssetURL.eventAtlas('icon_append_mini'), 6, 239, 15, 15)}
        <use
          href={`#${numberId}`}
          className={styles['number-halo']}
          filter="url(#report-grand-number-halo)"
          aria-hidden="true"
        />
        <g id={numberId}>
          <text
            className={styles.number}
            x={20}
            y={234.5}
            fontSize={12.5}
            textLength={56}
            lengthAdjust="spacingAndGlyphs"
          >
            {levels(svt.skillLvs)}
          </text>
          <text className={styles.number} x={99} y={234.5} fontSize={12.5}>
            {svt.tdLv || '–'}
          </text>
          <text
            className={styles.number}
            x={20}
            y={251.5}
            fontSize={12.5}
            textLength={Math.min(89, levels(svt.appendLvs).length * 6)}
            lengthAdjust="spacingAndGlyphs"
            data-grand-append
          >
            {levels(svt.appendLvs)}
          </text>
          {/* The frame sprite already contains the Lv. label. Align the number to it. */}
          <text className={styles.number} x={27} y={408} fontSize={11.25} data-grand-level>
            {svt.lv}
          </text>
          <text className={`${styles.number} ${styles.stat}`} x={103} y={421.5} fontSize={11} textAnchor="end">
            {stats(svt.hp)}
          </text>
          <text className={`${styles.number} ${styles.stat}`} x={103} y={434.5} fontSize={11} textAnchor="end">
            {stats(svt.atk)}
          </text>
        </g>
        {svt.userSvtId === this.props.pushUserSvtId
          ? this.image(AssetURL.battleCommon('icon_push'), 44, -7, 30, 30)
          : null}
      </>
    );
  }

  private backdrop(width: number, height: number, singleRow: boolean) {
    // The source sprite includes transparent side bearings. Keep the visible
    // corners and central ornament at native scale, and extend edge strips.
    const center = Math.min(745, width - 80);
    const extension = Math.max(0, (width - 825) / 2);
    const columns = [
      [106, 40, 0, 40],
      ...(extension ? [[146, 1, 40, extension]] : []),
      [106 + (825 - center) / 2, center, 40 + extension, center],
      ...(extension ? [[890, 1, width - 40 - extension, extension]] : []),
      [891, 40, width - 40, 40],
    ];
    const growth = height - 492;
    const first = singleRow ? growth : 270;
    const rows = [
      [0, 232, 0, 232],
      [231, 2, 232, first],
      ...(singleRow
        ? [[232, 260, 232 + first, 260]]
        : [
            [232, 160, 232 + first, 160],
            [391, 2, 392 + first, growth - first],
            [392, 100, height - 100, 100],
          ]),
    ];
    return (
      <ReportAsset src={AssetURL.grandServantList('formation_grand_bg')}>
        {(src) =>
          src ? (
            <g aria-hidden="true">
              <defs>
                <image id="report-grand-backdrop-art" href={src} width={1034} height={492} />
              </defs>
              {columns.flatMap(([left, sourceWidth, x, w]) =>
                rows.map(([top, sourceHeight, y, h]) => (
                  <svg
                    key={`${x}-${y}`}
                    x={x}
                    y={y}
                    width={w}
                    height={h}
                    viewBox={`${left} ${top} ${sourceWidth} ${sourceHeight}`}
                    preserveAspectRatio="none"
                    overflow="hidden"
                  >
                    <use href="#report-grand-backdrop-art" />
                  </svg>
                )),
              )}
            </g>
          ) : null
        }
      </ReportAsset>
    );
  }

  private image(src: Url | undefined, x: number, y: number, width: number, height: number, fallback?: Url) {
    return (
      <ReportAsset src={src} fallback={fallback}>
        {(url) =>
          url ? (
            <image href={url} x={x} y={y} width={width} height={height} preserveAspectRatio="none" aria-hidden="true" />
          ) : null
        }
      </ReportAsset>
    );
  }
}
