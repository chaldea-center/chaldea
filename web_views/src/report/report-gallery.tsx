import { Component } from 'react';
import { Chart } from '../components/report-charts';
import { Badge, Footer, Hero, PageShell, RecordRow, Stat } from '../components/report-parts';
import { ReportSections } from '../components/report-sections';
import { ReportNote, ReportNotices } from '../components/report-notices';
import { GrandSupport } from '../components/report-grand-support';
import type { ReportViewProps } from './report-view';
import styles from '../pages/gallery/gallery.module.css';

interface GalleryState {
  scenario: 'normal' | 'empty' | 'loading' | 'error';
  component: 'hero' | 'stat' | 'chart' | 'record' | 'badge' | 'notices' | 'grandSupport';
  record: 'servant' | 'quest' | 'pool' | 'item';
  background: boolean;
  photoBadge: boolean;
}

export class ReportGallery extends Component<ReportViewProps, GalleryState> {
  state: GalleryState = { scenario: 'normal', component: 'hero', record: 'servant', background: true, photoBadge: false };

  render() {
    const { data, text, layout } = this.props;
    const { scenario, component, record, background, photoBadge } = this.state;
    return <PageShell {...this.props} serverTime={data.build.serverTime}>
      <div className={styles.controls}>
        <label>{text.copy.preview}
          <select value={component} onChange={(event) => this.setState({ component: event.target.value as GalleryState['component'] })}>
            <option value="hero">Hero</option><option value="stat">Stat</option><option value="chart">Chart</option>
            <option value="record">RecordRow</option><option value="badge">Badge</option><option value="notices">ReportNotices</option>
            <option value="grandSupport">{text.copy.chaldea_report_grand_graph}</option>
          </select>
        </label>
        <label>{text.copy.card_collection_status}
          <select value={scenario} onChange={(event) => this.setState({ scenario: event.target.value as GalleryState['scenario'] })}>
            <option value="normal">{text.copy.normal}</option><option value="empty">{text.copy.empty_hint}</option>
            <option value="loading">{text.copy.downloading}</option><option value="error">{text.copy.failed}</option>
          </select>
        </label>
        {component === 'record' ? <label>{text.copy.details}
          <select value={record} onChange={(event) => this.setState({ record: event.target.value as GalleryState['record'] })}>
            <option value="servant">{text.copy.servant}</option><option value="quest">{text.copy.chaldea_report_quests_stat}</option>
            <option value="pool">{text.copy.gacha}</option><option value="item">{text.copy.item}</option>
          </select>
        </label> : null}
        {component === 'record' && record === 'pool' ? <label><input type="checkbox" checked={background}
          onChange={(event) => this.setState({ background: event.target.checked })} />
          {text.language === 'zh' ? '横幅底图' : text.copy.summon_show_banner}</label> : null}
        {component === 'badge' ? <label><input type="checkbox" checked={photoBadge}
          onChange={(event) => this.setState({ photoBadge: event.target.checked })} />{text.copy.preview}</label> : null}
        {import.meta.env.DEV ? <a href="/src/pages/chaldea-report/">{text.copy.chaldea_report_title}</a> : null}
      </div>
      <div className={styles.samples}>
        {scenario === 'normal' ? this.samples() : scenario === 'loading' ?
          <p role="status" className={styles.status}>{text.copy.downloading}</p> : scenario === 'error' ?
            <div role="alert" className={styles.status}>{text.copy.error_no_data_found}
              <button onClick={() => this.setState({ scenario: 'normal' })}>{text.copy.refresh}</button>
            </div> : component === 'chart' ? <div className={styles.status}>
              <Chart.ClassPie groups={[]} text={text} />
              <Chart.BondYears groups={[]} layout={layout} curYear={data.curYear} text={text} />
            </div> : <p className={styles.status}>{text.copy.empty_hint}</p>}
      </div>
      <Footer data={data} text={text} />
    </PageShell>;
  }

  private samples() {
    const { data, text, layout } = this.props;
    const { component, record, background, photoBadge } = this.state;
    const sample = data.svts[0];
    const shared = { data, text };
    switch (component) {
      case 'grandSupport': return data.grandSupports?.length ?
        <GrandSupport slots={data.grandSupports} region={data.region} text={text}
          pushUserSvtId={data.master.pushUserSvtId} /> :
        <p className="caption">{text.copy.empty_hint}</p>;
      case 'hero': return <>
        <div className={layout === 'master-portrait' ? 'issue-cover' : layout === 'chaldea-star-chart' ? 'sky-study' : 'owner-leaf'}>
          <div data-slot="hero"><Hero {...shared} layout={layout} /></div>
        </div>
        <Hero {...shared} layout={layout} compact />
      </>;
      case 'stat': return <>
        <Stat {...shared} />
        <div className={styles['stat-list']}><Stat {...shared} /></div>
      </>;
      case 'chart': return <>
        <ReportSections.Summons {...shared} wide={layout === 'companion-album'} />
        <ReportSections.Collection {...shared} />
        <ReportSections.Enhancement {...shared} />
        <Chart.ClassPie groups={data.svtCollections.byClass} text={text} details />
        <ReportSections.Bonds {...shared} layout={layout} />
        <Chart.BondLevels groups={Object.entries(data.bonds.byLv ?? {}).map(([lv, count]) => ({ lv: Number(lv), count }))}
          layout={layout} text={text} />
        <Chart.GrandBattles battles={data.quests.grandBattles ?? []} text={text} />
      </>;
      case 'record':
        switch (record) {
          case 'quest': return <ReportSections.Quests {...shared} />;
          case 'pool': return <ReportSections.SummonRankings {...shared} background={background} />;
          case 'item': return <ReportSections.Resources {...shared} />;
          case 'servant': return sample ? <div className="servants">
            <RecordRow.Servant servant={sample} roles={['push']} text={text} horizontal />
            <RecordRow.Servant servant={sample} roles={['favorite']} text={text} />
          </div> : <p className="caption">{text.copy.empty_hint}</p>;
        }
        break;
      case 'badge': return <>
        {sample ? <div className="servants">
          <RecordRow.Servant servant={sample} roles={['push', 'favorite']} text={text} onPhoto={photoBadge} />
        </div> : <p className="caption">{text.copy.empty_hint}</p>}
        <div className="master-signature"><span className="master-name">{data.master.name}</span>
          <Badge.Master grade={data.master.magusGrade} text={text} /></div>
      </>;
      case 'notices': return <>
        <ReportNotices warnings={data.warnings} text={text} />
        <ReportNote text={text.copy.report_summon_note} />
        <ReportNote text={text.copy.report_warning_gacha_short} warning />
      </>;
    }
  }
}
