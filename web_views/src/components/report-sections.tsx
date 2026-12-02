import { Fragment } from 'react';
import { Chart } from './report-charts';
import { RecordRow, Section } from './report-parts';
import { ReportImage } from './report-image';
import { ReportNote } from './report-notices';
import { ItemCatalog } from '../catalog/items';
import { LocalizedName } from '../i18n/localized-name';
import type { ReportText } from '../report/report-text';
import type { ChaldeaReport } from '../types/chaldea-report';
import type { ReportLayout } from '../report/report-layout';

interface SectionProps {
  data: ChaldeaReport;
  text: ReportText;
}

export class ReportSections {
  static Companions({ data, text }: SectionProps) {
    const roles = new Map<number, ('push' | 'favorite')[]>();
    const { pushUserSvtId, favoriteUserSvtId } = data.master;
    if (pushUserSvtId) roles.set(pushUserSvtId, ['push']);
    if (favoriteUserSvtId) roles.set(favoriteUserSvtId, [...roles.get(favoriteUserSvtId) ?? [], 'favorite']);
    const companions = Array.from(roles).flatMap(([id, roles]) => {
      const servant = data.svts.find(({ userSvtId }) => userSvtId === id);
      return servant ? [{ servant, roles }] : [];
    });
    return <Section title={text.copy.report_companions} scope="COMPANIONS" motif="companion">
      {companions.length ? <div className={`servants${companions.length === 1 ? ' solo' : ''}`}>
        {companions.map(({ servant, roles }) => <RecordRow.Servant key={servant.userSvtId} servant={servant} roles={roles} text={text} />)}
      </div> : <p className="caption">{text.copy.empty_hint}</p>}
    </Section>;
  }

  static Collection({ data, text, details }: SectionProps & { details?: boolean }) {
    const collection = data.svtCollections;
    const ssrOwned = collection.byRarity.find(({ rarity }) => rarity === 5)?.owned ?? 0;
    const npUnit = text.noblePhantasmUnit;
    return <Section title={text.copy.chaldea_report_compendium} scope="SERVANTS" motif="collection">
      <div className="collection-overview">
        <div>
          <Chart.ClassPie groups={collection.byClass} text={text} details={details} />
        </div>
        <div>
          <div className="collection-summary">
            <dl className="report-milestones">
              <div><dt>{text.copy.chaldea_report_total_svts}</dt>
                <dd className="report-value report-primary-value">{text.count(collection.owned)}
                  <small> / {text.count(collection.released, text.servants)}</small></dd></div>
            </dl>
            {ReportSections.progress(collection.owned, collection.released, text)}
            <dl className="report-milestones">
              <div><dt>{text.copy.report_ssr_contracts}</dt><dd className="report-value">{text.count(ssrOwned)}<small>{text.servants}</small></dd></div>
              <div><dt>{text.copy.report_ssr_np_total}</dt>
                <dd className="report-value">{text.count(collection.ssrTdLvSum)}{npUnit ? <small>{npUnit}</small> : null}</dd></div>
            </dl>
          </div>
          <h3 className="data-subhead">{text.copy.rarity}</h3>
          <Chart.Rarity groups={collection.byRarity} text={text} />
        </div>
      </div>
    </Section>;
  }

