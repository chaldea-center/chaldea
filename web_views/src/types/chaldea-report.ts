import type { Language, LocalizedNames, Region, Url } from './common';

export interface ReportMaster {
  name: string;
  gender: number;
  lv: number;
  figure?: Url;
  face?: Url;
  friendCodeMasked: string;
  createdAt: number;
  totalLogin: number;
  ageDays: number;
  pushUserSvtId?: number | null;
  favoriteUserSvtId?: number | null;
  magusGrade?: 'cause' | 'pride';
  stone: number;
  quartzFragment: number;
  summonTicket: number;
}

export interface ReportServant {
  userSvtId: number;
  svtId: number;
  bondLv: number;
  maxBondLv: number;
  image?: Url;
  lv: number;
  tdLv: number;
  dispLimitCount: number;
  rarityIcon?: Url;
  classIcon?: Url;
  names: LocalizedNames;
}

interface GrandSupportEquip {
  equipId: number;
  limitCount: number;
  lv: number;
}

export interface ReportGrandSupport {
  grandGraphId: number;
  grandClassId: number;
  frameType: number;
  equip2SkillChange?: boolean;
  svt: {
    userSvtId: number;
    svtId: number;
    narrowFigure?: Url;
    lv: number;
    tdLv: number;
    hp: number | null;
    atk: number | null;
    skillLvs: [number, number, number];
    appendLvs: [number | null, number | null, number | null, number | null, number | null];
  };
  equips: [GrandSupportEquip | null, GrandSupportEquip | null, GrandSupportEquip | null];
}

export type GachaLuckyGrade = 'grandLucky' | 'lucky' | 'middle' | 'notLucky' | 'unlucky' | 'veryUnlucky' | 'unknown';

export interface ReportGacha {
  gachaId: number;
  pulls: number;
  imageId: number;
  openedAt: number;
  closedAt: number;
  name: string;
}

export interface ReportQuest {
  questId: number;
  successNum: number;
  failNum: number;
  spotId: number;
  spotImage?: Url;
  names: LocalizedNames;
}

export interface GrandBattleCount {
  warId: number;
  clearNum: number;
  classId: number;
  kind: 'grand-duel' | 'grand-substitute';
}

export interface Part2FinalChapterRaid {
  raidDay: number;
  clearNum: number;
  classId: number;
}

export interface RarityCount {
  rarity: number;
  owned: number;
  released: number;
}

export interface ConsumedItem {
  itemId: number;
  count: number;
  iconId?: number;
}

export interface ClassCount {
  classId: number;
  owned: number;
  released: number;
}

interface ItemStock {
  owned: number;
  used: number;
}

export type ReportWarning =
  | { type: 'gacha' | 'shop'; params?: never }
  | { type: 'unknownGacha'; params: { count: number } }
  | { type: 'appVer'; params: { requiredAppVer: string } }
  | { type: 'gameData'; params: { dataTimestamp: number } };

export interface ChaldeaReport {
  v: 1;
  page: 'chaldea-report';
  lang: Language;
  region: Region;
  curYear: number;
  build: { appVer: string; buildNumber: number; generatedAt: number; serverTime?: number | null };
  warnings?: ReportWarning[];
  master: ReportMaster;
  svts: ReportServant[];
  grandSupports?: ReportGrandSupport[];
  gachas?: {
    pulls: number;
    ssrs: number;
    ssrRate?: number;
    luckyGrade: GachaLuckyGrade;
    luckyBagCount: number;
    friendPulls: number;
    limitedPulls: number;
    storyPulls: number;
    unknownPulls: number;
    estimatedStoryPulls?: number;
    top: ReportGacha[];
    topThisYear?: ReportGacha[];
  };
  svtCollections: {
    owned: number;
    released: number;
    ssrTdLvSum: number;
    lv100: number;
    lv120: number;
    skillActive10: number;
    skillAll10: number;
    skillActive9: number;
    skillAll9: number;
    byRarity: RarityCount[];
    byClass: ClassCount[];
  };
  bonds: {
    lv10Plus: number;
    lv15Plus: number;
    releasedCeCount: number;
    byLv?: Record<number, number>;
    ceByYear: Record<number, number>;
  };
  quests: Record<'free' | 'eventFree' | 'raid' | 'challengeFail', ReportQuest[]> & {
    grandBattles?: GrandBattleCount[];
    part2FinalChapterRaids?: Part2FinalChapterRaid[];
  };
  items: {
    byId: Record<number, ItemStock>;
    crystal: { usedActive: number; usedAppend: number; owned: number };
    svtAnonymous: { exchanges: number; owned: number };
    consumedTop: { gold: ConsumedItem[]; silver: ConsumedItem[]; bronze: ConsumedItem[] };
  };
}
