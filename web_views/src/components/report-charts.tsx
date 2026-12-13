import { useId, useLayoutEffect, useRef, useState, type CSSProperties } from 'react';
import type { ClassCount, GrandBattleCount, RarityCount } from '../types/chaldea-report';
import type { ReportLayout } from '../report/report-layout';
import { ClassIcons } from '../catalog/class-icons';
import iconIds from '../catalog/icon-ids.json';
import type { ReportText } from '../report/report-text';
import { BondYearStems } from './report-bond-year-stems';
import { ReportAsset, ReportImage } from './report-image';

interface Sector {
  group: ClassCount;
  name: string;
  portion: number;
  start: number;
  end: number;
  dx: number;
  dy: number;
  color: string;
}

export class Chart {
  static GrandBattles({
    battles,
    finalChapterClears = 0,
    text,
  }: {
    battles: GrandBattleCount[];
    finalChapterClears?: number;
    text: ReportText;
  }) {
    const gradientId = useId();
    const total = battles.reduce((sum, battle) => sum + battle.clearNum, 0);
    const hasBattles = total > 0 || finalChapterClears > 0;
    // 戴冠战与名代战共用主色、以样式区分（实底 / 斜纹），图例合并计入「冠位戴冠战」。
    const plot = useRef<SVGSVGElement>(null);
    const [plotHeight, setPlotHeight] = useState(0);
    useLayoutEffect(() => {
      const element = plot.current;
      if (!hasBattles || !element) return;
      setPlotHeight(element.clientHeight);
      const observer = new ResizeObserver(([{ contentRect }]) => setPlotHeight(contentRect.height));
      observer.observe(element);
      return () => observer.disconnect();
    }, [hasBattles]);

    if (!hasBattles) return null;
    const rows: (GrandBattleCount | { kind: 'final-chapter'; classId: number; clearNum: number })[] = [...battles];
    if (finalChapterClears > 0) {
      rows.push({ kind: 'final-chapter', classId: iconIds.classes.ALL, clearNum: finalChapterClears });
    }
    const max = Math.max(...rows.map((battle) => battle.clearNum));
    const cornerRadius = 2;
    const barCount = new Intl.NumberFormat(text.locale, { useGrouping: false });
    const summary = (name: string, count: number, kind: 'grand-duel' | 'final-chapter') => (
      <div data-battle-kind={kind}>
        <span>
          <i className="battle-swatch" aria-hidden="true" />
          {name}
        </span>
        <b className="report-value">
          {text.count(count)}
          <small className="report-unit">{text.copy.chaldea_report_times}</small>
        </b>
      </div>
    );
    return (
      <figure className="grand-battles">
        <figcaption className="grand-battles-summary">
          {total > 0 && summary(text.copy.grand_board_war, total, 'grand-duel')}
          {finalChapterClears > 0 && summary(text.copy.report_final_chapter, finalChapterClears, 'final-chapter')}
        </figcaption>
        <ul className="grand-battle-bars" role="list">
          {rows.map((row, index) => {
            const { kind, clearNum, classId } = row;
            const share = clearNum / max;
            const height = plotHeight * share;
            const label = text.count(clearNum);
            const barGradientId = `${gradientId}-${index}`;
            const fill = `url(#${barGradientId})`;
            return (
              <li
                key={kind === 'final-chapter' ? kind : row.warId}
                className="grand-battle-bar"
                data-battle-kind={kind}
              >
                <div className="grand-battle-plot">
                  <svg ref={index === 0 ? plot : undefined} aria-hidden="true">
                    <defs>
                      {/* 戴冠战/终章：实底渐变；名代战：同色斜纹，与实底区分。 */}
                      {kind === 'grand-substitute' ? (
                        <pattern
                          id={barGradientId}
                          width="3"
                          height="3"
                          patternUnits="userSpaceOnUse"
                          patternTransform="rotate(45)"
                        >
                          <line x1="0" y1="0" x2="0" y2="3" stroke="var(--grand-battle-color)" strokeWidth="1.8" />
                        </pattern>
                      ) : (
                        <linearGradient
                          id={barGradientId}
                          gradientUnits="userSpaceOnUse"
                          x1="0"
                          x2="0"
                          y1="100%"
                          y2="0%"
                        >
                          <stop offset="0%" stopColor="var(--grand-battle-color)" stopOpacity={0.54} />
                          <stop offset="100%" stopColor="var(--grand-battle-color)" />
                        </linearGradient>
                      )}
                    </defs>
                    {clearNum > 0 && plotHeight > 0 ? (
                      height < 1 ? (
                        <line x1="34%" x2="66%" y1={plotHeight - 0.5} y2={plotHeight - 0.5} stroke={fill} />
                      ) : (
                        // Extend below the plot clip so the base stays square.
                        <rect
                          y={plotHeight - height}
                          width="100%"
                          height={height + cornerRadius}
                          rx={cornerRadius}
                          fill={fill}
                        />
                      )
                    ) : null}
                  </svg>
                  <span className="grand-battle-count" style={{ insetBlockEnd: `${share * 100}%` }} title={label}>
                    {barCount.format(clearNum)}
                  </span>
                </div>
                <span className="grand-battle-icons">
                  <ReportImage src={ClassIcons.icon(classId)} alt={ClassIcons.name(classId)} />
                </span>
              </li>
            );
          })}
        </ul>
      </figure>
    );
  }

