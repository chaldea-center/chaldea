import type { Language, LocalizedNames, Region, Url } from './common';

export interface ReportMaster {
  name: string;
  gender: number;
  lv: number;
  equipId: number;
  figure?: Url;
  face?: Url;
  friendCodeMasked: string;
  createdAt: number;
  totalLogin: number;
  ageDays: number;
  pushUserSvtId?: number | null;
  favoriteUserSvtId?: number | null;
  magusGrade?: 'cause' | 'pride';
}

export interface BondServant {
  svtId: number;
  bondLv: number;
  maxBondLv: number;
  names?: LocalizedNames;
  image?: Url;
}

export interface ReportServant extends BondServant {
  userSvtId: number;
  lv: number;
  tdLv: number;
  dispLimitCount: number;
  names: LocalizedNames;
  rarityIcon?: Url;
  classIcon?: Url;
}

export interface ReportGacha {
  gachaId: number;
  num: number;
  imageId: number;
  openedAt: number;
  closedAt: number;
  name: string;
  banner?: Url;
}

export interface ReportQuest {
  questId: number;
  successNum: number;
  failNum: number;
  name: string;
  names?: LocalizedNames;
  spotId: number;
  spotImage?: Url;
}

export interface RarityCount {
  rarity: number;
  owned: number;
  released: number;
}

export interface ClassCount {
  className: string;
  count: number;
}

interface ItemStock {
  used: number;
  owned: number;
}

export type ReportWarning =
  | { type: 'gacha' | 'shop' | 'unknownGacha'; params?: never }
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
  gachas?: {
    pulls: number;
    ssrs: number;
    ssrRate: number;
    luckyGrade: string;
    luckyBagCount: number;
    top: ReportGacha[];
    topThisYear?: ReportGacha[];
  };
  svtCollections: { owned: number; released: number; byRarity: RarityCount[]; byClass: ClassCount[]; ssrTdLvSum: number };
  bonds: {
    lv10Plus: number;
    lv15Plus: number;
    ceThisYear: number;
    releasedBondEquipCount: number;
    byLv?: { lv: number; count: number }[];
    ceByYear: { year: number; count: number }[];
    svts: BondServant[];
  };
  quests: Record<'free' | 'eventFree' | 'raid' | 'challengeFail', ReportQuest[]>;
  items: {
    lantern: ItemStock;
    greatLantern: ItemStock;
    grail: ItemStock;
    crystal: { usedActive: number; usedAppend: number; owned: number };
    svtAnonymous: { exchanges: number; owned: number };
  };
}
