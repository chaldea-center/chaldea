import { Component, type ChangeEvent, type ComponentType } from 'react';
import { ReportData } from './report-data';
import { ReportImages } from './report-images';
import { ReportShare, ReportShareError } from './report-share';
import { ReportText } from './report-text';
import type { ReportViewProps } from './report-view';
import type { ChaldeaReport } from '../types/chaldea-report';
import { ReportLayouts, type ReportLayout } from './report-layout';
import type { Language } from '../types/common';

interface AppState {
  status: 'select' | 'loading' | 'error' | 'ready';
  report?: ChaldeaReport;
  images?: ReportImages;
  error?: ReportShareError;
  layout: ReportLayout;
  language: Language;
  entryLanguage?: Language;
  captureLocked: boolean;
}

interface AppProps {
  rememberLayout?: boolean;
  view: ComponentType<ReportViewProps>;
  loadExample?: () => Promise<string>;
  captureRequested?: ReportViewProps['captureRequested'];
}

export class ReportApp extends Component<AppProps, AppState> {
  private readonly browserLanguage = this.initialLanguage();

  state: AppState = {
    status: this.addressLoader() ? 'loading' : 'select',
    layout: this.props.rememberLayout ? ReportLayouts.initial() : ReportLayouts.ids[0],
    language: this.browserLanguage,
    captureLocked: false,
  };
  private request?: AbortController;

  get images() {
    return this.state.images;
  }

  setCaptureLocked(captureLocked: boolean) {
    this.setState({ captureLocked });
  }

  componentDidMount() {
    document.body.dataset.reportLayout = this.state.layout;
    this.loadFromAddress();
    window.addEventListener('hashchange', this.loadFromAddress);
  }

  componentDidUpdate(_props: Readonly<AppProps>, previous: Readonly<AppState>) {
    if (previous.layout !== this.state.layout) {
      document.body.dataset.reportLayout = this.state.layout;
      if (this.props.rememberLayout) ReportLayouts.save(this.state.layout);
    }
    if (previous.images !== this.state.images) previous.images?.dispose();
  }

  componentWillUnmount() {
    window.removeEventListener('hashchange', this.loadFromAddress);
    this.request?.abort();
    this.images?.dispose();
  }

  private initialLanguage(): Language {
    for (const locale of [...navigator.languages, document.documentElement.lang]) {
      const [language, ...subtags] = locale.toLowerCase().split(/[-_]/);
      if (language === 'zh') {
        if (subtags.includes('hans')) return 'zh';
        return subtags.some((subtag) => ['hant', 'tw', 'hk', 'mo'].includes(subtag)) ? 'zh_Hant' : 'zh';
      }
      if (language === 'en' || language === 'ja' || language === 'ko') return language;
    }
    return 'en';
  }

  private addressLoader(): ((signal: AbortSignal) => Promise<ChaldeaReport>) | undefined {
    const encoded = ReportShare.injectedPayload(document);
    if (encoded) return async () => ReportShare.readInjected(encoded);
    if (location.hash) {
      const url = new URL(location.href);
      return () => ReportShare.decode(url);
    }
    if (import.meta.env.DEV) return (signal) => ReportData.loadFixture(signal);
  }

  private readonly loadFromAddress = () => {
    const read = this.addressLoader();
    if (read) {
      void this.load(read);
      return;
    }
    this.request?.abort();
    this.setState({ status: 'select', report: undefined, images: undefined, error: undefined });
  };

  private async load(read: (signal: AbortSignal) => Promise<ChaldeaReport>) {
    this.request?.abort();
    const request = new AbortController();
    this.request = request;
    this.setState({ status: 'loading', images: undefined });
    try {
      const report = await read(request.signal);
      if (!request.signal.aborted) {
        const images = new ReportImages();
        this.setState(({ entryLanguage }) => ({
          status: 'ready',
          report,
          images,
          language: entryLanguage ?? report.lang,
          entryLanguage: undefined,
          error: undefined,
        }));
      }
    } catch (error) {
      if (!request.signal.aborted)
        this.setState({
          status: 'error',
          report: undefined,
          error: error instanceof ReportShareError ? error : undefined,
        });
    }
  }