  static SummonRate({ rate, grade, text }: { rate: number; grade?: string; text: ReportText }) {
    const gradientId = useId();
    const mean = 1.1;
    // Use the highest Flutter luck tier as one standard deviation above the reference center.
    const deviation = 1.25 - mean;
    const min = 0.65;
    const max = 1.55;
    const left = 16;
    const right = 424;
    const baseline = 107;
    const x = (value: number) => left + ((right - left) * (value - min)) / (max - min);
    const y = (value: number) => baseline - 92 * Math.exp(-0.5 * ((value - mean) / deviation) ** 2);
    const curve = (end: number) =>
      Array.from({ length: 65 }, (_, index) => {
        const value = min + ((end - min) * index) / 64;
        return `${x(value).toFixed(2)} ${y(value).toFixed(2)}`;
      }).join('L');
    const visibleRate = Math.max(min, Math.min(rate, max));
    const markerX = x(visibleRate);
    const markerY = y(visibleRate);
    const description = [text.copy.report_summon_rate, text.percent(rate / 100, 2), grade].filter(Boolean).join(' · ');
    return (
      <svg className="summon-distribution" viewBox="0 0 440 116" role="img" aria-label={description}>
        <defs>
          <linearGradient id={gradientId} gradientUnits="userSpaceOnUse" x1={left} x2={right} y1={0} y2={0}>
            <stop offset="28%" stopColor="var(--summon-curve-start)" />
            <stop offset="41%" stopColor="var(--summon-curve-light)" />
            <stop offset="50%" stopColor="var(--summon-curve-mid)" />
            <stop offset="59%" stopColor="var(--summon-curve-rich)" />
            <stop offset="72%" stopColor="var(--summon-curve-gold)" />
          </linearGradient>
        </defs>
        <path d={`M${left} ${baseline}L${curve(visibleRate)}V${baseline}Z`} fill={`url(#${gradientId})`} />
        <path className="summon-curve" d={`M${curve(max)}`} />
        <path className="summon-axis" d={`M${left} ${baseline}H${right}`} />
        <path className="summon-marker-line" d={`M${markerX} ${markerY}V${baseline}`} />
        {visibleRate === rate ? (
          <circle className="summon-marker" cx={markerX} cy={markerY} r={4.5} />
        ) : (
          <path className="summon-marker" d={`M${markerX} ${markerY - 5}v10l${rate < min ? -7 : 7} -5Z`} />
        )}
      </svg>
    );
  }

