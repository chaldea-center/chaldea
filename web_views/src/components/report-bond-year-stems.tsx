import { Component, createRef, type ReactNode } from 'react';

interface YearStem {
  year: number;
  x: number;
  y: number;
  baseline: number;
  ink: string;
}

interface Flight {
  start: number;
  travel: number;
  phase: number;
  turns: number;
  orbit: number;
  radius: number;
  seconds: number;
}

interface StarFlight extends Flight {
  originalStart: number;
  direction: number;
  angle: number;
}

interface Point {
  x: number;
  y: number;
  depth: number;
}

interface StemProps {
  stems: YearStem[];
  captureLocked?: boolean;
}

export class BondYearStems extends Component<StemProps, { time: number }> {
  private static readonly duration = 5.4;
  private static readonly entryRatio = 0.25;
  private static readonly minimumHeight = 12;
  private static readonly fullOrbitHeight = 56;
  private static readonly flights: readonly Flight[] = [
    { start: 0, travel: 0.33, phase: 0.64, turns: 0.72, orbit: 8.6, radius: 2.45, seconds: 4.8 },
    { start: 0.04, travel: 0.49, phase: 0.58, turns: 1.2, orbit: 10.2, radius: 2.85, seconds: 6.1 },
    { start: 0.13, travel: 0.51, phase: 0.48, turns: 1.55, orbit: 8.8, radius: 2.05, seconds: 7.2 },
    { start: 0.3, travel: 0.55, phase: 0.62, turns: 1.42, orbit: 10.6, radius: 2.65, seconds: 6.8 },
    { start: 0.42, travel: 0.58, phase: 0.62, turns: 1.72, orbit: 8.5, radius: 2.25, seconds: 7.6 },
    { start: 0.5, travel: 0.49, phase: 0.76, turns: 1.08, orbit: 7.3, radius: 2.85, seconds: 5.5 },
  ];

  state = { time: 0 };
  private readonly group = createRef<SVGGElement>();
  private observer?: IntersectionObserver;
  private motion?: MediaQueryList;
  private inView = false;
  private frame?: number;
  private startedAt?: number;
  private lastDraw = 0;

