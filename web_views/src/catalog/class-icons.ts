import iconIds from './icon-ids.json';
import type { Url } from '../types/common';
import { AssetURL } from './asset-url';

export class ClassIcons {
  private static readonly names = new Map<number, string>(
    Object.entries(iconIds.classes).map(([name, id]) => [id, name]),
  );

  static name(classId: number): string {
    return this.names.get(classId) ?? String(classId);
  }

  static icon(classId: number): Url | undefined {
    if (!this.names.has(classId)) return undefined;
    return AssetURL.classIcon(classId);
  }
}
