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
        const source = ['./report-data', '../network/atlas-requests'].includes(specifier);
        return next(source ? specifier + '.ts' : specifier, context);
      },
    });
    const [{ ReportShare }, { ReportData }, { AtlasRequests }] = await Promise.all([
      import('../src/report/report-share.ts'),
      import('../src/report/report-data.ts'),
      import('../src/network/atlas-requests.ts'),
    ]).finally(() => hook.deregister());
    const file = new URL('../../test/app/modules/import_data/report/share_vector.json', import.meta.url);
    const { url, payload } = JSON.parse(await readFile(file, 'utf8'));

    test('Web Crypto and DecompressionStream decode the Dart vector', async () => {
      assert.deepEqual(await ReportShare.decode(new URL(url)), payload);
      assert.deepEqual(await ReportShare.decode(new URL(url.replace('chaldea-report/', 'chaldea-report.html'))), payload);
      const plaintext = Buffer.from(JSON.stringify(payload)).toString('base64url');
      assert.deepEqual(ReportShare.readInjected(plaintext), payload);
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
      const compact = { ...payload, gachas: { ...payload.gachas } };
      delete compact.gachas.luckyBags;
      assert.deepEqual(ReportShare.readInjected(Buffer.from(JSON.stringify(compact)).toString('base64url')), compact);
      const altered = { ...payload, master: { ...payload.master, figure: 'https://example.com/image.png' } };
      const plaintext = Buffer.from(JSON.stringify(altered)).toString('base64url');
      assert.deepEqual(ReportShare.readInjected(plaintext), altered);
      assert.equal(ReportData.imageUrl(altered.master.figure), undefined);
      assert.throws(() => ReportData.parse({ ...payload, master: { ...payload.master, figure: 42 } }), /Invalid chaldea-report/);
    });

    test('validates typed report warnings and requires an explanation for missing summon data', () => {
      const { warnings, gachas, ...core } = payload;
      assert.deepEqual(ReportData.parse({ ...core, gachas }), { ...core, gachas });
      assert.deepEqual(ReportData.parse({ ...core, warnings: [{ type: 'gacha' }] }).warnings, [{ type: 'gacha' }]);
      assert.throws(() => ReportData.parse(core), /Invalid chaldea-report/);
      for (const warning of [
        { type: 'appVer' },
        { type: 'shop', params: { requiredAppVer: '2.7.0' } },
        { type: 'gameData', params: { dataTimestamp: '1795705200' } },
        { type: 'unknown' },
      ]) {
        assert.throws(() => ReportData.parse({ ...core, gachas, warnings: [...warnings, warning] }), /Invalid chaldea-report/);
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
      assert.equal(apiProxy.requestUrl('https://assets.chaldea.center/images/summon_bg.jpg'),
        'https://assets.chaldea.center/images/summon_bg.jpg');
    });
  }
}

await ReportShareTests.register();