  componentDidMount() {
    this.motion = window.matchMedia('(prefers-reduced-motion: reduce)');
    this.motion.addEventListener('change', this.stopWhenHidden);
    document.addEventListener('visibilitychange', this.stopWhenHidden);
    this.stopWhenHidden();
    const plot = this.group.current?.ownerSVGElement;
    if (!plot || typeof IntersectionObserver !== 'function') return;
    this.observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting || entry.intersectionRatio === 0) {
          if (this.inView) this.stop(0);
          this.inView = false;
        } else if (!this.inView && entry.intersectionRatio >= BondYearStems.entryRatio) {
          this.inView = true;
          if (
            this.props.captureLocked ||
            this.motion?.matches ||
            document.hidden ||
            !this.props.stems.some(({ baseline, y }) => baseline - y >= BondYearStems.minimumHeight)
          )
            return;
          this.startedAt = undefined;
          this.lastDraw = 0;
          this.frame = requestAnimationFrame(this.animate);
        }
      },
      { threshold: [0, BondYearStems.entryRatio] },
    );
    this.observer.observe(plot);
  }

  componentDidUpdate(previous: Readonly<StemProps>) {
    if (this.props.captureLocked && !previous.captureLocked) this.stop(BondYearStems.duration);
  }

  componentWillUnmount() {
    this.observer?.disconnect();
    this.motion?.removeEventListener('change', this.stopWhenHidden);
    document.removeEventListener('visibilitychange', this.stopWhenHidden);
    if (this.frame !== undefined) cancelAnimationFrame(this.frame);
  }

  private stopWhenHidden = () => {
    if (this.motion?.matches || document.hidden) this.stop(BondYearStems.duration);
  };

  private stop(time: number) {
    if (this.frame !== undefined) cancelAnimationFrame(this.frame);
    this.frame = undefined;
    this.setState((state) => (state.time === time ? null : { time }));
  }

  private animate = (stamp: number) => {
    this.startedAt ??= stamp;
    const time = Math.min(BondYearStems.duration, (stamp - this.startedAt) / 1000);
    if (time === BondYearStems.duration) {
      this.frame = undefined;
      this.setState({ time });
      return;
    }
    if (time - this.lastDraw >= 1 / 30) {
      this.lastDraw = time;
      this.setState({ time });
    }
    this.frame = requestAnimationFrame(this.animate);
  };

  render() {
    const time = this.props.captureLocked ? BondYearStems.duration : this.state.time;
    return <g ref={this.group}>{this.props.stems.map((stem) => BondYearStems.renderStem(stem, time))}</g>;
  }

  private static renderStem(stem: YearStem, time: number) {
    const { year, x, y, baseline, ink } = stem;
    const line = <line key={year} x1={x} x2={x} y1={baseline} y2={y} stroke={ink} />;
    const height = baseline - y;
    if (height < this.minimumHeight) return line;

    const flights = this.flights;
    const short = height < this.fullOrbitHeight;
    const selected =
      height >= 120 ? flights : height < 20 ? [flights[0], flights[5]] : [flights[0], flights[2], flights[5]];
    const scale = Math.min(1, (height - this.minimumHeight) / (this.fullOrbitHeight - this.minimumHeight));
    const lowerMargin = short ? Math.max(2, height * 0.1) : 8;
    const upperMargin = short ? Math.max(5, height * 0.2) : 15;
    const bottom = baseline - lowerMargin;
    const travel = height - lowerMargin - upperMargin;
    const behind: ReactNode[] = [];
    const ahead: ReactNode[] = [];
    this.distribute(selected, scale, year).forEach((star, index) => {
      const progress = (star.phase + time / star.seconds) % 1;
      const fade = Math.min(1, progress / 0.12, (1 - progress) / 0.15);
      const tailGain = short && index !== year % selected.length ? 0.3 : 1;
      const tailStart = Math.max(0, progress - 0.55 / star.turns);
      for (let segment = 0; segment < 5; segment++) {
        const points = Array.from({ length: 5 }, (_, sample) =>
          this.position(x, bottom, travel, star, tailStart + ((progress - tailStart) * (segment + sample / 4)) / 5),
        );
        const front = points[2].depth >= 0;
        (front ? ahead : behind).push(
          <polyline
            key={`${index}-${segment}`}
            points={points.map(this.coordinates).join(' ')}
            fill="none"
            stroke="var(--bond-year-spark)"
            strokeWidth={front ? 1 : 0.85}
            strokeLinecap="round"
            strokeLinejoin="round"
            opacity={tailGain * fade * (0.13 + 0.085 * segment) * (front ? 1 : 0.64)}
          />,
        );
      }
      const point = this.position(x, bottom, travel, star, progress);
      const front = point.depth >= 0;
      (front ? ahead : behind).push(
        <polygon
          key={index}
          points={this.sparkle(point, star.radius * (front ? 1 : 0.83))}
          fill="var(--bond-year-spark)"
          opacity={fade * (front ? 0.76 : 0.53)}
        />,
      );
    });
    return (
      <g key={year} data-bond-year-sparks={year}>
        <g aria-hidden="true">{behind}</g>
        {line}
        <g aria-hidden="true">{ahead}</g>
      </g>
    );
  }

  private static distribute(flights: readonly Flight[], scale: number, year: number): StarFlight[] {
    // Seed by year so position changes, rerenders and captures use the same flights.
    let seed = Math.imul(year, 2654435761) >>> 0;
    const random = () => {
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
      return seed / 2 ** 32;
    };
    const rotation = random();
    const directions = flights.map(() => (random() < 0.5 ? -1 : 1));
    if (directions.every((direction) => direction === directions[0])) directions[directions.length - 1] *= -1;
    const anchors = flights.map((flight) => flight.start + flight.travel * flight.phase);
    const first = anchors[0];
    const last = anchors[anchors.length - 1];
    return flights.map((flight, index) => {
      const phase = flight.phase + (random() - 0.5) * 0.16;
      const direction = directions[index];
      const initialAngle = rotation + (index + 0.36 * (random() - 0.5)) / flights.length;
      const target = first + ((last - first) * index) / (flights.length - 1);
      const offset = 0.85 * (target - anchors[index]) - flight.travel * (phase - flight.phase);
      return {
        ...flight,
        phase,
        direction,
        angle: initialAngle - direction * flight.turns * phase,
        start: Math.max(0, Math.min(1 - flight.travel, flight.start + offset)),
        originalStart: flight.start,
        orbit: flight.orbit * (0.28 + 0.72 * scale),
        radius: flight.radius * (0.48 + 0.52 * scale),
      };
    });
  }

  private static position(x: number, bottom: number, travel: number, star: StarFlight, progress: number): Point {
    const angle = 2 * Math.PI * (star.angle + star.direction * star.turns * progress);
    const originalLift = star.originalStart + star.travel * progress;
    return {
      x: x + star.orbit * (1 - 0.2 * originalLift) * Math.sin(angle),
      y: bottom - travel * (star.start + star.travel * progress),
      depth: Math.cos(angle),
    };
  }

  private static sparkle(point: Point, radius: number): string {
    return Array.from({ length: 8 }, (_, index) => {
      const angle = (index * Math.PI) / 4 - Math.PI / 2 + 0.12 * point.depth;
      const arm = radius * (index % 2 ? 0.36 : 1);
      return this.coordinates({ x: point.x + Math.cos(angle) * arm, y: point.y + Math.sin(angle) * arm });
    }).join(' ');
  }

  private static coordinates({ x, y }: { x: number; y: number }): string {
    return `${x.toFixed(2)},${y.toFixed(2)}`;
  }
}
