enum SiteScriptEffectType {
  optionsFiltered,
  defaultValue,
  readonly,
  autofill,
}

class JsUnknown {
  const JsUnknown._();
  static const JsUnknown instance = JsUnknown._();
}

class VirtualOption {
  String value;
  String label;
  bool hidden;
  bool disabled;
  bool selected;

  VirtualOption({
    required this.value,
    required this.label,
    this.hidden = false,
    this.disabled = false,
    this.selected = false,
  });

  VirtualOption clone() => VirtualOption(
        value: value,
        label: label,
        hidden: hidden,
        disabled: disabled,
        selected: selected,
      );
}

class VirtualField {
  final String selector;
  String value;
  bool readonly;
  bool disabled;
  List<VirtualOption> options;
  bool optionsReplaced;

  VirtualField({
    required this.selector,
    this.value = '',
    this.readonly = false,
    this.disabled = false,
    List<VirtualOption>? options,
    this.optionsReplaced = false,
  }) : options = options ?? <VirtualOption>[];

  VirtualField clone() => VirtualField(
        selector: selector,
        value: value,
        readonly: readonly,
        disabled: disabled,
        options: options.map((o) => o.clone()).toList(),
        optionsReplaced: optionsReplaced,
      );
}

class VirtualFormSnapshot {
  final Map<String, VirtualField> fields;
  final Map<String, String> scriptAssignedValues;
  final Set<String> readonlyFields;
  final Map<String, Set<SiteScriptEffectType>> fieldEffects;

  VirtualFormSnapshot({
    required this.fields,
    required this.scriptAssignedValues,
    required this.readonlyFields,
    required this.fieldEffects,
  });
}

class VirtualForm {
  final bool isNewIssue;
  final Map<String, VirtualField> fields;
  final Map<String, String> scriptAssignedValues = {};
  final Set<String> readonlyFields = {};
  final Map<String, Set<SiteScriptEffectType>> fieldEffects = {};

  /// Tracks whether the current evaluation phase is initialization/tracker-switch
  /// vs live user field change.
  bool isInitPhase = true;

  VirtualForm({
    required this.isNewIssue,
    required Map<String, VirtualField> fields,
  }) : fields = {
          for (final e in fields.entries) e.key: e.value.clone(),
        };

  VirtualFormSnapshot snapshot() => VirtualFormSnapshot(
        fields: {for (final e in fields.entries) e.key: e.value.clone()},
        scriptAssignedValues: Map<String, String>.from(scriptAssignedValues),
        readonlyFields: Set<String>.from(readonlyFields),
        fieldEffects: {
          for (final e in fieldEffects.entries)
            e.key: Set<SiteScriptEffectType>.from(e.value),
        },
      );

  void restore(VirtualFormSnapshot snap) {
    fields.removeWhere((k, _) => !snap.fields.containsKey(k));
    for (final entry in snap.fields.entries) {
      final existing = fields[entry.key];
      final snapField = entry.value;
      if (existing != null) {
        existing
          ..value = snapField.value
          ..readonly = snapField.readonly
          ..disabled = snapField.disabled
          ..optionsReplaced = snapField.optionsReplaced
          ..options.clear()
          ..options.addAll(snapField.options.map((o) => o.clone()));
      } else {
        fields[entry.key] = snapField.clone();
      }
    }
    scriptAssignedValues
      ..clear()
      ..addAll(snap.scriptAssignedValues);
    readonlyFields
      ..clear()
      ..addAll(snap.readonlyFields);
    fieldEffects
      ..clear()
      ..addAll({
        for (final e in snap.fieldEffects.entries)
          e.key: Set<SiteScriptEffectType>.from(e.value),
      });
  }

  void addEffect(String selector, SiteScriptEffectType effect) {
    fieldEffects.putIfAbsent(selector, () => <SiteScriptEffectType>{}).add(effect);
  }
}

// === Selector Parsing & Virtual jQuery Wrappers ===

final RegExp _knownFieldSelectorRe = RegExp(
  r'^#issue_(?:tracker_id|priority_id|status_id|assigned_to_id|subject|description|start_date|due_date|category_id|fixed_version_id|custom_field_values_\d+)$',
);

final RegExp _childOptionSelectorRe = RegExp(
  r'^(#issue_[A-Za-z0-9_]+)\s*(?:>\s*)?option(?:\[value\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\]]*))\])?$',
);

final RegExp _subOptionSelectorRe = RegExp(
  r'^option(?:\[value\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27|([^\]]*))\])?$',
);

