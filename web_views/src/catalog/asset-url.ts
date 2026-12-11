import type { Region, Url } from '../types/common';

export class AssetURL {
  static readonly atlasHost = 'static.atlasacademy.io';
  static readonly summonBackground: Url = 'https://assets.chaldea.center/images/summon_bg.jpg';

  static item(iconId: number, bordered = false): Url {
    return this.publicAsset(`Items/${iconId}${bordered ? '_bordered' : ''}.png`);
  }

  static classIcon(iconId: number): Url {
    return this.publicAsset(`ClassIcons/class3_${iconId}.png`);
  }

  static summonBanner(imageId: number, region: Region): Url | undefined {
    return imageId > 0 ? this.publicAsset(`SummonBanners/img_summon_${imageId}.png`, region) : undefined;
  }

  static equipFace(equipId: number, region: Region = 'jp'): Url {
    // Region-specific CEs use eight-digit IDs starting with 90. The same ID can exist in multiple regions.
    const assetRegion = /^90\d{6}$/.test(String(equipId)) ? region : 'jp';
    return this.publicAsset(`EquipFaces/f_${equipId}0.png`, assetRegion);
  }

  static grandServantList(name: string): Url {
    return this.extracted(`GrandServantList/DownloadGrandServantListAtlas1/${name}.png`);
  }

  static battleCommon(name: string): Url {
    return this.extracted(`Battle/Common/CommonUIAtlas/${name}.png`);
  }

  static eventAtlas(name: string): Url {
    return this.extracted(`Event/DownloadEvent/DownloadEventAtlas1/${name}.png`);
  }

  static classIconAtlas(name: string): Url {
    return this.extracted(`ClassIcons/DownloadClassIcons/DownloadClassIconsAtlas/${name}.png`);
  }

  static eventUi(name: string): Url {
    return this.publicAsset(`EventUI/${name}.png`);
  }

  static magusGrade(grade: 'cause' | 'pride'): Url {
    return grade === 'pride' ? this.publicAsset('ClassIcons/icon_grade_2.png') : this.battleCommon('icon_grade_1');
  }

  static servantRole(role: 'push' | 'favorite'): Url {
    return this.extracted(`Terminal/Info/CommonUIAtlas/icon_${role === 'push' ? 'push' : 'choice'}.png`);
  }

  private static publicAsset(path: string, region: Region = 'jp'): Url {
    return `https://${this.atlasHost}/${region.toUpperCase()}/${path}`;
  }

  private static extracted(path: string): Url {
    return `https://${this.atlasHost}/file/aa-fgo-extract-jp/${path}`;
  }
}
