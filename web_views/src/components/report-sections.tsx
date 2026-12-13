import { Fragment, type ReactNode } from 'react';
import { Chart } from './report-charts';
import { RecordRow, Section } from './report-parts';
import { ReportImage } from './report-image';
import { ReportNote } from './report-notices';
import { ItemCatalog } from '../catalog/items';
import { ReportData } from '../report/report-data';
import type { ReportText } from '../report/report-text';
import type { ChaldeaReport } from '../types/chaldea-report';
import type { ReportLayout } from '../report/report-layout';

interface SectionProps {
  data: ChaldeaReport;
  text: ReportText;
}

export class ReportSections {
  static Companions({ data, text }: SectionProps) {
    return ReportSections.companionSection(text, ReportSections.findCompanions(data));
  }

  static Observatory(props: SectionProps) {
    const { data, text } = props;
    const companions = ReportSections.findCompanions(data);
    const summons = ReportSections.summonParts(props);
    const stackCompanions = summons?.ratePanel != null && companions.length > 1;
    const splitCounts = summons?.ratePanel != null && companions.length === 1;
    const variant = splitCounts ? ' observatory-split' : stackCompanions ? ' observatory-stacked' : '';
    return (
      <div className={`report-pair observatory${variant}`}>
        <div data-slot="companions">{ReportSections.companionSection(text, companions)}</div>
        {summons ? (
          <div data-slot="summons">
            {splitCounts
              ? ReportSections.summonSection(text, summons.ratePanel)
              : ReportSections.fullSummonSection(text, summons)}
          </div>
        ) : null}
        {splitCounts && summons ? (
          <div className="observatory-summon-counts">
            {summons.counts}
            {summons.notes}
          </div>
        ) : null}
      </div>
    );
  }

  private static findCompanions(data: ChaldeaReport) {
    const roles = new Map<number, ('push' | 'favorite')[]>();
    const { pushUserSvtId, favoriteUserSvtId } = data.master;
    if (pushUserSvtId) roles.set(pushUserSvtId, ['push']);
    if (favoriteUserSvtId) roles.set(favoriteUserSvtId, [...(roles.get(favoriteUserSvtId) ?? []), 'favorite']);
    return Array.from(roles).flatMap(([id, roles]) => {
      const servant = data.svts.find(({ userSvtId }) => userSvtId === id);
      return servant ? [{ servant, roles }] : [];
    });
  }

  private static companionSection(text: ReportText, companions: ReturnType<typeof ReportSections.findCompanions>) {
    return (
      <Section title={text.copy.report_companions} scope="COMPANIONS" motif="companion">
        {companions.length ? (
          <div className={`servants${companions.length === 1 ? ' solo' : ''}`}>
            {companions.map(({ servant, roles }) => (
              <RecordRow.Servant key={servant.userSvtId} servant={servant} roles={roles} text={text} />
            ))}
          </div>
        ) : (
          <p className="caption">{text.copy.empty_hint}</p>
        )}
      </Section>
    );
  }

  static Collection({ data, text, details }: SectionProps & { details?: boolean }) {
    const collection = data.svtCollections;
    const ssrOwned = collection.byRarity.find(({ rarity }) => rarity === 5)?.owned ?? 0;
    const npUnit = text.noblePhantasmUnit;
    return (
      <Section title={text.copy.chaldea_report_compendium} scope="SERVANTS" motif="collection">
        <div className="collection-overview">
          <div>
            <Chart.ClassPie groups={collection.byClass} text={text} details={details} />
          </div>
          <div>
            <div className="collection-summary">
              <dl className="report-milestones">
                <div>
                  <dt>{text.copy.chaldea_report_total_svts}</dt>
                  <dd className="report-value report-primary-value">
                    {text.count(collection.owned)}
                    <small> / {text.count(collection.released, text.servants)}</small>
                  </dd>
                </div>
              </dl>
              {ReportSections.progress(collection.owned, collection.released, text)}
              <dl className="report-milestones">
                <div>
                  <dt>{text.copy.report_ssr_contracts}</dt>
                  <dd className="report-value">
                    {text.count(ssrOwned)}
                    <small>{text.servants}</small>
                  </dd>
                </div>
                <div>
                  <dt>{text.copy.report_ssr_np_total}</dt>
                  <dd className="report-value">
                    {text.count(collection.ssrTdLvSum)}
                    {npUnit ? <small>{npUnit}</small> : null}
                  </dd>
                </div>
              </dl>
            </div>
            <h3 className="data-subhead">{text.copy.rarity}</h3>
            <Chart.Rarity groups={collection.byRarity} text={text} />
          </div>
        </div>
      </Section>
    );
  }