List<String> splitSelectors(String raw) {
  final parts = <String>[];
  final buf = StringBuffer();
  var bracketDepth = 0;
  int? quoteChar;
  for (var i = 0; i < raw.length; i++) {
    final c = raw.codeUnitAt(i);
    if (quoteChar != null) {
      buf.writeCharCode(c);
      if (c == quoteChar && (i == 0 || raw.codeUnitAt(i - 1) != 0x5c)) {
        quoteChar = null;
      }
      continue;
    }
    if (c == 0x22 || c == 0x27) {
      quoteChar = c;
      buf.writeCharCode(c);
      continue;
    }
    if (c == 0x5b) {
      bracketDepth++;
      buf.writeCharCode(c);
      continue;
    }
    if (c == 0x5d && bracketDepth > 0) {
      bracketDepth--;
      buf.writeCharCode(c);
      continue;
    }
    if (c == 0x2c && bracketDepth == 0) {
      final part = buf.toString().trim();
      if (part.isNotEmpty) parts.add(part);
      buf.clear();
      continue;
    }
    buf.writeCharCode(c);
  }
  final tail = buf.toString().trim();
  if (tail.isNotEmpty) parts.add(tail);
  return parts;
}

abstract class JqObject {
  const JqObject();
}

class DocumentJqObject extends JqObject {
  const DocumentJqObject();
}

class FormJqObject extends JqObject {
  final String selector;
  const FormJqObject(this.selector);
}

class UnknownJqCollection extends JqObject {
  const UnknownJqCollection();
}

class VirtualFieldCollection extends JqObject {
  final VirtualForm? form;
  final List<String> selectors;
  final List<VirtualField>? staticFields;

  VirtualFieldCollection({
    required this.selectors,
    this.form,
    this.staticFields,
  });

  List<VirtualField> get fields {
    final f = form;
    if (f != null) {
      return [
        for (final s in selectors)
          if (f.fields[s] != null) f.fields[s]!,
      ];
    }
    return staticFields ?? const [];
  }

  static String? parseOptionValueFilter(String subSelector) {
    final m = _subOptionSelectorRe.firstMatch(subSelector.trim());
    if (m == null) return null;
    return m.group(1) ?? m.group(2) ?? m.group(3);
  }

  static bool matchesAnyOption(String subSelector) =>
      _subOptionSelectorRe.hasMatch(subSelector.trim());
}

class VirtualOptionCollection extends JqObject {
  final VirtualField? parentField;
  final List<VirtualOption> options;

  VirtualOptionCollection({this.parentField, required this.options});
}

JqObject resolveJqSelector(Object? rawSelector, VirtualForm form) {
  if (rawSelector is JqObject) return rawSelector;
  if (rawSelector is VirtualOption) {
    return VirtualOptionCollection(options: [rawSelector]);
  }
  if (rawSelector is VirtualField) {
    return VirtualFieldCollection(
      selectors: [rawSelector.selector],
      form: form,
      staticFields: [rawSelector],
    );
  }
  if (rawSelector is! String) return const UnknownJqCollection();

  final sel = rawSelector.trim();
  if (sel.isEmpty) return const UnknownJqCollection();

  if (sel == 'document') return const DocumentJqObject();
  if (sel == 'form' ||
      sel == '#issue-form' ||
      sel == 'form#issue-form' ||
      sel == 'form.new_issue' ||
      sel == 'form.edit_issue') {
    return FormJqObject(sel);
  }

  // Child option selector, e.g. #issue_priority_id > option[value="16"]
  final childOpt = _childOptionSelectorRe.firstMatch(sel);
  if (childOpt != null) {
    final fieldSel = childOpt.group(1)!;
    final field = form.fields[fieldSel];
    if (field == null) {
      return VirtualOptionCollection(options: []);
    }
    final hasValueFilter = childOpt.group(2) != null ||
        childOpt.group(3) != null ||
        childOpt.group(4) != null;
    if (!hasValueFilter) {
      return VirtualOptionCollection(
        parentField: field,
        options: List<VirtualOption>.of(field.options),
      );
    }
    final targetVal =
        (childOpt.group(2) ?? childOpt.group(3) ?? childOpt.group(4) ?? '').trim();
    return VirtualOptionCollection(
      parentField: field,
      options: field.options.where((o) => o.value.trim() == targetVal).toList(),
    );
  }

  // Known form field selector(s)
  final parts = splitSelectors(sel);
  if (parts.isNotEmpty && parts.every(_knownFieldSelectorRe.hasMatch)) {
    return VirtualFieldCollection(selectors: parts, form: form);
  }

  return const UnknownJqCollection();
}
