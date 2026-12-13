import iconIds from './icon-ids.json';
import { LocalizedName } from '../i18n/localized-name';
import type { Language, LocalizedNames, Url } from '../types/common';
import { AssetURL } from './asset-url';

type CatalogItem = keyof typeof iconIds.items;

export class ItemCatalog {
  private static readonly icons = { ...iconIds.items, ...iconIds.currencies, ...iconIds.materialTiers };

  // Extracted from chaldea-parser/data/mappings/item_names.json.
  // The original Japanese name is the mapping key when JP is empty.
  private static readonly names: Readonly<Record<CatalogItem, LocalizedNames>> = {
    lantern: {
      ja: 'カルデアの夢火',
      zh: '迦勒底梦火',
      zh_Hant: '迦勒底夢火',
      en: 'Lantern of Chaldea',
      ko: '칼데아의 몽화',
    },
    greatLantern: { ja: 'カルデアの大夢火', zh: '迦勒底大梦火', en: 'Great Lantern of Chaldea' },
    grail: { ja: '聖杯', zh: '圣杯', zh_Hant: '聖杯', en: 'Holy Grail', ko: '성배' },
    crystal: { ja: '伝承結晶', zh: '传承结晶', zh_Hant: '傳承結晶', en: 'Crystallized Lore', ko: '전승 결정' },
    svtAnonymous: {
      ja: '無記名霊基',
      zh: '无记名灵基',
      zh_Hant: '無記名靈基',
      en: 'Unregistered Spirit Origin',
      ko: '무기명 영기',
    },
  };

  static icon(item: keyof typeof ItemCatalog.icons): Url {
    return this.iconById(this.icons[item]);
  }

  static iconById(iconId: number, bordered = false): Url {
    return AssetURL.item(iconId, bordered);
  }

  static name(item: CatalogItem, language: Language): string | undefined {
    return LocalizedName.resolve(this.names[item], language);
  }
}
