import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/widgets/widgets.dart';

class OptionSelectDialog<T extends Object> extends StatelessWidget {
  final String title;
  final List<T> items;
  final String Function(T item)? format;
  final T? skipValue;

  const OptionSelectDialog({super.key, required this.title, required this.items, this.format, this.skipValue});

  @override
  Widget build(BuildContext context) {
    return SimpleConfirmDialog(
      title: Text(title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in items)
            TextButton(
              onPressed: () => Navigator.of(context).pop(item),
              child: Text(format?.call(item) ?? item.toString(), style: const TextStyle(fontSize: 18)),
            ),
        ],
      ),
      showOk: false,
      showCancel: false,
      actions: [
        if (skipValue case final value?)
          TextButton(onPressed: () => Navigator.of(context).pop(value), child: Text(S.current.skip)),
      ],
    );
  }
}
