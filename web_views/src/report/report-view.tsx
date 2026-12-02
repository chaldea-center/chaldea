import { Component } from 'react';
import { Footer, Hero, PageShell, Stat } from '../components/report-parts';
import { ReportSections } from '../components/report-sections';
import { ReportNotices } from '../components/report-notices';
import type { ChaldeaReport } from '../types/chaldea-report';
import type { ReportLayout } from './report-layout';
import type { Language } from '../types/common';
import type { ReportText } from './report-text';

export interface ReportViewProps {
  data: ChaldeaReport;
  text: ReportText;
  layout: ReportLayout;
  captureLocked: boolean;
  layoutChanged: (layout: ReportLayout) => void;
  languageChanged: (language: Language) => void;
}

export class ReportView extends Component<ReportViewProps> {
  private readonly initialTitle = document.title;
  private readonly initialLanguage = document.documentElement.lang;

  componentDidMount() {
    this.syncDocumentTitle();
  }

  componentDidUpdate(previous: Readonly<ReportViewProps>) {
    if (previous.text.locale !== this.props.text.locale) this.syncDocumentTitle();
  }

  componentWillUnmount() {
    document.title = this.initialTitle;
    document.documentElement.lang = this.initialLanguage;
  }

  private syncDocumentTitle() {
    const { text } = this.props;
    document.title = text.copy.chaldea_report_title;
    document.documentElement.lang = text.locale;
  }

  render() {
    const { data, text, layout, captureLocked } = this.props;
    const shared = { data, text };
    return <PageShell layout={layout} text={text} serverTime={data.build.serverTime} captureLocked={captureLocked}
      layoutChanged={this.props.layoutChanged} languageChanged={this.props.languageChanged}>
      {layout === 'master-portrait' ? this.cover(shared) : layout === 'chaldea-star-chart' ? this.observatory(shared) : this.album(shared)}
      <Footer data={data} text={text} />
    </PageShell>;
  }

  private cover(shared: Pick<ReportViewProps, 'data' | 'text'>) {
    return <>
      <div className="issue-cover">
        <div data-slot="hero"><Hero {...shared} layout="master-portrait" /></div>
        <div data-slot="stats"><Stat {...shared} /></div>
      </div>
      <ReportNotices warnings={shared.data.warnings} text={shared.text} />
      <div className="issue-features">
        <div data-slot="companions"><ReportSections.Companions {...shared} /></div>
        {shared.data.gachas ? <div data-slot="summons"><ReportSections.Summons {...shared} /></div> : null}
      </div>
      <div className="issue-columns">
        <div data-slot="collection"><ReportSections.Collection {...shared} /></div>
        <div data-slot="bonds"><ReportSections.Bonds {...shared} layout="master-portrait" /></div>
      </div>
      <ReportSections.SummonRankings {...shared} />
      <div className="issue-columns">
        <div data-slot="quests"><ReportSections.Quests {...shared} /></div>
        <div data-slot="resources"><ReportSections.Resources {...shared} /></div>
      </div>
    </>;
  }

  private observatory(shared: Pick<ReportViewProps, 'data' | 'text'>) {
    return <>
      <div className="sky-study">
        <div data-slot="hero"><Hero {...shared} layout="chaldea-star-chart" /></div>
        <div data-slot="stats"><Stat {...shared} /></div>
      </div>
      <ReportNotices warnings={shared.data.warnings} text={shared.text} />
      <div className="observatory">
        <div data-slot="companions"><ReportSections.Companions {...shared} /></div>
        {shared.data.gachas ? <div data-slot="summons"><ReportSections.Summons {...shared} /></div> : null}
      </div>
      <div className="exhibits">
        <div data-slot="collection"><ReportSections.Collection {...shared} /></div>
        <div data-slot="bonds"><ReportSections.Bonds {...shared} layout="chaldea-star-chart" /></div>
      </div>
      <ReportSections.SummonRankings {...shared} />
      <div className="exhibits">
        <div data-slot="quests"><ReportSections.Quests {...shared} /></div>
        <div data-slot="resources"><ReportSections.Resources {...shared} /></div>
      </div>
    </>;
  }

  private album(shared: Pick<ReportViewProps, 'data' | 'text'>) {
    return <>
      <div className="keepsake">
        <div className="owner-leaf">
          <div data-slot="hero"><Hero {...shared} layout="companion-album" /></div>
          <div data-slot="stats"><Stat {...shared} /></div>
        </div>
        <div data-slot="companions" className="photo-leaf"><ReportSections.Companions {...shared} /></div>
      </div>
      <ReportNotices warnings={shared.data.warnings} text={shared.text} />
      <div className="album-leaf album-statistics">
        {shared.data.gachas ? <div data-slot="summons"><ReportSections.Summons {...shared} /></div> : null}
        <div data-slot="collection"><ReportSections.Collection {...shared} /></div>
      </div>
      <div className="album-bonds"><ReportSections.Bonds {...shared} layout="companion-album" /></div>
      <ReportSections.SummonRankings {...shared} />
      <div className="album-leaf"><ReportSections.Quests {...shared} /><ReportSections.Resources {...shared} /></div>
    </>;
  }
}