  private readonly chooseFile = (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (file) void this.load(() => ReportData.readFile(file));
    event.target.value = '';
  };

  private readonly chooseLanguage = (event: ChangeEvent<HTMLSelectElement>) => {
    const selected = event.currentTarget.value;
    this.setState({ entryLanguage: ReportText.languages.find((language) => language === selected) });
  };

  private errorCopy({ copy }: ReportText, reason?: ReportShareError['reason']) {
    switch (reason) {
      case 'version':
        return [copy.report_entry_version_title, copy.report_entry_version_hint];
      case 'browser':
        return [copy.report_entry_browser_title, copy.report_entry_browser_hint];
      case 'link':
        return [copy.report_entry_link_title, copy.report_entry_link_hint];
      default:
        return [copy.report_entry_read_error_title, copy.report_entry_read_error_hint];
    }
  }

  private renderEntry() {
    const { status, entryLanguage, error } = this.state;
    const { loadExample } = this.props;
    const text = new ReportText(entryLanguage ?? this.browserLanguage);
    const { copy, locale } = text;
    const [errorTitle, errorHint] = this.errorCopy(text, error?.reason);
    return (
      <main className="report-entry" lang={locale}>
        <div className="report-entry-card">
          <div className="report-entry-heading">
            <span className="report-entry-brand">{copy.chaldea_report_title}</span>
            <select
              className="report-entry-language"
              aria-label={copy.settings_language}
              value={entryLanguage ?? ''}
              onChange={this.chooseLanguage}
            >
              <option value="">
                {copy.report_entry_auto_language} · {new ReportText(this.browserLanguage).copy.language}
              </option>
              {ReportText.languages.map((language) => {
                const option = new ReportText(language);
                return (
                  <option key={language} value={language} lang={option.locale}>
                    {option.copy.language}
                  </option>
                );
              })}
            </select>
          </div>
          {status === 'loading' ? (
            <div role="status">
              <h1 className="report-entry-title">{copy.report_entry_loading}</h1>
              <div className="report-entry-progress" aria-hidden="true" />
            </div>
          ) : (
            <>
              {status === 'error' ? (
                <div role="alert">
                  <h1 className="report-entry-title report-entry-error">{errorTitle}</h1>
                  <p className="report-entry-copy">{errorHint}</p>
                  {error?.reason === 'browser' ? (
                    <p className="report-entry-detail" lang="en">
                      Chromium 102+ · Firefox 113+ · Safari 16.4+
                    </p>
                  ) : null}
                </div>
              ) : null}
              {status === 'select' ? (
                <h1 className="report-entry-title">{copy.report_entry_test}</h1>
              ) : (
                <h2 className="report-entry-test">{copy.report_entry_test}</h2>
              )}
              <p className="report-entry-copy">{copy.report_entry_test_hint}</p>
              <div className="report-entry-actions">
                <label className="report-entry-file">
                  <span>{copy.report_entry_choose_file}</span>
                  <input
                    type="file"
                    accept=".json,application/json"
                    aria-label={copy.report_entry_choose_file}
                    onChange={this.chooseFile}
                  />
                </label>
                {loadExample ? (
                  <button
                    className="report-entry-example"
                    type="button"
                    onClick={() => {
                      void this.load(async () => ReportData.parse(JSON.parse(await loadExample())));
                    }}
                  >
                    {copy.report_entry_load_example}
                  </button>
                ) : null}
              </div>
            </>
          )}
        </div>
      </main>
    );
  }

  render() {
    const { status, report, images, layout, language, captureLocked } = this.state;
    if (status !== 'ready' || !report || !images) return this.renderEntry();

    const text = new ReportText(language, report.region);
    const props = {
      data: report,
      text,
      layout,
      captureLocked,
      captureRequested: this.props.captureRequested,
      layoutChanged: (layout: ReportLayout) => this.setState((state) => (state.captureLocked ? null : { layout })),
      languageChanged: (language: Language) => this.setState((state) => (state.captureLocked ? null : { language })),
    };
    const View = this.props.view;
    return (
      <ReportImages.context.Provider value={images}>
        <View {...props} />
      </ReportImages.context.Provider>
    );
  }
}
