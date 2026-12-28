import type { ChaldeaReport } from '../types/chaldea-report';
import type { Url } from '../types/common';
import { AtlasRequests } from '../network/atlas-requests';

type Rule =
  | 'count'
  | 'days'
  | 'text'
  | 'url'
  | 'timestamp'
  | 'id'
  | 'absent'
  | 'year'
  | 'rank'
  | 'rate'
  | 'qp'
  | 'flag'
  | { record: Record<string, Rule> }
  | { list: Rule; limit: number }
  | { countMap: 'year' | 'rank'; limit: number }
  | { tuple: readonly Rule[] }
  | { values: readonly (string | number)[] }
  | { variants: Rule[] }
  | { optional: Rule }
  | { nullable: Rule };

export class ReportData {
  // Stock uses game item IDs. The QP artwork uses a different ID.
  static readonly itemIds = { qp: 1, lantern: 1000, greatLantern: 1001, grail: 7999 } as const;
  private static readonly maxImageUrlLength = 2048;
  private static readonly imageHosts = new Set([
    ...Object.values(AtlasRequests.assetHosts),
    'assets.chaldea.center',
    'static.chaldea.center',
  ]);

  static parse(value: unknown): ChaldeaReport {
    const schema = this.schema();
    if (!this.matches(value, schema)) throw new Error('Invalid chaldea-report');
    const report = value as ChaldeaReport;
    if (!report.gachas && !report.warnings?.some((warning) => warning.type === 'gacha')) {
      throw new Error('Invalid chaldea-report');
    }
    const summon = report.gachas;
    if (
      summon &&
      (summon.limitedPulls + summon.storyPulls + summon.unknownPulls !== summon.pulls ||
        (summon.estimatedStoryPulls ?? 0) > summon.storyPulls)
    ) {
      throw new Error('Invalid chaldea-report');
    }
    const slots = report.grandSupports ?? [];
    if (
      new Set(slots.map((slot) => slot.grandGraphId)).size !== slots.length ||
      slots.some(
        (slot) =>
          !slot.svt.userSvtId ||
          !slot.svt.svtId ||
          slot.equips.some((equip) => equip?.equipId === 0) ||
          (slot.equip2SkillChange && !slot.equips[1]),
      )
    ) {
      throw new Error('Invalid chaldea-report');
    }
    const battles = report.quests.grandBattles;
    if (
      battles &&
      (new Set(battles.map(({ warId }) => warId)).size !== battles.length ||
        battles.some(({ kind, clearNum }) => kind === 'grand-substitute' && clearNum === 0))
    ) {
      throw new Error('Invalid chaldea-report');
    }
    const raids = report.quests.part2FinalChapterRaids;
    if (raids && new Set(raids.map(({ raidDay }) => raidDay)).size !== raids.length) {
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

  // Update v1 in place until report links are made public. Each app version
  // bundles the report HTML with its matching Dart projector.
  private static schema(): Rule {
    const url = { optional: 'url' } as const;
    const stock = { record: { owned: 'count', used: 'count' } } as const;
    const { qp, lantern, greatLantern, grail } = this.itemIds;
    const selectedId = { optional: { nullable: 'id' } } as const;
    const localizedText = { optional: { nullable: 'text' } } as const;
    const names = {
      record: { ja: localizedText, zh: localizedText, zh_Hant: localizedText, en: localizedText, ko: localizedText },
    } as const;
    const pool = {
      list: {
        record: {
          gachaId: 'id',
          pulls: 'count',
          imageId: 'id',
          openedAt: 'timestamp',
          closedAt: 'timestamp',
          name: 'text',
        },
      },
      limit: 128,
    } as const;
    const quest = {
      list: { record: { questId: 'id', successNum: 'count', failNum: 'count', spotId: 'id', spotImage: url, names } },
      limit: 128,
    } as const;
    const consumedList = {
      list: { record: { itemId: 'id', count: 'count', iconId: { optional: 'id' } } },
      limit: 3,
    } as const;
    const skillLv = { values: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10] } as const;
    const appendLv = { nullable: skillLv } as const;
    const stat = { nullable: 'count' } as const;
    const equip = {
      nullable: { record: { equipId: 'id', limitCount: { values: [0, 1, 2, 3, 4] }, lv: 'count' } },
    } as const;

    return {
      record: {
        v: { values: [1] },
        page: { values: ['chaldea-report'] },
        lang: { values: ['ja', 'zh', 'zh_Hant', 'en', 'ko'] },
        region: { values: ['jp', 'cn', 'tw', 'na', 'kr'] },
        curYear: 'year',
        build: {
          record: {
            appVer: 'text',
            buildNumber: 'count',
            generatedAt: 'timestamp',
            serverTime: { optional: { nullable: 'timestamp' } },
          },
        },
        warnings: {
          optional: {
            list: {
              variants: [
                { record: { type: { values: ['gacha', 'shop'] }, params: 'absent' } },
                { record: { type: { values: ['unknownGacha'] }, params: { record: { count: 'count' } } } },
                { record: { type: { values: ['appVer'] }, params: { record: { requiredAppVer: 'text' } } } },
                { record: { type: { values: ['gameData'] }, params: { record: { dataTimestamp: 'timestamp' } } } },
              ],
            },
            limit: 5,
          },
        },
        master: {
          record: {
            name: 'text',
            gender: 'id',
            lv: 'count',
            figure: url,
            face: url,
            friendCodeMasked: 'text',
            createdAt: 'timestamp',
            totalLogin: 'count',
            ageDays: 'days',
            pushUserSvtId: selectedId,
            favoriteUserSvtId: selectedId,
            magusGrade: { optional: { values: ['cause', 'pride'] } },
            stone: 'count',
            quartzFragment: 'count',
            summonTicket: 'count',
          },
        },
        svts: {
          list: {
            record: {
              svtId: 'id',
              bondLv: 'rank',
              maxBondLv: 'rank',
              image: url,
              userSvtId: 'id',
              lv: 'count',
              tdLv: 'count',
              dispLimitCount: 'count',
              rarityIcon: url,
              classIcon: url,
              names,
            },
          },
          limit: 256,
        },
        grandSupports: {
          optional: {
            list: {
              record: {
                grandGraphId: { values: Array.from({ length: 11 }, (_, index) => 10001 + index) },
                grandClassId: 'id',
                frameType: 'rank',
                equip2SkillChange: { optional: 'flag' },
                svt: {
                  record: {
                    userSvtId: 'id',
                    svtId: 'id',
                    narrowFigure: url,
                    lv: 'count',
                    tdLv: { values: [0, 1, 2, 3, 4, 5] },
                    hp: stat,
                    atk: stat,
                    skillLvs: { tuple: [skillLv, skillLv, skillLv] },
                    appendLvs: { tuple: [appendLv, appendLv, appendLv, appendLv, appendLv] },
                  },
                },
                equips: { tuple: [equip, equip, equip] },
              },
            },
            limit: 11,
          },
        },
        gachas: {
          optional: {
            record: {
              pulls: 'count',
              ssrs: 'count',
              ssrRate: { optional: 'rate' },
              luckyGrade: 'text',
              luckyBagCount: 'count',
              friendPulls: 'count',
              limitedPulls: 'count',
              storyPulls: 'count',
              unknownPulls: 'count',
              estimatedStoryPulls: { optional: 'count' },
              top: pool,
              topThisYear: { optional: pool },
            },
          },
        },
        svtCollections: {
          record: {
            owned: 'count',
            released: 'count',
            ssrTdLvSum: 'count',
            lv100: 'count',
            lv120: 'count',
            skillActive10: 'count',
            skillAll10: 'count',
            skillActive9: 'count',
            skillAll9: 'count',
            byRarity: { list: { record: { rarity: 'rank', owned: 'count', released: 'count' } }, limit: 7 },
            byClass: { list: { record: { classId: 'id', owned: 'count', released: 'count' } }, limit: 9 },
          },
        },
        bonds: {
          record: {
            lv10Plus: 'count',
            lv15Plus: 'count',
            releasedCeCount: 'count',
            byLv: { optional: { countMap: 'rank', limit: 21 } },
            ceByYear: { countMap: 'year', limit: 32 },
          },
        },
        quests: {
          record: {
            free: quest,
            eventFree: quest,
            raid: quest,
            challengeFail: quest,
            part2FinalChapterRaids: {
              optional: {
                list: {
                  record: {
                    raidDay: 'id',
                    clearNum: 'count',
                    classId: 'id',
                  },
                },
                limit: 8,
              },
            },
            grandBattles: {
              optional: {
                list: {
                  record: {
                    warId: 'id',
                    clearNum: 'count',
                    classId: 'id',
                    kind: { values: ['grand-duel', 'grand-substitute'] },
                  },
                },
                limit: 64,
              },
            },
          },
        },
        items: {
          record: {
            byId: {
              record: {
                [qp]: { record: { owned: 'qp', used: 'qp' } },
                [lantern]: stock,
                [greatLantern]: stock,
                [grail]: stock,
              },
            },
            crystal: { record: { usedActive: 'count', usedAppend: 'count', owned: 'count' } },
            svtAnonymous: { record: { exchanges: 'count', owned: 'count' } },
            consumedTop: { record: { gold: consumedList, silver: consumedList, bronze: consumedList } },
          },
        },
      },
    };
  }

  private static matches(value: unknown, rule: Rule): boolean {
    if (typeof rule !== 'string') {
      if ('optional' in rule) return value === undefined || this.matches(value, rule.optional);
      if ('nullable' in rule) return value === null || this.matches(value, rule.nullable);
      if ('values' in rule) return rule.values.some((option) => value === option);
      if ('variants' in rule) return rule.variants.some((variant) => this.matches(value, variant));
      if ('tuple' in rule)
        return (
          Array.isArray(value) &&
          value.length === rule.tuple.length &&
          rule.tuple.every((field, index) => this.matches(value[index], field))
        );
      if ('list' in rule) {
        return (
          Array.isArray(value) && value.length <= rule.limit && value.every((entry) => this.matches(entry, rule.list))
        );
      }
      if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
      const fields = value as Record<string, unknown>;
      if ('countMap' in rule) {
        const entries = Object.entries(fields);
        return (
          entries.length <= rule.limit &&
          entries.every(([key, count]) => {
            const number = Number(key);
            return String(number) === key && this.matches(number, rule.countMap) && this.matches(count, 'count');
          })
        );
      }
      return Object.entries(rule.record).every(([key, field]) => this.matches(fields[key], field));
    }

    switch (rule) {
      // The image loader applies the host allowlist so an unusable image can fall back independently.
      case 'url':
        return typeof value === 'string' && value.length <= this.maxImageUrlLength;
      case 'text':
        return typeof value === 'string' && value.length <= 512;
      case 'absent':
        return value === undefined;
      case 'flag':
        return typeof value === 'boolean';
      case 'rate':
        return typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 100;
      default:
        if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) return false;
        switch (rule) {
          case 'rank':
            return value <= 20;
          case 'year':
            return value >= 2015 && value <= 2100;
          case 'timestamp':
            return value <= 4_102_444_800;
          case 'days':
            return value <= 36_600;
          case 'count':
            return value <= 100_000_000;
          case 'id':
          case 'qp':
            return true;
        }
    }
  }
}
