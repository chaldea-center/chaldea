import { Component } from 'react';
import type { ReportText } from '../report/report-text';
import type { ReportWarning } from '../types/chaldea-report';

export class ReportNote extends Component<{ text: string; warning?: boolean }> {
  render() {
    const { text, warning } = this.props;
    return (
      <p className={warning ? 'report-note report-note-warning' : 'report-note'}>
        <span aria-hidden="true">※</span> {text}
      </p>
    );
  }
}

export class ReportNotices extends Component<{ warnings?: ReportWarning[]; text: ReportText }> {
  render() {
    const { warnings, text } = this.props;
    if (!warnings?.length) return null;
    const accuracy = new Set<string>();
    const environment = new Set<string>();
    for (const warning of warnings) {
      switch (warning.type) {
        case 'gacha':
          accuracy.add(text.copy.report_warning_gacha);
          break;
        case 'shop':
          accuracy.add(text.copy.report_warning_shop);
          break;
        case 'appVer':
          environment.add(text.message('report_warning_app_version', warning.params));
          break;
        case 'gameData':
          environment.add(
            text.message('report_warning_game_data', {
              dataDate: text.calendar.format(warning.params.dataTimestamp * 1000),
            }),
          );
          break;
      }
    }
    if (!accuracy.size && !environment.size) return null;
    return (
      <div className="report-notices">
        {this.banner(text.copy.report_warning_accuracy_title, accuracy, true)}
        {this.banner(text.copy.report_warning_environment_title, environment)}
      </div>
    );
  }

  private banner(title: string, messages: Set<string>, warning = false) {
    if (!messages.size) return null;
    return (
      <aside className={warning ? 'report-notice report-notice-warning' : 'report-notice'} aria-label={title}>
        <svg viewBox="0 0 20 20" aria-hidden="true">
          {warning ? (
            <path d="M10 2.5L18 17H2L10 2.5ZM10 7v4m0 3h.01" />
          ) : (
            <path d="M17.5 10a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0ZM10 13.5v-4m0-3h.01" />
          )}
        </svg>
        <div className="report-notice-copy">
          <p>
            <strong>{title}</strong>
          </p>
          <ul>
            {[...messages].map((message) => (
              <li key={message}>{message}</li>
            ))}
          </ul>
        </div>
      </aside>
    );
  }
}