  static Rarity({ groups, text }: { groups: RarityCount[]; text: ReportText }) {
    if (!groups.length) return <p className="caption">{text.copy.empty_hint}</p>;
    return (
      <div className="by-rarity">
        {groups.map(({ rarity, owned, released }) => {
          const count = `${text.count(owned)}/${text.count(released)}`;
          const width = Math.max(32, count.length * 8);
          const strength = 0.4 + 0.12 * Math.min(5, Math.max(0, rarity));
          return (
            <div className="rarity" key={rarity}>
              <span className="rarity-label" aria-label={`${text.copy.rarity} ${rarity}`}>
                {rarity}
                <span aria-hidden="true">★</span>
              </span>
              <div className="track" aria-hidden="true">
                <span
                  style={{ width: `${released ? Math.min(100, (100 * owned) / released) : 0}%`, opacity: strength }}
                />
              </div>
              <svg
                className="rarity-count"
                viewBox={`0 0 ${width} 16`}
                preserveAspectRatio="xMaxYMid meet"
                role="img"
                aria-label={count}
              >
                <text x={width} y={12} textAnchor="end">
                  {count}
                </text>
              </svg>
            </div>
          );
        })}
      </div>
    );
  }

  static SkillDistribution({
    full,
    atLeastNine,
    total,
    text,
  }: {
    full: number;
    atLeastNine: number;
    total: number;
    text: ReportText;
  }) {
    const valid = total > 0 && full <= atLeastNine && atLeastNine <= total;
    const extra = atLeastNine - full;
    const below = total - atLeastNine;
    return (
      <>
        <dl className="report-milestones enhancement-milestones">
          <div>
            <dt className={valid ? 'skill-share-full' : undefined}>Lv. 10</dt>
            <dd className="report-value">
              {text.count(full)}
              <small>{text.servants}</small>
            </dd>
          </div>
          <div>
            <dt className={valid ? 'skill-share-cumulative' : undefined}>Lv. ≥9</dt>
            <dd className="report-value enhancement-sum">
              {extra >= 0 ? <span className="enhancement-increment">+{text.count(extra)} =</span> : null}
              <span>
                {text.count(atLeastNine)}
                <small>{text.servants}</small>
              </span>
            </dd>
          </div>
          {valid ? (
            <div>
              <dt className="skill-share-below">Lv. &lt;9</dt>
              <dd className="report-value">
                {text.count(below)}
                <small>{text.servants}</small>
              </dd>
            </div>
          ) : null}
        </dl>
        {valid ? (
          <svg
            className="skill-distribution-track"
            viewBox={`0 0 ${total} 1`}
            preserveAspectRatio="none"
            aria-hidden="true"
          >
            <rect className="skill-share-full" width={full} height="1" />
            <rect className="skill-share-nine" x={full} width={extra} height="1" />
            <rect className="skill-share-below" x={atLeastNine} width={below} height="1" />
          </svg>
        ) : null}
      </>
    );
  }

  private static sectors(groups: ClassCount[]): Sector[] {
    const total = groups.reduce((sum, group) => sum + group.owned, 0);
    let angle = -Math.PI / 2;
    return groups.flatMap((group, index) => {
      if (!group.owned) return [];
      const portion = group.owned / total;
      const end = angle + 2 * Math.PI * portion;
      const middle = (angle + end) / 2;
      const sector = {
        group,
        name: ClassIcons.name(group.classId),
        portion,
        start: angle,
        end,
        dx: Math.cos(middle),
        dy: Math.sin(middle),
        color: `var(--chart-${(index % 9) + 1})`,
      };
      angle = end;
      return [sector];
    });
  }

