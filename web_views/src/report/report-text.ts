import en from '../i18n/generated/en.json';
import ja from '../i18n/generated/ja.json';
import ko from '../i18n/generated/ko.json';
import zh from '../i18n/generated/zh.json';
import zhHant from '../i18n/generated/zh_Hant.json';
import type { ReportLayout } from './report-layout';
import type { Language, Region } from '../types/common';

export class ReportText {
  static readonly languages: readonly Language[] = ['ja', 'zh', 'zh_Hant', 'en', 'ko'];
  private static readonly luckKeys = {
    grandLucky: 'grand_lucky',
    lucky: 'lucky',
    middle: 'mid_lucky',
    notLucky: 'not_lucky',
    unlucky: 'unlucky',
    veryUnlucky: 'very_unlucky',
    unknown: 'unknown',
  } as const;

  readonly copy: typeof en;
  readonly locale: string;
  readonly number: Intl.NumberFormat;
  readonly calendar: Intl.DateTimeFormat;
  private readonly calendarMonthDay: Intl.DateTimeFormat;
  private readonly timeZone: string;

  constructor(
    readonly language: Language,
    readonly region: Region = 'jp',
  ) {
    this.locale = language === 'zh_Hant' ? 'zh-Hant' : language;
    this.copy = { en, ja, ko, zh, zh_Hant: zhHant }[language];
    this.number = new Intl.NumberFormat(this.locale);
    this.timeZone = { jp: 'Asia/Tokyo', cn: 'Asia/Shanghai', tw: 'Asia/Taipei', na: 'Etc/GMT+8', kr: 'Asia/Seoul' }[
      region
    ];
    const calendarOptions = { month: '2-digit', day: '2-digit', calendar: 'gregory', timeZone: this.timeZone } as const;
    this.calendar = new Intl.DateTimeFormat(this.locale, { ...calendarOptions, year: 'numeric' });
    this.calendarMonthDay = new Intl.DateTimeFormat(this.locale, calendarOptions);
  }

  message(key: keyof typeof en, values: Record<string, string | number>) {
    return this.copy[key].replace(/\{(\w+)\}/g, (match, name: string) => String(values[name] ?? match));
  }

  layoutName(layout: ReportLayout) {
    return this.copy[`report_layout.${layout}`];
  }

  count(value: number, unit = '') {
    return this.number.format(value) + unit;
  }

  qpUnits(value: number) {
    if (value < 10_000 || this.language === 'en' || this.language === 'ko') return '';
    const units = { ja: ['', '万', '億', '兆'], zh: ['', '万', '亿', '万亿'], zh_Hant: ['', '萬', '億', '兆'] }[
      this.language
    ];
    let result = '';
    for (const unit of units) {
      const group = value % 10_000;
      if (group) result = group + unit + result;
      value = Math.floor(value / 10_000);
    }
    return result;
  }

  percent(fraction: number, digits: number) {
    return new Intl.NumberFormat(this.locale, {
      style: 'percent',
      minimumFractionDigits: digits,
      maximumFractionDigits: digits,
    }).format(fraction);
  }

  gachaLuck(grade: string) {
    const keys = ReportText.luckKeys;
    if (!Object.hasOwn(keys, grade)) return undefined;
    const key = keys[grade as keyof typeof keys];
    return { label: this.copy[`chaldea_report_luck_${key}`], comment: this.copy[`chaldea_report_luck_${key}_desc`] };
  }

  get servants() {
    return { zh: ' 骑', zh_Hant: ' 騎', ja: ' 騎', ko: '기', en: '' }[this.language];
  }

  get items() {
    return { zh: ' 张', zh_Hant: ' 張', ja: ' 枚', ko: '장', en: '' }[this.language];
  }

  get noblePhantasmUnit() {
    return { zh: '宝', zh_Hant: '寶', ja: '', ko: '', en: '' }[this.language];
  }

  calendarRange(start: number, end: number) {
    const year = (time: number) => this.calendar.formatToParts(time).find((part) => part.type === 'year')?.value;
    const endCalendar = year(start) === year(end) ? this.calendarMonthDay : this.calendar;
    return `${this.calendar.format(start)} – ${endCalendar.format(end)}`;
  }

  calendarAge(createdAt: number, ageDays: number) {
    const localDate = new Intl.DateTimeFormat('en', {
      year: 'numeric',
      month: 'numeric',
      day: 'numeric',
      timeZone: this.timeZone,
    });
    const parts = Object.fromEntries(
      localDate.formatToParts(createdAt * 1000).map((part) => [part.type, Number(part.value)]),
    );
    const dayMs = 86_400_000;
    const start = Date.UTC(parts.year, parts.month - 1, parts.day);
    const end = new Date(start + ageDays * dayMs);
    let months = (end.getUTCFullYear() - parts.year) * 12 + end.getUTCMonth() - parts.month + 1;
    // Compare civil anniversaries at the destination month's last valid day.
    const anniversary = (count: number) => {
      const month = parts.month - 1 + count;
      const last = new Date(Date.UTC(parts.year, month + 1, 0)).getUTCDate();
      return Date.UTC(parts.year, month, Math.min(parts.day, last));
    };
    if (anniversary(months) > end.getTime()) months--;
    const day = (end.getTime() - anniversary(months)) / dayMs;
    return this.message('chaldea_report_since_account_created_date', {
      year: Math.floor(months / 12),
      month: months % 12,
      day,
    });
  }
}
