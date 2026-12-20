import 'package:auto_size_text/auto_size_text.dart';
import 'package:material_ui/material_ui.dart';

import 'custom_dialogs.dart';

class SliderWithPrefix extends StatelessWidget {
  final bool titled;
  final String label;
  final String Function(int v)? valueFormatter;
  final int min;
  final int max;
  final int value;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double> onChange;
  final ValueChanged<double>? onEdit;
  final int? division;
  final double leadingWidth;
  final bool enableInput;
  final EdgeInsetsGeometry? padding;

  const SliderWithPrefix({
    super.key,
    this.titled = false,
    required this.label,
    this.valueFormatter,
    required this.min,
    required this.max,
    required this.value,
    this.onChangeStart,
    required this.onChange,
    this.onEdit,
    this.division,
    this.leadingWidth = 48,
    this.enableInput = true,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    Color? labelColor = enableInput ? Theme.of(context).colorScheme.primary : null;
    Widget header;
    final valueText = valueFormatter?.call(value) ?? value.toString();
    if (titled) {
      header = Text.rich(
        TextSpan(
          text: label,
          children: [
            const TextSpan(text: ': '),
            TextSpan(
              text: valueText,
              style: TextStyle(color: labelColor),
            ),
          ],
        ),
      );
    } else {
      header = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          AutoSizeText(
            label,
            maxLines: 1,
            minFontSize: 10,
            maxFontSize: 16,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: valueText.isEmpty ? labelColor : null),
          ),
          AutoSizeText(valueText, maxLines: 1, minFontSize: 10, maxFontSize: 14, style: TextStyle(color: labelColor)),
        ],
      );
    }

    if (enableInput) {
      header = InkWell(
        onTap: () {
          showDialog(context: context, useRootNavigator: false, builder: getInputDialog);
        },
        child: header,
      );
    }
    Widget slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        trackShape: const _CustomTrackShape(left: 16, right: 16),
      ),
      child: Slider(
        min: min.toDouble(),
        max: max.toDouble(),
        divisions: max > min ? (division ?? max - min) : null,
        value: value.toDouble(),
        label: valueText,
        onChangeStart: onChangeStart,
        onChanged: (v) {
          onChange(v);
        },
      ),
    );
    slider = ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320, maxHeight: 24), child: slider);

    Widget child;
    if (titled) {
      child = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [header, slider],
      );
    } else {
      child = Row(
        children: [
          if (!titled) SizedBox(width: leadingWidth, child: header),
          Flexible(child: slider),
        ],
      );
    }
    if (padding != null) {
      child = Padding(padding: padding!, child: child);
    }
    return child;
  }

  Widget getInputDialog(BuildContext context) {
    String helperText = '$min~$max';
    return InputCancelOkDialog.number(
      title: label,
      initValue: value,
      helperText: helperText,
      keyboardType: const TextInputType.numberWithOptions(signed: true),
      validate: (v) => v >= min && v <= max,
      onSubmit: (v) {
        if (v >= min && v <= max) {
          if (onEdit != null) {
            onEdit!(v.toDouble());
          } else {
            onChange(v.toDouble());
          }
        }
      },
    );
  }
}

class _CustomTrackShape extends RoundedRectSliderTrackShape {
  final double left;
  final double right;

  const _CustomTrackShape({this.left = 0.0, this.right = 0.0});

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = sliderTheme.trackHeight;
    final trackLeft = offset.dx + left;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight!) / 2;
    final trackWidth = parentBox.size.width - left - right;
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }
}

class FouSlider extends StatefulWidget {
  final String label;
  final int value;
  final ValueChanged<int>? onChange;
  final bool titled;

  const FouSlider({super.key, required this.label, required this.value, required this.onChange, this.titled = false});

  @override
  State<FouSlider> createState() => _FouSliderState();
}

class _FouSliderState extends State<FouSlider> {
  late int _dragStartValue = widget.value;

  void _applyValue(double value, {bool snap = false}) {
    int units = (value / 10).round();
    if (snap) {
      // Use the drag's starting value so reaching a tier boundary cannot move the stop mid-gesture.
      final maxUnits = switch (_dragStartValue) {
        < 1000 => 100,
        < 2000 => 200,
        _ => 300,
      };
      units = units.clamp(0, maxUnits);
    }
    if (units > 200) {
      units = units ~/ 10 * 10;
    } else if (units > 100) {
      units = units ~/ 2 * 2;
    }
    final newValue = units * 10;
    if (newValue == widget.value) return;
    widget.onChange?.call(newValue);
  }

  @override
  Widget build(BuildContext context) {
    return SliderWithPrefix(
      titled: widget.titled,
      enableInput: widget.onChange != null,
      label: widget.label,
      min: 0,
      max: 3000,
      value: widget.value,
      valueFormatter: (v) => widget.onChange == null ? '-' : '+$v',
      onChangeStart: (_) => _dragStartValue = widget.value,
      onChange: (v) => _applyValue(v, snap: true),
      // Direct entry uses the same tier rounding and skips the per-drag stop.
      onEdit: _applyValue,
    );
  }
}
