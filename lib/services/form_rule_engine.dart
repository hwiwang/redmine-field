import '../data/models/form_rule_models.dart';
import '../data/models/redmine_models.dart';

/// Evaluates dynamic cascade filtering and lookup autofill rules on form state.
class FormRuleEngine {
  final List<ProjectFormRuleSet> ruleSets;
  final List<RedmineCustomFieldDef> customFields;

  const FormRuleEngine({
    this.ruleSets = const [],
    this.customFields = const [],
  });

  bool get hasRules => ruleSets.isNotEmpty;

  /// Finds a custom field definition matching a [FieldRef].
  RedmineCustomFieldDef? findField(FieldRef ref) {
    for (final cf in customFields) {
      if (ref.matches(fieldId: cf.id, fieldName: cf.name)) {
        return cf;
      }
    }
    return null;
  }

  /// Determines whether a given custom field is configured to be readonly by any active lookup rule.
  bool isFieldReadonly(RedmineCustomFieldDef field) {
    for (final rs in ruleSets) {
      for (final rule in rs.lookupRules) {
        if (rule.makeTargetReadonly &&
            rule.targetField.matches(fieldId: field.id, fieldName: field.name)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Filters dropdown options for [targetField] based on the current values of its parent field(s).
  List<RedmineCustomFieldPossibleValue> filterOptions({
    required RedmineCustomFieldDef targetField,
    required Map<int, String> currentValues,
  }) {
    var options = List<RedmineCustomFieldPossibleValue>.of(targetField.possibleValues);

    for (final rs in ruleSets) {
      for (final rule in rs.cascadeRules) {
        if (!rule.targetField.matches(
          fieldId: targetField.id,
          fieldName: targetField.name,
        )) {
          continue;
        }

        final parentDef = findField(rule.parentField);
        if (parentDef == null) continue;

        final parentVal = currentValues[parentDef.id] ?? '';
        options = options
            .where((opt) => rule.matchesOption(
                  parentValue: parentVal,
                  optionValue: opt.value,
                ))
            .toList();
      }
    }

    return options;
  }

  /// Checks whether a change in [changedFieldId] invalidates any dependent target field value.
  /// Returns a map of `{ targetFieldId: resetValue }` to be applied if target's current value is no longer valid.
  Map<int, String> checkDependentFieldInvalidations({
    required int changedFieldId,
    required String newParentValue,
    required Map<int, String> currentValues,
  }) {
    final resets = <int, String>{};

    for (final rs in ruleSets) {
      for (final rule in rs.cascadeRules) {
        final parentDef = findField(rule.parentField);
        if (parentDef == null || parentDef.id != changedFieldId) continue;
        if (!rule.clearOnParentChange) continue;

        final targetDef = findField(rule.targetField);
        if (targetDef == null) continue;

        final currentTargetVal = currentValues[targetDef.id];
        if (currentTargetVal != null && currentTargetVal.trim().isNotEmpty) {
          final isStillValid = rule.matchesOption(
            parentValue: newParentValue,
            optionValue: currentTargetVal,
          );
          if (!isStillValid) {
            resets[targetDef.id] = '';
          }
        }
      }
    }

    return resets;
  }

  /// Evaluates all lookup autofill rules and returns `{ targetFieldId: derivedValue }`.
  Map<int, String> evaluateAutofill({
    required Map<int, String> currentValues,
  }) {
    final derived = <int, String>{};

    for (final rs in ruleSets) {
      for (final rule in rs.lookupRules) {
        final sourceDef = findField(rule.sourceField);
        final targetDef = findField(rule.targetField);
        if (sourceDef == null || targetDef == null) continue;

        final sourceVal = currentValues[sourceDef.id] ?? '';
        final lookedUp = rule.lookup(sourceVal);
        if (lookedUp != null) {
          derived[targetDef.id] = lookedUp;
        }
      }
    }

    return derived;
  }
}