  static Enhancement({ data, text }: SectionProps) {
    const { owned, lv100, lv120, skillActive10, skillAll10, skillActive9, skillAll9 } = data.svtCollections;
    const { byId, crystal } = data.items;
    const grail = byId[ReportData.itemIds.grail];
    const active = text.copy.active_skill_short;
    const passive =
      text.language === 'ja' || text.language === 'ko' ? text.copy.append_skill_short : text.copy.passive_skill_short;
    const title =
      text.language === 'en'
        ? 'Servant Enhancement'
        : [text.copy.servant, text.copy.enhance].join(text.language === 'ko' ? ' ' : '');
    const crystalSpent = `${text.count(crystal.usedActive)} + ${text.count(crystal.usedAppend)} = ${text.count(crystal.usedActive + crystal.usedAppend)}`;
    const skillGroups = [
      [`${active} ×3`, skillActive10, skillActive9],
      [`${active} ×3 + ${passive} ×5`, skillAll10, skillAll9],
    ] as const;
    return (
      <Section title={title} scope="ENHANCEMENT" motif="enhancement">
        <div className="enhancement-groups">
          <div>
            <h3 className="data-subhead">{text.copy.level}</h3>
            <dl className="report-milestones enhancement-milestones">
              <div>
                <dt>{text.copy.report_lv120}</dt>
                <dd className="report-value">
                  {text.count(lv120)}
                  <small>{text.servants}</small>
                </dd>
              </div>
              <div>
                <dt>Lv. ≥100</dt>
                <dd className="report-value">
                  {text.count(lv100)}
                  <small>{text.servants}</small>
                </dd>
              </div>
            </dl>
            {ReportSections.enhancementSpend('grail', text.count(grail.used), text)}
          </div>
          <div>
            <div className="enhancement-skill-head">
              <h3 className="data-subhead">{text.copy.skill}</h3>
              <p className="caption">
                {text.copy.chaldea_report_total_svts} · {text.count(owned, text.servants)}
              </p>
            </div>
            {skillGroups.map(([label, full, atLeastNine]) => (
              <div className="enhancement-skill" key={label}>
                <h4>{label}</h4>
                <Chart.SkillDistribution full={full} atLeastNine={atLeastNine} total={owned} text={text} />
              </div>
            ))}
            {ReportSections.enhancementSpend('crystal', crystalSpent, text)}
          </div>
        </div>
        {text.language === 'zh' ? <ReportNote text="各项统计中，重复从者只计一次。" /> : null}
      </Section>
    );
  }

  private static enhancementSpend(item: 'grail' | 'crystal', amount: string, text: ReportText) {
    return (
      <dl className="enhancement-spend">
        <dt>
          <ReportImage src={ItemCatalog.icon(item)} alt="" optional />
          <span>
            {ItemCatalog.name(item, text.language) ?? text.copy.item} · {text.copy.consumed}
          </span>
        </dt>
        <dd>{amount}</dd>
      </dl>
    );
  }

