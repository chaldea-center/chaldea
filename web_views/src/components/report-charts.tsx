import { useId, useLayoutEffect, useRef, useState, type CSSProperties } from 'react';
import type { ClassCount, RarityCount } from '../types/chaldea-report';
import type { ReportLayout } from '../report/report-layout';
import { ClassIcons } from '../catalog/class-icons';
import type { ReportText } from '../report/report-text';
import { ReportAsset } from './report-image';

interface Sector {
  group: ClassCount;
  portion: number;
  start: number;
  end: number;
  dx: number;
  dy: number;
  color: string;
}

export class Chart {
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
    const x = (value: number) => left + (right - left) * (value - min) / (max - min);
    const y = (value: number) => baseline - 92 * Math.exp(-0.5 * ((value - mean) / deviation) ** 2);
    const curve = (end: number) => Array.from({ length: 65 }, (_, index) => {
      const value = min + (end - min) * index / 64;
      return `${x(value).toFixed(2)} ${y(value).toFixed(2)}`;
    }).join('L');
    const visibleRate = Math.max(min, Math.min(rate, max));
    const markerX = x(visibleRate);
    const markerY = y(visibleRate);
    const description = [text.copy.report_summon_rate, text.percent(rate / 100, 2), grade].filter(Boolean).join(' · ');
    return <svg className="summon-distribution" viewBox="0 0 440 116" role="img" aria-label={description}>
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
      {visibleRate === rate ? <circle className="summon-marker" cx={markerX} cy={markerY} r={4.5} />
        : <path className="summon-marker" d={`M${markerX} ${markerY - 5}v10l${rate < min ? -7 : 7} -5Z`} />}
    </svg>;
  }

  static Rarity({ groups, text }: { groups: RarityCount[]; text: ReportText }) {
    if (!groups.length) return <p className="caption">{text.copy.empty_hint}</p>;
    return <div className="by-rarity">{groups.map(({ rarity, owned, released }) => {
      const count = `${text.count(owned)}/${text.count(released)}`;
      const width = Math.max(32, count.length * 8);
      const strength = .4 + .12 * Math.min(5, Math.max(0, rarity));
      return <div className="rarity" key={rarity}>
        <span className="rarity-label" aria-label={`${text.copy.rarity} ${rarity}`}>{rarity}<span aria-hidden="true">★</span></span>
        <div className="track" aria-hidden="true">
          <span style={{ width: `${released ? Math.min(100, 100 * owned / released) : 0}%`, opacity: strength }} />
        </div>
        <svg className="rarity-count" viewBox={`0 0 ${width} 16`} preserveAspectRatio="xMaxYMid meet"
          role="img" aria-label={count}>
          <text x={width} y={12} textAnchor="end">{count}</text>
        </svg>
      </div>;
    })}</div>;
  }

  private static sectors(groups: ClassCount[]): Sector[] {
    const total = groups.reduce((sum, group) => sum + group.count, 0);
    let angle = -Math.PI / 2;
    return groups.flatMap((group, index) => {
      if (!group.count) return [];
      const portion = group.count / total;
      const end = angle + 2 * Math.PI * portion;
      const middle = (angle + end) / 2;
      const sector = { group, portion, start: angle, end, dx: Math.cos(middle), dy: Math.sin(middle),
        color: `var(--chart-${index % 9 + 1})` };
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
    const position = (coordinate: number) => `${(coordinate + 130) / 260 * 100}%`;
    const iconSize = `${24 / 260 * 100}%`;
    const description = sectors.map(({ group }) => `${group.className} ${text.count(group.count, text.servants)}`).join(', ');
    return <>
      <svg className="class-pie" role="img" aria-label={`${text.copy.svt_class} · ${description}`}>
        {/* Only the sectors use a scaled coordinate system. Labels stay in CSS pixels. */}
        <svg viewBox="-130 -130 260 260">
          {sectors.map(({ group, portion, start, end, color }) => {
            const halfGap = Math.min(.012, (end - start) / 4);
            const from = start + halfGap;
            const to = end - halfGap;
            const large = to - from > Math.PI ? 1 : 0;
            return <g key={group.className}>
              <title>{group.className} · {text.count(group.count, text.servants)}</title>
              {portion === 1 ? <circle r={(outer + inner) / 2} fill="none" stroke={color} strokeWidth={outer - inner} />
                : <path fill={color} d={`M${point(outer, from)} A${outer} ${outer} 0 ${large} 1 ${point(outer, to)}
                  L${point(inner, to)} A${inner} ${inner} 0 ${large} 0 ${point(inner, from)} Z`} />}
            </g>;
          })}
        </svg>
        {sectors.map(({ group, dx, dy }) => {
          const src = ClassIcons.icon(group.className);
          return <g key={`label-${group.className}`} className="pie-label" pointerEvents="none">
            {src ? <ReportAsset src={src}>{(data) => data
              ? <image href={data} x={position(outer * dx - 12)} y={position(outer * dy - 12)}
                width={iconSize} height={iconSize} /> : null}</ReportAsset> : null}
            <text x={position(86 * dx)} y={position(86 * dy)} textAnchor="middle" dominantBaseline="central">{text.count(group.count)}</text>
          </g>;
        })}
      </svg>
      {details ? <ul className="chart-details">{sectors.map(({ group }) => <li key={group.className}>
        {group.className} · {text.count(group.count)}<small className="report-unit">{text.servants}</small>
      </li>)}</ul> : null}
    </>;
  }

  static BondLevels({ groups, layout, text }: { groups: { lv: number; count: number }[]; layout: ReportLayout; text: ReportText }) {
    if (!groups.length) return <p className="caption">{text.copy.empty_hint}</p>;
    const max = Math.max(1, ...groups.map((entry) => entry.count));
    const counts = new Map(groups.map(({ lv, count }) => [lv, count]));
    const levels = layout === 'chaldea-star-chart' ? Array.from({ length: Math.max(15, ...counts.keys()) + 1 },
      (_, lv) => ({ lv, count: counts.get(lv) ?? 0 })) : [...groups].sort((left, right) => left.lv - right.lv);
    return <dl className="bond-levels">{levels.map(({ lv, count }) => <div key={lv}
      className={count === max ? 'peak' : count ? undefined : 'empty'}
      style={{ '--share': `${100 * count / max}%`, '--tone': .10 + .65 * Math.sqrt(count / max) } as CSSProperties}>
      <dt>Lv. {lv}</dt><dd>{text.count(count)}<small className="report-unit">{text.servants}</small></dd>
    </div>)}</dl>;
  }

  static BondYears({ groups, curYear, layout, text }: {
    groups: { year: number; count: number }[]; curYear: number; layout: ReportLayout; text: ReportText;
  }) {
    if (!groups.length) return <p className="caption">{text.copy.empty_hint}</p>;
    const years = [...groups].sort((left, right) => left.year - right.year);
    const max = Math.max(1, ...years.map((entry) => entry.count));

    return <Chart.YearPlot years={years} max={max} curYear={curYear} inset={layout === 'companion-album'} text={text} />;
  }

  private static YearPlot({ years, max, curYear, inset, text }: {
    years: { year: number; count: number }[]; max: number; curYear: number; inset: boolean; text: ReportText;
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
    const fitSummary = inset && rows === 1;
    const rowHeight = fitSummary && height > 0 ? height : defaultHeight;
    const yearLabelSpace = 26;
    const countLabelSpace = 36;
    const description = years.map(({ year, count }) => `${year}: ${text.count(count, text.items)}`).join(', ');
    const plotClass = ['years', step < 38 && 'compact-years', inset && 'album-years',
      fitSummary && 'fit-bond-summary'].filter(Boolean).join(' ');
    return <div className={plotClass} ref={plot}>
      <svg width="100%" height={defaultHeight * rows} role="img" aria-label={description}>
        {years.map(({ year, count }, index) => {
          const column = index % columns;
          const x = (column + .5) * step;
          const baseline = (Math.floor(index / columns) + 1) * rowHeight - yearLabelSpace;
          const share = count / max;
          // Use a power closer to 1 than a square root to lift low counts modestly.
          const y = baseline - share ** .8 * (rowHeight - yearLabelSpace - countLabelSpace);
          const ink = year === curYear ? 'var(--ink)' : 'var(--history)';
          const radius = 3 + 5 * share ** .65;
          const peak = count === max;
          const star = Array.from({ length: 10 }, (_, tip) => {
            const angle = tip * Math.PI / 5 - Math.PI / 2;
            const r = tip % 2 ? radius * .56 : radius;
            return `${x + r * Math.cos(angle)},${y + r * Math.sin(angle)}`;
          }).join(' ');
          const rays = peak ? [-3 * Math.PI / 4, -Math.PI / 2, -Math.PI / 4].map(angle => {
            const dx = Math.cos(angle);
            const dy = Math.sin(angle);
            const start = radius + 2;
            const end = radius + 4.5;
            return `M${x + start * dx},${y + start * dy}L${x + end * dx},${y + end * dy}`;
          }).join(' ') : undefined;
          return <g key={year}>
            {column === 0 ? <line x2="100%" y1={baseline + .5} y2={baseline + .5} stroke="var(--line)" /> : null}
            <line x1={x} x2={x} y1={baseline} y2={y} stroke={ink} />
            <polygon points={star} fill={ink} />
            {rays && <path className="peak-rays" d={rays} stroke={ink} strokeLinecap="round" />}
            <text x={x} y={y - radius - (peak ? 9 : 5)} textAnchor="middle">{text.count(count)}</text>
            <text x={x} y={baseline + 19} textAnchor="middle" fontWeight={year === curYear ? 700 : 400}>{year}</text>
          </g>;
        })}
      </svg>
    </div>;
  }
}