  static ClassPie({ groups, text, details = false }: { groups: ClassCount[]; text: ReportText; details?: boolean }) {
    const sectors = Chart.sectors(groups);
    if (!sectors.length) return <p className="caption">{text.copy.empty_hint}</p>;

    const outer = 116;
    const inner = 45;
    const point = (radius: number, angle: number) => `${radius * Math.cos(angle)} ${radius * Math.sin(angle)}`;
    const position = (coordinate: number) => `${((coordinate + 130) / 260) * 100}%`;
    const iconSize = `${(24 / 260) * 100}%`;
    const description = sectors
      .map(({ group, name }) => `${name} ${text.count(group.owned, text.servants)}`)
      .join(', ');
    return (
      <>
        <svg className="class-pie" role="img" aria-label={`${text.copy.svt_class} · ${description}`}>
          {/* Only the sectors use a scaled coordinate system. Labels stay in CSS pixels. */}
          <svg viewBox="-130 -130 260 260">
            {sectors.map(({ group, name, portion, start, end, color }) => {
              const halfGap = Math.min(0.012, (end - start) / 4);
              const from = start + halfGap;
              const to = end - halfGap;
              const large = to - from > Math.PI ? 1 : 0;
              return (
                <g key={group.classId}>
                  <title>
                    {name} · {text.count(group.owned, text.servants)}
                  </title>
                  {portion === 1 ? (
                    <circle r={(outer + inner) / 2} fill="none" stroke={color} strokeWidth={outer - inner} />
                  ) : (
                    <path
                      fill={color}
                      d={`M${point(outer, from)} A${outer} ${outer} 0 ${large} 1 ${point(outer, to)}
                  L${point(inner, to)} A${inner} ${inner} 0 ${large} 0 ${point(inner, from)} Z`}
                    />
                  )}
                </g>
              );
            })}
          </svg>
          {sectors.map(({ group, dx, dy }) => {
            const src = ClassIcons.icon(group.classId);
            return (
              <g key={`label-${group.classId}`} className="pie-label" pointerEvents="none">
                {src ? (
                  <ReportAsset src={src}>
                    {(data) =>
                      data ? (
                        <image
                          href={data}
                          x={position(outer * dx - 12)}
                          y={position(outer * dy - 12)}
                          width={iconSize}
                          height={iconSize}
                        />
                      ) : null
                    }
                  </ReportAsset>
                ) : null}
                <text x={position(86 * dx)} y={position(86 * dy)} textAnchor="middle" dominantBaseline="central">
                  {text.count(group.owned)}
                </text>
              </g>
            );
          })}
        </svg>
        {details ? (
          <ul className="chart-details">
            {sectors.map(({ group, name }) => (
              <li key={group.classId}>
                {name} · {text.count(group.owned)}
                <small className="report-unit">{text.servants}</small>
              </li>
            ))}
          </ul>
        ) : null}
      </>
    );
  }

  static BondLevels({
    groups,
    layout,
    text,
  }: {
    groups: { lv: number; count: number }[];
    layout: ReportLayout;
    text: ReportText;
  }) {
    if (!groups.length) return <p className="caption">{text.copy.empty_hint}</p>;
    const max = Math.max(1, ...groups.map((entry) => entry.count));
    const counts = new Map(groups.map(({ lv, count }) => [lv, count]));
    const levels =
      layout === 'chaldea-star-chart'
        ? Array.from({ length: Math.max(15, ...counts.keys()) + 1 }, (_, lv) => ({ lv, count: counts.get(lv) ?? 0 }))
        : [...groups].sort((left, right) => left.lv - right.lv);
    return (
      <dl className="bond-levels">
        {levels.map(({ lv, count }) => (
          <div
            key={lv}
            className={count === max ? 'peak' : count ? undefined : 'empty'}
            style={
              { '--share': `${(100 * count) / max}%`, '--tone': 0.1 + 0.65 * Math.sqrt(count / max) } as CSSProperties
            }
          >
            <dt>Lv. {lv}</dt>
            <dd>
              {text.count(count)}
              <small className="report-unit">{text.servants}</small>
            </dd>
          </div>
        ))}
      </dl>
    );
  }

  static BondYears({
    groups,
    curYear,
    text,
    captureLocked,
  }: {
    groups: { year: number; count: number }[];
    curYear: number;
    layout: ReportLayout;
    text: ReportText;
    captureLocked?: boolean;
  }) {
    if (!groups.length) return <p className="caption">{text.copy.empty_hint}</p>;
    const years = [...groups].sort((left, right) => left.year - right.year);
    const max = Math.max(1, ...years.map((entry) => entry.count));

    return <Chart.YearPlot years={years} max={max} curYear={curYear} text={text} captureLocked={captureLocked} />;
  }

