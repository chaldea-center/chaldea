import { mkdir, mkdtemp, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath, URL } from 'node:url';

export class ReportMessageExport {
  static async run() {
    const directories = new URL('../src/i18n/', import.meta.url);
    const output = new URL('generated/', directories);
    const arb = new URL('../../lib/l10n/', import.meta.url);
    const paths = (lang) => new URL(`intl_${lang}.arb`, arb);
    const english = JSON.parse(await readFile(paths('en'), 'utf8'));
    // prettier-ignore
    const keys = [
      'active_skill_short', 'append_skill_short', 'language', 'bond', 'bond_craft', 'card_collection_status', 'chaldea_report_title',
      'chaldea_report_account_created', 'chaldea_report_since_account_created_date', 'chaldea_report_total_login',
      'chaldea_report_total_days', 'chaldea_report_total_svts', 'chaldea_report_compendium', 'chaldea_report_push',
      'chaldea_report_favorite', 'chaldea_report_grand_graph',
      'chaldea_report_likely', 'chaldea_report_luck_grand_lucky', 'chaldea_report_luck_grand_lucky_desc',
      'chaldea_report_luck_lucky', 'chaldea_report_luck_lucky_desc', 'chaldea_report_luck_mid_lucky',
      'chaldea_report_luck_mid_lucky_desc', 'chaldea_report_luck_not_lucky', 'chaldea_report_luck_not_lucky_desc',
      'chaldea_report_luck_unlucky', 'chaldea_report_luck_unlucky_desc',
      'chaldea_report_luck_very_unlucky', 'chaldea_report_luck_very_unlucky_desc',
      'chaldea_report_cur_year', 'chaldea_report_pull_stat_all', 'chaldea_report_pull_stat_cur_year',
      'chaldea_report_pull_stat_top_title',
      'chaldea_report_quests_stat', 'chaldea_report_most_free', 'chaldea_report_most_event_free',
      'chaldea_report_most_raid', 'chaldea_report_most_fail', 'chaldea_report_times',
      'consumed', 'date', 'details', 'download', 'downloading', 'empty_hint', 'enhance', 'error_no_data_found', 'failed', 'gacha',
      'grand_board_war', 'import_data', 'invalid_input', 'item', 'item_own', 'level', 'link', 'lucky_bag', 'normal', 'open_in_browser',
      'passive_skill_short', 'preview', 'progress', 'rarity', 'refresh', 'screenshots', 'servant',
      'settings_language', 'skill', 'summon_pull_unit', 'summon_show_banner', 'svt_class', 'total', 'update_app_hint',
    ];
    const simplifiedChinese = JSON.parse(await readFile(paths('zh'), 'utf8'));
    const webMessages = async (lang) =>
      JSON.parse(await readFile(new URL(`messages/${lang}.json`, directories), 'utf8'));
    const englishWeb = await webMessages('en');
    const simplifiedChineseWeb = await webMessages('zh');
    const generated = new Map();
    for (const lang of ['ja', 'zh', 'zh_Hant', 'en', 'ko']) {
      const messages =
        lang === 'zh' ? simplifiedChinese : lang === 'en' ? english : JSON.parse(await readFile(paths(lang), 'utf8'));
      // Flutter's generated Traditional Chinese messages inherit missing entries from Simplified Chinese.
      const fallback = lang === 'zh_Hant' ? simplifiedChinese : english;
      const shared = Object.fromEntries(keys.map((key) => [key, messages[key] ?? fallback[key] ?? english[key]]));
      const web = lang === 'zh' ? simplifiedChineseWeb : lang === 'en' ? englishWeb : await webMessages(lang);
      const webFallback = lang === 'zh_Hant' ? simplifiedChineseWeb : englishWeb;
      generated.set(
        `${lang}.json`,
        JSON.stringify({ ...englishWeb, ...webFallback, ...shared, ...web }, null, 2) + '\n',
      );
    }

    await mkdir(output, { recursive: true });
    const staging = await mkdtemp(fileURLToPath(new URL('.messages-', output)));
    try {
      for (const [file, content] of generated) {
        const destination = new URL(file, output);
        const current = await readFile(destination, 'utf8').catch((error) => {
          if (error.code !== 'ENOENT') throw error;
        });
        if (current === content) continue;
        const pending = join(staging, file);
        await writeFile(pending, content);
        await rename(pending, destination);
      }
    } finally {
      await rm(staging, { recursive: true, force: true });
    }
  }
}

if (import.meta.main) await ReportMessageExport.run();
