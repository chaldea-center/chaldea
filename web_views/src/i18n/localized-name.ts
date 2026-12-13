import type { Language, LocalizedNames, Region } from '../types/common';

export class LocalizedName {
  // Match LocaleSettings.resolvedPreferredRegions in the Dart app.
  private static readonly fallback: Readonly<Record<Language, readonly Language[]>> = {
    ja: ['ja', 'en', 'zh', 'zh_Hant', 'ko'],
    zh: ['zh', 'zh_Hant', 'ja', 'en', 'ko'],
    zh_Hant: ['zh_Hant', 'zh', 'ja', 'en', 'ko'],
    en: ['en', 'ja', 'zh', 'zh_Hant', 'ko'],
    ko: ['ko', 'en', 'ja', 'zh', 'zh_Hant'],
  };

  private static readonly languageByRegion: Readonly<Record<Region, Language>> = {
    jp: 'ja',
    cn: 'zh',
    tw: 'zh_Hant',
    na: 'en',
    kr: 'ko',
  };

  static resolve(names: LocalizedNames | undefined, language: Language, preferredRegion?: Region): string | undefined {
    if (!names) return undefined;
    const preferred = preferredRegion === undefined ? undefined : names[this.languageByRegion[preferredRegion]];
    if (preferred?.trim()) return preferred;

    for (const candidate of this.fallback[language]) {
      const name = names[candidate];
      if (name?.trim()) return name;
    }
    return undefined;
  }
}
