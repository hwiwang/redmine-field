import 'package:material_ui/material_ui.dart';
import '../../l10n/app_localizations.dart';

Future<String?> showSearchablePickerSheet({
  required BuildContext context,
  required String title,
  required List<String> options,
  Map<String, String>? optionLabels,
  String? currentValue,
  bool allowClear = true,
  bool allowCustomInput = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _SearchablePickerSheet(
      title: title,
      options: options,
      optionLabels: optionLabels,
      currentValue: currentValue,
      allowClear: allowClear,
      allowCustomInput: allowCustomInput,
    ),
  );
}

class _SearchablePickerSheet extends StatefulWidget {
  final String title;
  final List<String> options;
  final Map<String, String>? optionLabels;
  final String? currentValue;
  final bool allowClear;
  final bool allowCustomInput;

  const _SearchablePickerSheet({
    required this.title,
    required this.options,
    this.optionLabels,
    this.currentValue,
    required this.allowClear,
    required this.allowCustomInput,
  });

  @override
  State<_SearchablePickerSheet> createState() => _SearchablePickerSheetState();
}

class _SearchablePickerSheetState extends State<_SearchablePickerSheet> {
  String _query = '';

  String _labelFor(String value) => widget.optionLabels?[value] ?? value;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final trimmedQuery = _query.trim();
    final lowerQuery = trimmedQuery.toLowerCase();
    final filtered = widget.options.where((o) {
      if (lowerQuery.isEmpty) return true;
      final lbl = _labelFor(o).toLowerCase();
      return o.toLowerCase().contains(lowerQuery) || lbl.contains(lowerQuery);
    }).toList();

    final hasExactMatch = trimmedQuery.isNotEmpty &&
        widget.options.any(
          (o) =>
              o.toLowerCase() == lowerQuery ||
              _labelFor(o).toLowerCase() == lowerQuery,
        );
    final showCustomEntry =
        widget.allowCustomInput && trimmedQuery.isNotEmpty && !hasExactMatch;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 12,
            bottom: MediaQuery.of(context).viewInsets.bottom + 12,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  if (widget.allowClear)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(''),
                      child: Text(s.clear),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                autofocus: widget.options.length > 12 || widget.allowCustomInput,
                textInputAction: widget.allowCustomInput
                    ? TextInputAction.done
                    : TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: widget.allowCustomInput
                      ? s.searchOrTypeCustomHint
                      : s.searchFilterHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _query = v),
                onSubmitted: (v) {
                  final val = v.trim();
                  if (widget.allowCustomInput && val.isNotEmpty) {
                    Navigator.of(context).pop(val);
                  }
                },
              ),
              if (showCustomEntry) ...[
                const SizedBox(height: 8),
                Card(
                  color: const Color(0xFFEFF6FF),
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.add_circle_outline,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    title: Text(
                      s.useCustomValueOption(trimmedQuery),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () => Navigator.of(context).pop(trimmedQuery),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          widget.allowCustomInput
                              ? s.noMatchingOptionsCustomHint
                              : s.noMatchingOptions,
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.separated(
                        controller: scrollController,
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final item = filtered[idx];
                          final selected = item == widget.currentValue;
                          return ListTile(
                            title: Text(_labelFor(item)),
                            trailing: selected
                                ? Icon(
                                    Icons.check_circle,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  )
                                : null,
                            onTap: () => Navigator.of(context).pop(item),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