  static Bonds({
    data,
    text,
    layout,
    captureLocked,
  }: SectionProps & { layout: ReportLayout; captureLocked?: boolean }) {
    const bond = data.bonds;
    const years = Object.entries(bond.ceByYear).map(([year, count]) => ({ year: Number(year), count }));
    const earned = years.reduce((total, { count }) => total + count, 0);
    const released = bond.releasedCeCount;
    return (
      <Section title={text.copy.report_bonds} scope="BOND RECORDS" motif="bond">
        <div className="bond-summary">
          <dl className="report-milestones bond-milestones">
            <div>
              <dt>{text.copy.report_bond_10_servants}</dt>
              <dd className="report-value report-primary-value">
                {text.count(bond.lv10Plus)}
                <small>{text.servants}</small>
              </dd>
            </div>
            <div>
              <dt>{text.copy.bond_craft}</dt>
              <dd className="report-value report-primary-value">
                {text.count(earned)}
                <small> / {text.count(released, text.items)}</small>
              </dd>
            </div>
            {bond.lv15Plus > 0 ? (
              <div>
                <dt>{text.copy.bond} ≥15</dt>
                <dd className="report-value report-primary-value">
                  {text.count(bond.lv15Plus)}
                  <small>{text.servants}</small>
                </dd>
              </div>
            ) : null}
          </dl>
          {ReportSections.progress(earned, released, text)}
        </div>
        <Chart.BondYears
          groups={years}
          curYear={data.curYear}
          layout={layout}
          text={text}
          captureLocked={captureLocked}
        />
      </Section>
    );
  }

  private static progress(owned: number, total: number, text: ReportText) {
    if (!total) return null;
    const value = Math.min(owned / total, 1);
    const label = text.percent(owned / total, 1);
    return (
      <div className="report-progress">
        <p className="caption">
          {text.copy.progress} · <b>{label}</b>
        </p>
        <div
          className="report-progress-track"
          role="progressbar"
          aria-label={text.copy.progress}
          aria-valuenow={100 * value}
          aria-valuetext={label}
        >
          {value > 0 ? <div className="report-progress-fill" style={{ width: `${100 * value}%` }} /> : null}
        </div>
      </div>
    );
  }

  static Quests({ data, text }: SectionProps) {
    const quests = [
      [data.quests.free[0], text.copy.chaldea_report_most_free, false],
      [data.quests.eventFree[0], text.copy.chaldea_report_most_event_free, false],
      [data.quests.raid[0], text.copy.chaldea_report_most_raid, false],
      [data.quests.challengeFail[0], text.copy.chaldea_report_most_fail, true],
    ] as const;
    const battles = data.quests.grandBattles ?? [];
    const { finalChapterClears = 0 } = data.quests;
    const hasBattles = finalChapterClears > 0 || battles.some((battle) => battle.clearNum > 0);
    return (
      <Section title={text.copy.chaldea_report_quests_stat} scope="BATTLES" motif="quest">
        {quests.some(([quest]) => quest) ? (
          quests.map(([quest, label, failed]) =>
            quest ? <RecordRow.Quest quest={quest} label={label} text={text} failed={failed} key={label} /> : null,
          )
        ) : hasBattles ? null : (
          <p className="caption">{text.copy.empty_hint}</p>
        )}
        <Chart.GrandBattles battles={battles} finalChapterClears={finalChapterClears} text={text} />
      </Section>
    );
  }