  private static YearPlot({
    years,
    max,
    curYear,
    text,
    captureLocked,
  }: {
    years: { year: number; count: number }[];
    max: number;
    curYear: number;
    text: ReportText;
    captureLocked?: boolean;
  }) {
    const plot = useRef<HTMLDivElement>(null);
    const [{ width, height }, setSize] = useState({ width: 320, height: 0 });
    useLayoutEffect(() => {
      const element = plot.current;
      if (!element) return;
      setSize({ width: element.clientWidth, height: element.clientHeight });
      const observer = new ResizeObserver(([{ contentRect }]) => {
        setSize({ width: contentRect.width, height: contentRect.height });
      });
      observer.observe(element);
      return () => observer.disconnect();
    }, []);

    // Keep a full four-digit year on one baseline, including when the plot spans multiple rows.
    const minStep = Math.max(31, ...years.map(({ count }) => text.count(count).length * 8 + 4));
    const capacity = Math.max(1, Math.floor(width / minStep));
    const rows = Math.ceil(years.length / capacity);
    const columns = Math.ceil(years.length / rows);
    const step = width / columns;
    const defaultHeight = 197;
    const rowHeight = Math.max(defaultHeight, height / rows);
    const yearLabelSpace = 26;
    const countLabelSpace = 36;
    const description = years.map(({ year, count }) => `${year}: ${text.count(count, text.items)}`).join(', ');
    const stems = years.map(({ year, count }, index) => {
      const column = index % columns;
      const x = (column + 0.5) * step;
      const baseline = (Math.floor(index / columns) + 1) * rowHeight - yearLabelSpace;
      const share = count / max;
      // Use a power closer to 1 than a square root to lift low counts modestly.
      const y = baseline - share ** 0.8 * (rowHeight - yearLabelSpace - countLabelSpace);
      const ink = year === curYear ? 'var(--progress-highlight)' : 'var(--history)';
      return { year, count, column, x, y, baseline, share, ink };
    });
    return (
      <div
        className={step < 38 ? 'years compact-years' : 'years'}
        ref={plot}
        style={{ minHeight: defaultHeight * rows }}
      >
        <svg width="100%" height="100%" role="img" aria-label={description}>
          <BondYearStems stems={stems} captureLocked={captureLocked} />
          {stems.map(({ year, count, column, x, y, baseline, share, ink }) => {
            const radius = 3 + 5 * share ** 0.65;
            const peak = count === max;
            const star = Array.from({ length: 10 }, (_, tip) => {
              const angle = (tip * Math.PI) / 5 - Math.PI / 2;
              const r = tip % 2 ? radius * 0.56 : radius;
              return `${x + r * Math.cos(angle)},${y + r * Math.sin(angle)}`;
            }).join(' ');
            const rays = peak
              ? [(-3 * Math.PI) / 4, -Math.PI / 2, -Math.PI / 4]
                  .map((angle) => {
                    const dx = Math.cos(angle);
                    const dy = Math.sin(angle);
                    const start = radius + 2;
                    const end = radius + 4.5;
                    return `M${x + start * dx},${y + start * dy}L${x + end * dx},${y + end * dy}`;
                  })
                  .join(' ')
              : undefined;
            return (
              <g key={year}>
                {column === 0 ? <line x2="100%" y1={baseline + 0.5} y2={baseline + 0.5} stroke="var(--line)" /> : null}
                <polygon points={star} fill={ink} />
                {rays && <path className="peak-rays" d={rays} stroke={ink} strokeLinecap="round" />}
                <text x={x} y={y - radius - (peak ? 9 : 5)} textAnchor="middle">
                  {text.count(count)}
                </text>
                <text x={x} y={baseline + 19} textAnchor="middle" fontWeight={year === curYear ? 700 : 400}>
                  {year}
                </text>
              </g>
            );
          })}
        </svg>
      </div>
    );
  }
}
