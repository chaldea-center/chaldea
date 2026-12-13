import { Component, type ContextType, type ReactNode } from 'react';
import { ReportImages } from '../report/report-images';
import type { Url } from '../types/common';

interface AssetProps {
  src?: Url;
  fallback?: Url;
  eager?: boolean;
}

export class ReportAsset extends Component<
  AssetProps & { children: (src: string | undefined, fallback: boolean) => ReactNode }
> {
  static contextType = ReportImages.context;
  declare context: ContextType<typeof ReportImages.context>;
  private images?: ReportImages;
  private unsubscribe?: () => void;

  componentDidMount() {
    this.subscribe();
  }

  componentDidUpdate(previous: Readonly<AssetProps>) {
    if (
      this.images !== this.context ||
      previous.src !== this.props.src ||
      previous.fallback !== this.props.fallback ||
      previous.eager !== this.props.eager
    ) {
      this.subscribe();
    }
  }

  componentWillUnmount() {
    this.unsubscribe?.();
  }

  private subscribe() {
    const { src, fallback, eager } = this.props;
    this.unsubscribe?.();
    this.images = this.context;
    this.unsubscribe = this.images?.subscribe(src, fallback, eager ?? false, () => this.forceUpdate());
  }

  render() {
    const image = this.context?.resolve(this.props.src, this.props.fallback);
    return this.props.children(image?.data, image?.usedFallback ?? false);
  }
}

export class ReportImage extends Component<AssetProps & { alt: string; className?: string; optional?: boolean }> {
  render() {
    const { src, fallback, eager, alt, className, optional } = this.props;
    return (
      <ReportAsset src={src} fallback={fallback} eager={eager}>
        {(data, usedFallback) =>
          data ? (
            <img
              className={className}
              src={data}
              alt={alt}
              decoding="async"
              data-fallback={usedFallback || undefined}
            />
          ) : optional ? null : (
            <span className={`missing ${className ?? ''}`} role="img" aria-label={alt}>
              –
            </span>
          )
        }
      </ReportAsset>
    );
  }
}