  static Resources({ data, text }: SectionProps) {
    const { byId, crystal, svtAnonymous, consumedTop } = data.items;
    const ids = ReportData.itemIds;
    const { [ids.qp]: qp, [ids.grail]: grail, [ids.lantern]: lantern, [ids.greatLantern]: greatLantern } = byId;
    const shopWarning = data.warnings?.some((warning) => warning.type === 'shop');
    const qpUnits = text.qpUnits(qp.used);
    const materialRanks = (['gold', 'silver', 'bronze'] as const).filter((rarity) => consumedTop[rarity].length);
    const rows = [
      ['grail', grail.used, grail.owned],
      ['lantern', lantern.used, lantern.owned],
      ['greatLantern', greatLantern.used, greatLantern.owned],
      ['crystal', crystal.usedActive + crystal.usedAppend, crystal.owned],
      ['svtAnonymous', 10 * svtAnonymous.exchanges, svtAnonymous.owned],
    ] as const;
    return (
      <Section title={text.copy.report_resources} scope="RESOURCES" motif="resource">
        {/* resource-columns 只用于圈定本区两个小标题的左侧竖条装饰（与强化段一致） */}
        <div className="report-columns resource-columns">
          <div>
            <h3 className="data-subhead">{text.copy.report_special_resources}</h3>
            <table className="resource-totals">
              <thead>
                <tr>
                  {[text.copy.item, text.copy.consumed, text.copy.item_own, text.copy.total].map((heading) => (
                    <th scope="col" key={heading}>
                      {heading}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {rows.map(([item, used, own]) => (
                  <Fragment key={item}>
                    <tr>
                      <th scope="row">
                        <ReportImage src={ItemCatalog.icon(item)} alt="" optional />
                        {ItemCatalog.name(item, text.language) ?? text.copy.item}
                      </th>
                      <td>
                        {item === 'crystal'
                          ? `${text.count(crystal.usedActive)} + ${text.count(crystal.usedAppend)}`
                          : item === 'svtAnonymous'
                            ? `${text.count(svtAnonymous.exchanges)} × 10`
                            : text.count(used)}
                      </td>
                      <td>{text.count(own)}</td>
                      <td>{text.count(used + own)}</td>
                    </tr>
                    {item === 'svtAnonymous' && shopWarning ? (
                      <tr className="resource-warning">
                        <td colSpan={4}>
                          <ReportNote warning text={text.copy.report_warning_shop_short} />
                        </td>
                      </tr>
                    ) : null}
                  </Fragment>
                ))}
              </tbody>
            </table>
          </div>
          <div className="consumed-ranking">
            <h3 className="data-subhead">{text.copy.report_consumed_top}</h3>
            <dl className="consumed-qp">
              <dt>
                <ReportImage src={ItemCatalog.icon('qp')} alt="" optional />
                QP
              </dt>
              <dd className="consumed-count">
                {text.count(qp.used)}
                {qpUnits ? <small>{qpUnits}</small> : null}
              </dd>
            </dl>
            {materialRanks.map((rarity) => (
              <div className="consumed-group" key={rarity}>
                <h4 className="consumed-rarity">
                  <ReportImage src={ItemCatalog.icon(rarity)} alt={text.copy[`report_${rarity}`]} />
                </h4>
                <ul className="consumed-items" role="list">
                  {consumedTop[rarity].map((item) => (
                    <li key={item.itemId}>
                      <span className="consumed-icon">
                        {item.iconId ? (
                          <ReportImage
                            src={ItemCatalog.iconById(item.iconId, true)}
                            fallback={ItemCatalog.iconById(item.iconId)}
                            alt=""
                            optional
                          />
                        ) : null}
                      </span>
                      <span className="consumed-count">{text.count(item.count)}</span>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
        </div>
        <ReportNote text={text.copy.report_consumed_note} />
      </Section>
    );
  }

  static Summons({ data, text, wide }: SectionProps & { wide?: boolean }) {
    const parts = ReportSections.summonParts({ data, text });
    return parts ? ReportSections.fullSummonSection(text, parts, wide) : null;
  }

  private static summonSection(text: ReportText, children: ReactNode) {
    return (
      <Section title={text.copy.report_summon_statistics} scope="SUMMON STATS" motif="summon">
        {children}
      </Section>
    );
  }

  private static fullSummonSection(
    text: ReportText,
    parts: NonNullable<ReturnType<typeof ReportSections.summonParts>>,
    wide?: boolean,
  ) {
    return ReportSections.summonSection(
      text,
      <>
        <div className={wide && parts.ratePanel ? 'report-columns' : 'summon-panels'}>
          {parts.ratePanel}
          {parts.counts}
        </div>
        {parts.notes}
      </>,
    );
  }

  private static summonParts({ data, text }: SectionProps) {
    const summon = data.gachas;
    if (!summon) return null;
    const { ssrRate: rate } = summon;
    const showRate = rate !== undefined;
    const luck = showRate ? text.gachaLuck(summon.luckyGrade) : undefined;
    const unknown = data.warnings?.find((warning) => warning.type === 'unknownGacha')?.params.count ?? 0;
    const totals = [
      [
        text.copy.report_summon_total_pulls,
        summon.pulls,
        ` ${text.copy.summon_pull_unit}`,
        <ReportImage src={ItemCatalog.icon('stone')} alt="" optional />,
      ],
      [
        text.copy.report_summon_ssr_count,
        summon.ssrs,
        text.servants,
        <span className="summon-star" aria-hidden="true">
          ★
        </span>,
      ],
      [
        text.copy.lucky_bag,
        summon.luckyBagCount,
        text.copy.chaldea_report_times,
        <svg viewBox="0 0 24 24" aria-hidden="true">
          <path d="M4 9h16v12H4zM3 6h18v4H3zM12 6v15M12 6C4 6 7 0 10 3l2 3 2-3c3-3 6 3-2 3Z" />
        </svg>,
      ],
    ] as const;
    const pullsByPool = [
      [text.copy.report_summon_limited, summon.limitedPulls],
      [text.copy.report_summon_story, summon.storyPulls],
      [
        text.copy.report_summon_unknown,
        summon.unknownPulls,
        unknown > 0 ? text.message('report_summon_unknown_count', { count: text.count(unknown) }) : undefined,
      ],
    ] as const;
    const ratePanel = showRate ? (
      <div className="summon-rate-panel">
        <div className="summon-overview">
          <dl className="summon-rate">
            <dt>{text.copy.report_summon_rate}</dt>
            <dd>{text.percent(rate / 100, 2)}</dd>
          </dl>
          {luck ? (
            <div className="summon-luck">
              <p className="caption">{text.copy.chaldea_report_likely}</p>
              <p className="report-value">{luck.label}</p>
              <p className="caption">{luck.comment}</p>
            </div>
          ) : null}
        </div>
        <Chart.SummonRate rate={rate} grade={luck?.label} text={text} />
      </div>
    ) : null;
    const counts = (
      <div className="summon-count-panel">
        <dl className="report-milestones summon-totals">
          {totals.map(([label, count, unit, icon]) => (
            <div key={label}>
              <dt>
                {icon}
                {label}
              </dt>
              <dd className="report-value">
                {text.count(count)}
                <small>{unit}</small>
              </dd>
            </div>
          ))}
        </dl>
        <dl className="report-milestones summon-by-pool">
          {pullsByPool.map(([label, count, note]) => (
            <div key={label}>
              <dt>{label}</dt>
              <dd className="report-value">
                {text.count(count)}
                <small> {text.copy.summon_pull_unit}</small>
                {note ? <small className="summon-pool-note">{note}</small> : null}
              </dd>
            </div>
          ))}
        </dl>
        <dl className="summon-friend">
          <dt>
            <ReportImage src={ItemCatalog.icon('friendSummon')} alt="" optional />
            {text.copy.report_summon_friend}
          </dt>
          <dd className="report-value">
            {text.count(summon.friendPulls)} <small>{text.copy.summon_pull_unit}</small>
          </dd>
        </dl>
      </div>
    );
    const notes = (
      <>
        <ReportNote text={text.copy.report_summon_note} />
        {summon.estimatedStoryPulls ? (
          <ReportNote
            text={text.message('report_summon_story_estimate', { pulls: text.count(summon.estimatedStoryPulls) })}
          />
        ) : null}
        {data.warnings?.some((warning) => warning.type === 'gacha') ? (
          <ReportNote warning text={text.copy.report_warning_gacha_short} />
        ) : null}
      </>
    );
    return { ratePanel, counts, notes };
  }

  static SummonRankings({ data, text, background }: SectionProps & { background?: boolean }) {
    const summon = data.gachas;
    if (!summon) return null;
    const all = text.message('chaldea_report_pull_stat_top_title', {
      curYear: text.copy.chaldea_report_pull_stat_all,
      count: 3,
    });
    const year = text.message('chaldea_report_pull_stat_top_title', {
      curYear: text.message('chaldea_report_pull_stat_cur_year', { curYear: data.curYear }),
      count: 3,
    });
    const groups = [
      [all, summon.top],
      [year, summon.topThisYear ?? []],
    ] as const;
    return (
      <Section title={text.copy.gacha} scope="TOP BANNERS" motif="summon">
        <div className="summon-rankings">
          {groups.map(([label, pools]) => (
            <div className="pool-group" key={label}>
              <h3 className="data-subhead">{label}</h3>
              {pools.length ? (
                <ol className="pool-list">
                  {pools.slice(0, 3).map((pool, index) => (
                    <RecordRow.Pool key={pool.gachaId} pool={pool} index={index} text={text} background={background} />
                  ))}
                </ol>
              ) : (
                <p className="caption">{text.copy.empty_hint}</p>
              )}
            </div>
          ))}
        </div>
      </Section>
    );
  }
}