  static Bonds({ data, text, layout }: SectionProps & { layout: ReportLayout }) {
    const bond = data.bonds;
    const earned = bond.ceByYear.reduce((total, { count }) => total + count, 0);
    const released = bond.releasedBondEquipCount;
    return <Section title={text.copy.report_bonds} scope="BOND RECORDS" motif="bond">
      <div className="bond-summary">
        <dl className="report-milestones bond-milestones">
          {bond.lv10Plus !== earned ? <div><dt>{text.copy.report_bond_10_servants}</dt>
            <dd className="report-value report-primary-value">{text.count(bond.lv10Plus)}<small>{text.servants}</small></dd></div> : null}
          <div><dt>{text.copy.bond_craft}</dt>
            <dd className="report-value report-primary-value">{text.count(earned)}
              <small> / {text.count(released, text.items)}</small></dd></div>
          <div><dt className={bond.ceThisYear > 0 ? 'bond-year-key' : undefined}>
            {text.message('chaldea_report_cur_year', { year: data.curYear })}</dt>
            <dd className="report-value report-primary-value">{text.count(bond.ceThisYear)}<small>{text.items}</small></dd></div>
        </dl>
        {ReportSections.progress(earned, released, text, bond.ceThisYear)}
      </div>
      {bond.lv15Plus > 0 ? <dl className="report-milestones">
        <div><dt>{text.copy.bond} ≥15</dt><dd className="report-value">{text.count(bond.lv15Plus)}<small>{text.servants}</small></dd></div>
      </dl> : null}
      <Chart.BondYears groups={bond.ceByYear} curYear={data.curYear} layout={layout} text={text} />
      {bond.svts.length ? <div className="bond-svts">{bond.svts.map((servant) => <ReportImage key={servant.svtId}
        src={servant.image} alt={LocalizedName.resolve(servant.names, text.language) ?? String(servant.svtId)} />)}</div> : null}
    </Section>;
  }

  private static progress(owned: number, total: number, text: ReportText, recent?: number) {
    if (!total) return null;
    const value = Math.min(owned / total, 1);
    const previousShare = recent === undefined || owned === 0 ? 0 : Math.max(0, owned - recent) / owned;
    const label = text.percent(owned / total, 1);
    return <div className={recent === undefined ? 'report-progress' : 'report-progress report-bond-progress'}>
      <p className="caption">{text.copy.progress} · <b>{label}</b></p>
      <div className="report-progress-track" role="progressbar" aria-label={text.copy.progress}
        aria-valuenow={100 * value} aria-valuetext={label}>
        {value > 0 ? <div className="report-progress-fill" style={{ width: `${100 * value}%` }}>
          {previousShare > 0 ? <span className="report-progress-history" style={{ width: `${100 * previousShare}%` }} /> : null}
        </div> : null}
      </div>
    </div>;
  }

  static Quests({ data, text }: SectionProps) {
    const quests = [
      [data.quests.free[0], text.copy.chaldea_report_most_free, false],
      [data.quests.eventFree[0], text.copy.chaldea_report_most_event_free, false],
      [data.quests.raid[0], text.copy.chaldea_report_most_raid, false],
      [data.quests.challengeFail[0], text.copy.chaldea_report_most_fail, true],
    ] as const;
    return <Section title={text.copy.chaldea_report_quests_stat} scope="BATTLES" motif="quest">
      {quests.some(([quest]) => quest) ? quests.map(([quest, label, failed]) =>
        quest ? <RecordRow.Quest quest={quest} label={label} text={text} failed={failed} key={label} /> : null)
        : <p className="caption">{text.copy.empty_hint}</p>}
    </Section>;
  }

