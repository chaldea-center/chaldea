import assert from 'node:assert/strict';
import { Buffer } from 'node:buffer';
import { readFile } from 'node:fs/promises';
import { registerHooks } from 'node:module';
import { test } from 'node:test';
import { URL, URLSearchParams } from 'node:url';

class ReportShareTests {
  static async register() {
    // Node strips TS types but expects an extension on source imports.
    const hook = registerHooks({
      resolve(specifier, context, next) {
        const source = ['./report-data', '../network/atlas-requests', '../catalog/asset-url'].includes(specifier);
        return next(source ? specifier + '.ts' : specifier, context);
      },
    });
    const [{ ReportShare }, { ReportData }, { AtlasRequests }, { AssetURL }] = await Promise.all([
      import('../src/report/report-share.ts'),
      import('../src/report/report-data.ts'),
      import('../src/network/atlas-requests.ts'),
      import('../src/catalog/asset-url.ts'),
    ]).finally(() => hook.deregister());
    const file = new URL('../../test/app/modules/import_data/report/share_vector.json', import.meta.url);
    const { url, payload } = JSON.parse(await readFile(file, 'utf8'));

    test('Web Crypto and DecompressionStream decode the Dart vector', async () => {
      assert.deepEqual(await ReportShare.decode(new URL(url)), payload);
      assert.deepEqual(
        await ReportShare.decode(new URL(url.replace('chaldea-report/', 'chaldea-report.html'))),
        payload,
      );
      const plaintext = Buffer.from(JSON.stringify(payload)).toString('base64url');
      assert.deepEqual(ReportShare.readInjected(plaintext), payload);
    });

    test('accepts optional Grand slots and validates fixed positions', () => {
      const slot = {
        grandGraphId: 10011,
        grandClassId: 10033,
        frameType: 5,
        equip2SkillChange: true,
        svt: {
          userSvtId: 12,
          svtId: 800100,
          lv: 120,
          tdLv: 5,
          hp: 23000,
          atk: null,
          skillLvs: [10, 10, 10],
          appendLvs: [0, 10, null, 9, 10],
        },
        equips: [null, { equipId: 9400340, limitCount: 4, lv: 100 }, null],
      };
      assert.deepEqual(ReportData.parse(payload), payload);
      assert.deepEqual(ReportData.parse({ ...payload, grandSupports: [] }).grandSupports, []);
      assert.deepEqual(ReportData.parse({ ...payload, grandSupports: [slot] }).grandSupports, [slot]);
      for (const grandSupports of [
        [slot, slot],
        [{ ...slot, grandGraphId: 10012 }],
        [{ ...slot, equips: slot.equips.slice(1) }],
        [{ ...slot, equips: [null, null, null] }],
        [{ ...slot, equip2SkillChange: 1 }],
        [{ ...slot, equips: [null, { equipId: 0, limitCount: 4, lv: 100 }, null] }],
        [{ ...slot, svt: { ...slot.svt, appendLvs: [10, 10, 10, 10] } }],
        [{ ...slot, svt: { ...slot.svt, skillLvs: [10, 11, 10] } }],
      ])
        assert.throws(() => ReportData.parse({ ...payload, grandSupports }), /Invalid chaldea-report/);
    });

    test('keeps the Dart SSR rate annotation and accepts an unknown lucky grade', () => {
      assert.equal(ReportData.parse(payload).gachas.ssrRate, 1.44);
      const gachas = { ...payload.gachas };
      delete gachas.ssrRate;
      assert.equal(ReportData.parse({ ...payload, gachas }).gachas.ssrRate, undefined);
      assert.equal(
        ReportData.parse({ ...payload, gachas: { ...gachas, luckyGrade: 'unknown' } }).gachas.luckyGrade,
        'unknown',
      );
    });

    test('accepts Part 2 Final Chapter pillar raids independently and validates unique rows', () => {
      const { grandBattles } = payload.quests;
      const ranks = { ...payload.quests };
      delete ranks.grandBattles;
      delete ranks.part2FinalChapterRaids;
      assert.deepEqual(ReportData.parse({ ...payload, quests: ranks }).quests, ranks);
      const raids = [
        { raidDay: 6, clearNum: 5, classId: 1 },
        { raidDay: 1, clearNum: 0, classId: 7 },
      ];
      for (const quests of [ranks, { ...ranks, grandBattles }]) {
        const report = ReportData.parse({ ...payload, quests: { ...quests, part2FinalChapterRaids: raids } });
        assert.deepEqual(report.quests.part2FinalChapterRaids, raids);
      }
      const [raid] = raids;
      const unknownClassRaids = raids.map((row) => ({ ...row, classId: 97 }));
      assert.deepEqual(
        ReportData.parse({ ...payload, quests: { ...ranks, part2FinalChapterRaids: unknownClassRaids } }).quests
          .part2FinalChapterRaids,
        unknownClassRaids,
      );
      for (const invalid of [
        [raid, { ...raid }],
        [raid, { ...raid, classId: 28 }],
        [{ ...raid, clearNum: -1 }],
        [{ ...raid, clearNum: 1.5 }],
        [{ ...raid, clearNum: '1' }],
        [{ ...raid, raidDay: '6' }],
        [{ ...raid, classId: null }],
        Array.from({ length: 9 }, (_, index) => ({ raidDay: index + 1, clearNum: 0, classId: index + 1 })),
      ]) {
        assert.throws(
          () => ReportData.parse({ ...payload, quests: { ...ranks, part2FinalChapterRaids: invalid } }),
          /Invalid chaldea-report/,
        );
      }
      for (const key of ['raidDay', 'clearNum', 'classId']) {
        const incomplete = { ...raid };
        delete incomplete[key];
        assert.throws(
          () => ReportData.parse({ ...payload, quests: { ...ranks, part2FinalChapterRaids: [incomplete] } }),
          /Invalid chaldea-report/,
        );
      }
    });

    test('validates Crown battle kinds and accepts new war IDs in the producer’s order', () => {
      const { grandBattles, ...ranks } = payload.quests;
      assert.deepEqual(ReportData.parse({ ...payload, quests: ranks }).quests, ranks);
      assert.equal(grandBattles.length, 10);
      assert.deepEqual(ReportData.parse(payload).quests.grandBattles, grandBattles);
      const standard = grandBattles.slice(0, 9);
      const substitute = grandBattles[9];
      assert.deepEqual(substitute, { warId: 8413, clearNum: 24, classId: 1002, kind: 'grand-substitute' });
      assert.ok(standard.every(({ kind }) => kind === 'grand-duel'));
      const extended = [substitute, ...standard, { ...substitute, warId: 8414 }];
      for (const rows of [standard, extended]) {
        assert.deepEqual(
          ReportData.parse({ ...payload, quests: { ...ranks, grandBattles: rows } }).quests.grandBattles,
          rows,
        );
      }
      for (const invalid of [
        [...grandBattles, standard[0]],
        [...standard, { ...substitute, kind: undefined }],
        [...standard, { ...substitute, kind: 'final-chapter' }],
        [...standard, { ...substitute, clearNum: 0 }],
        [...standard, { ...substitute, clearNum: -1 }],
      ])
        assert.throws(
          () => ReportData.parse({ ...payload, quests: { ...ranks, grandBattles: invalid } }),
          /Invalid chaldea-report/,
        );
    });

    test('rejects tampering, unknown and duplicate fragment parameters', async () => {
      const address = new URL(url);
      const fragment = new URLSearchParams(address.hash.slice(1));
      const wire = Buffer.from(fragment.get('d'), 'base64url');
      wire[12] ^= 1;
      fragment.set('d', wire.toString('base64url'));
      address.hash = fragment.toString();
      await assert.rejects(ReportShare.decode(address), { reason: 'link' });
      await assert.rejects(ReportShare.decode(new URL(`${url}&v=1`)), { reason: 'link' });
      await assert.rejects(ReportShare.decode(new URL(url.replace('v=1', 'v=2'))), { reason: 'version' });
      await assert.rejects(ReportShare.decode(new URL(url.replace('kid=k1', 'kid=valueOf'))), { reason: 'link' });
      await assert.rejects(ReportShare.decode(new URL(url.replace('chaldea-report/', 'gacha/'))), { reason: 'link' });
    });

    test('preserves the legacy 4096-character limit across report hosts and paths', async () => {
      const address = new URL(url);
      address.searchParams.set('padding', 'a');
      const size = 4096 - address.href.length + 1;
      address.searchParams.set('padding', 'a'.repeat(size));
      assert.equal(address.href.length, 4096);
      assert.deepEqual(await ReportShare.decode(address), payload);
      const alias = new URL(address);
      alias.hostname = 'cn.chaldea.center';
      alias.pathname = '/view/chaldea-report.html';
      assert.deepEqual(await ReportShare.decode(alias), payload);
      address.searchParams.set('padding', 'a'.repeat(size + 1));
      await assert.rejects(ReportShare.decode(address), { reason: 'link' });
      alias.search = address.search;
      await assert.rejects(ReportShare.decode(alias), { reason: 'link' });
    });

    test('applies the report schema to injected data', () => {
      const altered = { ...payload, master: { ...payload.master, figure: 'https://example.com/image.png' } };
      const plaintext = Buffer.from(JSON.stringify(altered)).toString('base64url');
      assert.deepEqual(ReportShare.readInjected(plaintext), altered);
      assert.equal(ReportData.imageUrl(altered.master.figure), undefined);
      assert.throws(
        () => ReportData.parse({ ...payload, master: { ...payload.master, figure: 42 } }),
        /Invalid chaldea-report/,
      );
    });

    test('requires the cultivation and currency fields added in v1', () => {
      for (const key of ['stone', 'quartzFragment', 'summonTicket']) {
        const master = { ...payload.master };
        delete master[key];
        assert.throws(() => ReportData.parse({ ...payload, master }), /Invalid chaldea-report/);
      }
      for (const key of ['lv100', 'lv120', 'skillActive10', 'skillAll10', 'skillActive9', 'skillAll9']) {
        const svtCollections = { ...payload.svtCollections };
        delete svtCollections[key];
        assert.throws(() => ReportData.parse({ ...payload, svtCollections }), /Invalid chaldea-report/);
      }
      for (const key of ['byId', 'consumedTop']) {
        const items = { ...payload.items };
        delete items[key];
        assert.throws(() => ReportData.parse({ ...payload, items }), /Invalid chaldea-report/);
      }
      const { byId } = ReportData.parse(payload).items;
      assert.deepEqual(Object.keys(byId), ['1', '1000', '1001', '7999']);
      const qp = byId[1];
      assert.ok(qp.used > 100_000_000 && qp.owned > 100_000_000);
      for (const field of ['used', 'owned']) {
        for (const value of [undefined, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
          const items = { ...payload.items, byId: { ...byId, 1: { ...qp, [field]: value } } };
          assert.throws(() => ReportData.parse({ ...payload, items }), /Invalid chaldea-report/);
        }
      }
      const withoutQp = { ...byId };
      delete withoutQp[1];
      for (const invalid of [withoutQp, { ...withoutQp, 5: qp }]) {
        assert.throws(
          () => ReportData.parse({ ...payload, items: { ...payload.items, byId: invalid } }),
          /Invalid chaldea-report/,
        );
      }
      for (const key of ['gold', 'silver', 'bronze']) {
        const consumedTop = { ...payload.items.consumedTop };
        delete consumedTop[key];
        assert.throws(
          () => ReportData.parse({ ...payload, items: { ...payload.items, consumedTop } }),
          /Invalid chaldea-report/,
        );
      }
    });

    test('requires numeric class IDs and reads quest names from a single localized map', () => {
      const report = ReportData.parse(payload);
      assert.deepEqual(
        report.svtCollections.byClass.map(({ classId }) => classId),
        [1, 2, 3, 4, 5, 6, 7, 1004, 1005],
      );
      const [classEntry] = report.svtCollections.byClass;
      for (const entry of [
        { ...classEntry, classId: '1' },
        { ...classEntry, owned: undefined },
        { ...classEntry, released: undefined },
        { ...classEntry, released: -1 },
      ]) {
        const svtCollections = { ...report.svtCollections, byClass: [entry] };
        assert.throws(() => ReportData.parse({ ...payload, svtCollections }), /Invalid chaldea-report/);
      }
      const [quest] = report.quests.free;
      assert.deepEqual(quest.names, { ja: '試験クエスト', en: 'Test Quest' });
      for (const names of [{}, { en: 'Test Quest' }, { ja: null }]) {
        const quests = { ...report.quests, free: [{ ...quest, names }] };
        assert.deepEqual(ReportData.parse({ ...payload, quests }).quests.free[0].names, names);
      }
      for (const names of [undefined, { ja: 42 }]) {
        const quests = { ...report.quests, free: [{ ...quest, names }] };
        assert.throws(() => ReportData.parse({ ...payload, quests }), /Invalid chaldea-report/);
      }
    });

    test('validates sparse bond maps with canonical year and level keys', () => {
      const bonds = { ...payload.bonds, ceByYear: { 2026: 24, 2024: 8 }, byLv: { 0: 1, 15: 3 } };
      assert.deepEqual(ReportData.parse({ ...payload, bonds }).bonds, bonds);
      for (const history of [
        { ceByYear: [{ year: 2026, count: 24 }] },
        { ceByYear: { 2014: 24 } },
        { ceByYear: { 2026: -1 } },
        { byLv: { '015': 3 } },
        { byLv: { 21: 3 } },
        { byLv: { 15: '3' } },
      ]) {
        assert.throws(
          () => ReportData.parse({ ...payload, bonds: { ...bonds, ...history } }),
          /Invalid chaldea-report/,
        );
      }
    });

    test('validates typed report warnings and requires an explanation for missing summon data', () => {
      const { warnings, gachas, ...core } = payload;
      assert.deepEqual(ReportData.parse({ ...core, gachas }), { ...core, gachas });
      assert.deepEqual(ReportData.parse({ ...core, warnings: [{ type: 'gacha' }] }).warnings, [{ type: 'gacha' }]);
      assert.throws(() => ReportData.parse(core), /Invalid chaldea-report/);
      for (const warning of [
        { type: 'appVer' },
        { type: 'shop', params: { requiredAppVer: '2.7.0' } },
        { type: 'unknownGacha' },
        { type: 'unknownGacha', params: { count: -1 } },
        { type: 'gameData', params: { dataTimestamp: '1795705200' } },
        { type: 'unknown' },
      ]) {
        assert.throws(
          () => ReportData.parse({ ...core, gachas, warnings: [...warnings, warning] }),
          /Invalid chaldea-report/,
        );
      }
    });

    test('requires summon breakdown fields and a consistent total', () => {
      for (const key of ['friendPulls', 'limitedPulls', 'storyPulls', 'unknownPulls']) {
        const gachas = { ...payload.gachas };
        delete gachas[key];
        assert.throws(() => ReportData.parse({ ...payload, gachas }), /Invalid chaldea-report/);
      }
      for (const gachas of [
        { ...payload.gachas, limitedPulls: payload.gachas.limitedPulls + 1 },
        { ...payload.gachas, estimatedStoryPulls: payload.gachas.storyPulls + 1 },
      ]) {
        assert.throws(() => ReportData.parse({ ...payload, gachas }), /Invalid chaldea-report/);
      }
    });

    test('constructs report asset URLs in the JP directories or the requested region', () => {
      const pathOf = (url) => new URL(url).pathname;
      assert.equal(pathOf(AssetURL.item(6507)), '/JP/Items/6507.png');
      assert.equal(pathOf(AssetURL.item(6507, true)), '/JP/Items/6507_bordered.png');
      assert.equal(pathOf(AssetURL.classIcon(1004)), '/JP/ClassIcons/class3_1004.png');
      assert.equal(
        pathOf(AssetURL.grandServantList('formation_grand_bg')),
        '/file/aa-fgo-extract-jp/GrandServantList/DownloadGrandServantListAtlas1/formation_grand_bg.png',
      );
      assert.equal(
        pathOf(AssetURL.battleCommon('img_arrow_under')),
        '/file/aa-fgo-extract-jp/Battle/Common/CommonUIAtlas/img_arrow_under.png',
      );
      assert.equal(
        pathOf(AssetURL.eventAtlas('icon_skill_mini')),
        '/file/aa-fgo-extract-jp/Event/DownloadEvent/DownloadEventAtlas1/icon_skill_mini.png',
      );
      assert.equal(
        pathOf(AssetURL.classIconAtlas('class3_10001')),
        '/file/aa-fgo-extract-jp/ClassIcons/DownloadClassIcons/DownloadClassIconsAtlas/class3_10001.png',
      );
      assert.equal(pathOf(AssetURL.summonBanner(83076, 'cn')), '/CN/SummonBanners/img_summon_83076.png');
      assert.equal(AssetURL.summonBanner(0, 'tw'), undefined);

      assert.equal(pathOf(AssetURL.equipFace(90086001, 'cn')), '/CN/EquipFaces/f_900860010.png');
      assert.equal(pathOf(AssetURL.equipFace(90086001, 'tw')), '/TW/EquipFaces/f_900860010.png');
      assert.equal(pathOf(AssetURL.equipFace(90086001)), '/JP/EquipFaces/f_900860010.png');
      for (const id of [90000000, 90999999]) {
        assert.equal(pathOf(AssetURL.equipFace(id, 'na')), `/NA/EquipFaces/f_${id}0.png`);
      }
      for (const id of [9400340, 9000000, 89999999, 91000000, 900860010]) {
        assert.equal(pathOf(AssetURL.equipFace(id, 'cn')), `/JP/EquipFaces/f_${id}0.png`);
      }
    });

    test('accepts mirrored assets and selects Atlas routes independently at request time', () => {
      const origin = 'https://static.atlasacademy.io/JP/ClassIcons/class3_1.png?variant=2';
      const mirror = 'https://static.atlas.chaldea.center/JP/ClassIcons/class3_1.png?variant=2';
      const api = 'https://api.atlasacademy.io/nice/JP/svt/100100';
      const mirrorApi = 'https://api.atlas.chaldea.center/nice/JP/svt/100100';
      const data = { ...payload, master: { ...payload.master, figure: mirror } };
      assert.deepEqual(ReportShare.readInjected(Buffer.from(JSON.stringify(data)).toString('base64url')), data);
      assert.equal(ReportData.imageUrl(origin), ReportData.imageUrl(mirror));
      assert.equal(ReportData.imageUrl('https://static.atlas.chaldea.center.example/image.png'), undefined);
      const assetProxy = new AtlasRequests({ api: false, assets: true });
      assert.equal(assetProxy.requestUrl(origin), mirror);
      assert.equal(assetProxy.requestUrl(mirrorApi), api);
      const apiProxy = new AtlasRequests({ api: true, assets: false });
      assert.equal(apiProxy.requestUrl(api), mirrorApi);
      assert.equal(apiProxy.requestUrl(mirror), origin);
      assert.equal(
        apiProxy.requestUrl(AssetURL.summonBackground),
        'https://assets.chaldea.center/images/summon_bg.jpg',
      );
    });
  }
}

await ReportShareTests.register();
