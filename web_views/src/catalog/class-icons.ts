import iconIds from './icon-ids.json';
import type { Url } from '../types/common';

export class ClassIcons {
  static icon(group: string): Url | undefined {
    if (!Object.prototype.hasOwnProperty.call(iconIds.classes, group)) return undefined;
    const iconId = iconIds.classes[group as keyof typeof iconIds.classes];
    return `https://static.atlasacademy.io/JP/ClassIcons/class3_${iconId}.png`;
  }
}