  static Resources({ data, text }: SectionProps) {
    const { grail, lantern, greatLantern, crystal, svtAnonymous } = data.items;
    const shopWarning = data.warnings?.some(warning => warning.type === 'shop');
    const rows = [
      ['grail', grail.used, grail.owned],
      ['lantern', lantern.used, lantern.owned],
      ['greatLantern', greatLantern.used, greatLantern.owned],
      ['crystal', crystal.usedActive + crystal.usedAppend, crystal.owned],
      ['svtAnonymous', 10 * svtAnonymous.exchanges, svtAnonymous.owned],
    ] as const;
    return <Section title={text.copy.report_resources} scope="RESOURCES" motif="resource">
      <table className="resource-totals">
        <thead><tr>{[text.copy.item, text.copy.consumed, text.copy.item_own, text.copy.total].map((heading) =>
          <th scope="col" key={heading}>{heading}</th>)}</tr></thead>
        <tbody>{rows.map(([item, used, own]) => item === 'greatLantern' && used + own === 0 ? null :
          <Fragment key={item}>
            <tr><th scope="row"><ReportImage src={ItemCatalog.icon(item)} alt="" optional />
              {ItemCatalog.name(item, text.language) ?? text.copy.item}</th>
              <td>{item === 'crystal' ? `${text.count(crystal.usedActive)} + ${text.count(crystal.usedAppend)}`
                : item === 'svtAnonymous' ? `${text.count(svtAnonymous.exchanges)} × 10` : text.count(used)}</td>
              <td>{text.count(own)}</td><td>{text.count(used + own)}</td></tr>
            {item === 'svtAnonymous' && shopWarning ? <tr className="resource-warning"><td colSpan={4}>
              <ReportNote warning text={text.copy.report_warning_shop_short} />
            </td></tr> : null}
          </Fragment>)}</tbody>
      </table>
    </Section>;
  }

  static Summons({ data, text }: SectionProps) {
    const summon = data.gachas;
    if (!summon) return null;
    const showRate = summon.pulls > 0;
    const luck = showRate ? text.gachaLuck(summon.luckyGrade) : undefined;
    return <Section title={text.copy.report_summon_statistics} scope="SUMMON STATS" motif="summon">
      {showRate ? <div className="summon-overview">
        <dl className="summon-rate">
          <dt>{text.copy.report_summon_rate}</dt>
          <dd>{text.percent(summon.ssrRate / 100, 2)}</dd>
        </dl>
        {luck ? <div className="summon-luck">
          <p className="caption">{text.copy.chaldea_report_likely}</p>
          <p className="report-value">{luck.label}</p>
          <p className="caption">{luck.comment}</p>
        </div> : null}
      </div> : null}
      {showRate ? <Chart.SummonRate rate={summon.ssrRate} grade={luck?.label} text={text} /> : null}
      <dl className="report-milestones summon-totals">
        <div><dt>{text.copy.report_summon_total_pulls}</dt>
          <dd className="report-value">{text.count(summon.pulls)}<small> {text.copy.summon_pull_unit}</small></dd></div>
        <div><dt>{text.copy.report_summon_ssr_count}</dt>
          <dd className="report-value">{text.count(summon.ssrs)}<small>{text.servants}</small></dd></div>
        <div><dt>{text.copy.lucky_bag}</dt>
          <dd className="report-value">+{text.count(summon.luckyBagCount)}<small>{text.copy.chaldea_report_times}</small></dd></div>
      </dl>
      <ReportNote text={text.copy.report_summon_note} />
      {data.warnings?.some(warning => warning.type === 'gacha')
        ? <ReportNote warning text={text.copy.report_warning_gacha_short} /> : null}
    </Section>;
  }

  static SummonRankings({ data, text, background }: SectionProps & { background?: boolean }) {
    const summon = data.gachas;
    if (!summon) return null;
    const all = text.message('chaldea_report_pull_stat_top_title', { curYear: text.copy.chaldea_report_pull_stat_all, count: 3 });
    const year = text.message('chaldea_report_pull_stat_top_title', {
      curYear: text.message('chaldea_report_pull_stat_cur_year', { curYear: data.curYear }), count: 3,
    });
    const groups = [[all, summon.top], [year, summon.topThisYear ?? []]] as const;
    return <Section title={text.copy.gacha} scope="TOP BANNERS" motif="summon">
      <div className="summon-rankings">{groups.map(([label, pools]) => <div className="pool-group" key={label}>
        <h3 className="data-subhead">{label}</h3>
        {pools.length ? <ol className="pool-list">{pools.slice(0, 3).map((pool, index) =>
          <RecordRow.Pool key={pool.gachaId} pool={pool} index={index} text={text} background={background} />)}</ol>
          : <p className="caption">{text.copy.empty_hint}</p>}
      </div>)}</div>
    </Section>;
  }
}
