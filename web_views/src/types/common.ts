export type Language = 'ja' | 'zh' | 'zh_Hant' | 'en' | 'ko';
export type Region = 'jp' | 'cn' | 'tw' | 'na' | 'kr';
export type Url = string;
export type LocalizedNames = Readonly<Partial<Record<Language, string | null>>>;
