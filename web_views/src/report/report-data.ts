import type { ChaldeaReport } from '../types/chaldea-report';
import type { Url } from '../types/common';
import { AtlasRequests } from '../network/atlas-requests';

type Rule = 'count' | 'days' | 'text' | 'url' | 'timestamp' | 'id' | 'absent' | 'year' | 'rank' | 'rate'
  | { record: Record<string, Rule> }
  | { list: Rule; limit: number }
  | { values: readonly (string | number)[] }
  | { variants: Rule[] }
  | { optional: Rule }
  | { nullable: Rule };

export class ReportData {
  private static readonly maxImageUrlLength = 2048;
  private static readonly imageHosts = new Set([
    ...Object.values(AtlasRequests.assetHosts), 'assets.chaldea.center', 'static.chaldea.center',
  ]);

  static parse(value: unknown): ChaldeaReport {
    const schema = this.schema();
    if (!this.matches(value, schema)) throw new Error('Invalid chaldea-report');
    const report = value as ChaldeaReport;
    if (!report.gachas && !report.warnings?.some(warning => warning.type === 'gacha')) {
      throw new Error('Invalid chaldea-report');
    }
    return report;
  }

  static async loadFixture(signal: AbortSignal): Promise<ChaldeaReport> {
    const response = await fetch('/fixtures/chaldea-report.example.json', { cache: 'no-store', signal });
    if (!response.ok) throw new Error('Fixture unavailable');
    return this.parse(await response.json());
  }

  static async readFile(file: File): Promise<ChaldeaReport> {
    if (file.size > 2_000_000) throw new Error('Fixture too large');
    return this.parse(JSON.parse(await file.text()));
  }

  static imageUrl(value: unknown): Url | undefined {
    if (typeof value !== 'string' || !value || value.length > this.maxImageUrlLength) return undefined;
    try {
      const url = new URL(value);
      if (url.protocol === 'https:' && this.imageHosts.has(url.host) && !url.username && !url.password) {
        return AtlasRequests.canonicalAssetUrl(url);
      }
    } catch {
      return undefined;
    }
  }

  private static schema(): Rule {
    const url = { optional: 'url' } as const;
    const stock = { record: { used: 'count', owned: 'count' } } as const;
    const selectedId = { optional: { nullable: 'id' } } as const;
    const names = {
      record: { ja: { optional: 'text' }, zh: { optional: 'text' }, zh_Hant: { optional: 'text' },
        en: { optional: 'text' }, ko: { optional: 'text' } },
    } as const;
    const bondServant = {
      svtId: 'id', bondLv: 'rank', maxBondLv: 'rank', image: url,
    } as const;
    const pool = {
      list: { record: { gachaId: 'id', num: 'count', imageId: 'id', openedAt: 'timestamp',
        closedAt: 'timestamp', name: 'text', banner: url } }, limit: 128,
    } as const;
    const quest = {
      list: { record: { questId: 'id', successNum: 'count', failNum: 'count', name: 'text',
        names: { optional: names }, spotId: 'id', spotImage: url } }, limit: 128,
    } as const;

    return { record: {
      v: { values: [1] }, page: { values: ['chaldea-report'] },
      lang: { values: ['ja', 'zh', 'zh_Hant', 'en', 'ko'] },
      region: { values: ['jp', 'cn', 'tw', 'na', 'kr'] }, curYear: 'year',
      build: { record: { appVer: 'text', buildNumber: 'count', generatedAt: 'timestamp',
        serverTime: { optional: { nullable: 'timestamp' } } } },
      warnings: { optional: { list: { variants: [
        { record: { type: { values: ['gacha', 'shop', 'unknownGacha'] }, params: 'absent' } },
        { record: { type: { values: ['appVer'] }, params: { record: { requiredAppVer: 'text' } } } },
        { record: { type: { values: ['gameData'] }, params: { record: { dataTimestamp: 'timestamp' } } } },
      ] }, limit: 5 } },
      master: { record: { name: 'text', gender: 'id', lv: 'count', equipId: 'id', figure: url,
        face: url, friendCodeMasked: 'text', createdAt: 'timestamp', totalLogin: 'count',
        ageDays: 'days', pushUserSvtId: selectedId, favoriteUserSvtId: selectedId,
        magusGrade: { optional: { values: ['cause', 'pride'] } } } },
      svts: { list: { record: { ...bondServant, userSvtId: 'id', lv: 'count', tdLv: 'count',
        dispLimitCount: 'count', names, rarityIcon: url, classIcon: url } }, limit: 256 },
      gachas: { optional: { record: { pulls: 'count', ssrs: 'count', ssrRate: 'rate',
        luckyGrade: 'text', luckyBagCount: 'count', top: pool, topThisYear: { optional: pool } } } },
      svtCollections: { record: { owned: 'count', released: 'count', ssrTdLvSum: 'count',
        byRarity: { list: { record: { rarity: 'rank', owned: 'count', released: 'count' } }, limit: 7 },
        byClass: { list: { record: { className: 'text', count: 'count' } }, limit: 9 } } },
      bonds: { record: { lv10Plus: 'count', lv15Plus: 'count', ceThisYear: 'count',
        releasedBondEquipCount: 'count',
        byLv: { optional: { list: { record: { lv: 'rank', count: 'count' } }, limit: 21 } },
        ceByYear: { list: { record: { year: 'year', count: 'count' } }, limit: 32 },
        svts: { list: { record: { ...bondServant, names: { optional: names } } }, limit: 256 } } },
      quests: { record: { free: quest, eventFree: quest, raid: quest, challengeFail: quest } },
      items: { record: {
        lantern: stock, greatLantern: stock, grail: stock,
        crystal: { record: { usedActive: 'count', usedAppend: 'count', owned: 'count' } },
        svtAnonymous: { record: { exchanges: 'count', owned: 'count' } },
      } },
    } };
  }

  private static matches(value: unknown, rule: Rule): boolean {
    if (typeof rule !== 'string') {
      if ('optional' in rule) return value === undefined || this.matches(value, rule.optional);
      if ('nullable' in rule) return value === null || this.matches(value, rule.nullable);
      if ('values' in rule) return rule.values.some((option) => value === option);
      if ('variants' in rule) return rule.variants.some(variant => this.matches(value, variant));
      if ('list' in rule) {
        return Array.isArray(value) && value.length <= rule.limit && value.every((entry) => this.matches(entry, rule.list));
      }
      if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
      const fields = value as Record<string, unknown>;
      return Object.entries(rule.record).every(([key, field]) => this.matches(fields[key], field));
    }

    switch (rule) {
      // The image loader applies the host allowlist so an unusable image can fall back independently.
      case 'url': return typeof value === 'string' && value.length <= this.maxImageUrlLength;
      case 'text': return typeof value === 'string' && value.length <= 512;
      case 'absent': return value === undefined;
      case 'rate': return typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 100;
      default:
        if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) return false;
        switch (rule) {
          case 'rank': return value <= 20;
          case 'year': return value >= 2015 && value <= 2100;
          case 'timestamp': return value <= 4_102_444_800;
          case 'days': return value <= 36_600;
          case 'count': return value <= 100_000_000;
          case 'id': return true;
        }
    }
  }
}
