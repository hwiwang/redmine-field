import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:redmine_field/data/models/form_rule_models.dart';
import 'package:redmine_field/data/models/redmine_models.dart';
import 'package:redmine_field/services/form_rule_engine.dart';

void main() {
  group('ProjectFormRuleSet & PMMA Rules JSON', () {
    test('loads and validates pmma_cascade_rules.json', () {
      final file = File('rules/pmma_cascade_rules.json');
      expect(file.existsSync(), isTrue, reason: 'pmma_cascade_rules.json should exist');

      final jsonContent = file.readAsStringSync();
      final map = json.decode(jsonContent) as Map<String, dynamic>;
      final ruleSet = ProjectFormRuleSet.fromJson(map);

      expect(ruleSet.id, 'pmma_unit_subsystem_rules');
      expect(ruleSet.serverUrlPattern, 'pmma');
      expect(ruleSet.cascadeRules.length, 1);
      expect(ruleSet.lookupRules.length, 1);

      final cascade = ruleSet.cascadeRules.first;
      expect(cascade.parentField.name, 'Unit');
      expect(cascade.targetField.name, 'Sub System');
      expect(cascade.prefixTemplate, r'${parent}-');
      expect(cascade.clearOnParentChange, isTrue);

      final lookup = ruleSet.lookupRules.first;
      expect(lookup.sourceField.name, 'Sub System');
      expect(lookup.targetField.name, 'Sub System Description');
      expect(lookup.makeTargetReadonly, isTrue);
      expect(lookup.lookupMap.length, 204);
      expect(lookup.lookupMap['1200-U-01-01'], 'Plant Air System');
      expect(lookup.lookupMap['1600-U-03-01'], 'Cooling Water System');
      expect(lookup.lookupMap['0000-PP-01-01'], 'Overall  Paving');
    });

    test('matchesServerAndProject correctly tests filters', () {
      final ruleSet = ProjectFormRuleSet(
        id: 'test_rule',
        name: 'Test Rule',
        serverUrlPattern: 'redmine.ctci.com',
        projectIdentifier: 'pmma',
      );

      expect(
        ruleSet.matchesServerAndProject(
          serverBaseUrl: 'https://redmine.ctci.com/pmma',
          currentProjectIdentifier: 'pmma',
        ),
        isTrue,
      );

      expect(
        ruleSet.matchesServerAndProject(
          serverBaseUrl: 'https://other.redmine.org',
          currentProjectIdentifier: 'pmma',
        ),
        isFalse,
      );

      expect(
        ruleSet.matchesServerAndProject(
          serverBaseUrl: 'https://redmine.ctci.com/pmma',
          currentProjectIdentifier: 'other_proj',
        ),
        isFalse,
      );
    });
  });

  group('FieldRef matching', () {
    test('matches by id', () {
      const ref = FieldRef(id: 8, name: 'Unit');
      expect(ref.matches(fieldId: 8, fieldName: 'Different Name'), isTrue);
      expect(ref.matches(fieldId: 9, fieldName: 'Unit'), isTrue);
      expect(ref.matches(fieldId: 9, fieldName: 'Other'), isFalse);
    });

    test('matches by case-insensitive name', () {
      const ref = FieldRef(name: 'Sub System');
      expect(ref.matches(fieldId: 99, fieldName: 'sub system'), isTrue);
      expect(ref.matches(fieldId: 99, fieldName: 'Sub System '), isTrue);
      expect(ref.matches(fieldId: 99, fieldName: 'Unit'), isFalse);
    });
  });

  group('FormRuleEngine execution', () {
    late ProjectFormRuleSet pmmaRuleSet;
    late List<RedmineCustomFieldDef> customFields;
    late FormRuleEngine engine;

    setUp(() {
      final file = File('rules/pmma_cascade_rules.json');
      final map = json.decode(file.readAsStringSync()) as Map<String, dynamic>;
      pmmaRuleSet = ProjectFormRuleSet.fromJson(map);

      customFields = [
        const RedmineCustomFieldDef(
          id: 8,
          name: 'Unit',
          fieldFormat: 'list',
          possibleValues: [
            RedmineCustomFieldPossibleValue(value: '1200', label: '1200'),
            RedmineCustomFieldPossibleValue(value: '1600', label: '1600'),
          ],
        ),
        const RedmineCustomFieldDef(
          id: 9,
          name: 'Sub System',
          fieldFormat: 'list',
          possibleValues: [
            RedmineCustomFieldPossibleValue(value: '1200-U-01-01', label: '1200-U-01-01'),
            RedmineCustomFieldPossibleValue(value: '1200-U-02-01', label: '1200-U-02-01'),
            RedmineCustomFieldPossibleValue(value: '1600-U-01-01', label: '1600-U-01-01'),
            RedmineCustomFieldPossibleValue(value: '1600-U-02-01', label: '1600-U-02-01'),
          ],
        ),
        const RedmineCustomFieldDef(
          id: 11,
          name: 'Sub System Description',
          fieldFormat: 'string',
        ),
        const RedmineCustomFieldDef(
          id: 12,
          name: 'Other Field',
          fieldFormat: 'string',
        ),
      ];

      engine = FormRuleEngine(
        ruleSets: [pmmaRuleSet],
        customFields: customFields,
      );
    });

    test('filterOptions filters Sub System based on selected Unit', () {
      final subSystemDef = customFields[1];

      // When Unit is empty, all options or empty depending on logic
      final initialOptions = engine.filterOptions(
        targetField: subSystemDef,
        currentValues: {},
      );
      expect(initialOptions.length, 4);

      // When Unit is 1200
      final unit1200Options = engine.filterOptions(
        targetField: subSystemDef,
        currentValues: {8: '1200'},
      );
      expect(unit1200Options.map((e) => e.value).toList(), [
        '1200-U-01-01',
        '1200-U-02-01',
      ]);

      // When Unit is 1600
      final unit1600Options = engine.filterOptions(
        targetField: subSystemDef,
        currentValues: {8: '1600'},
      );
      expect(unit1600Options.map((e) => e.value).toList(), [
        '1600-U-01-01',
        '1600-U-02-01',
      ]);
    });

    test('checkDependentFieldInvalidations invalidates child when parent changes', () {
      // Current: Unit 1200, Sub System 1200-U-01-01
      final currentValues = {
        8: '1200',
        9: '1200-U-01-01',
      };

      // Change Unit to 1600
      final resets = engine.checkDependentFieldInvalidations(
        changedFieldId: 8,
        newParentValue: '1600',
        currentValues: currentValues,
      );

      expect(resets.containsKey(9), isTrue);
      expect(resets[9], '');

      // Change Unit to same 1200 -> no reset
      final noResets = engine.checkDependentFieldInvalidations(
        changedFieldId: 8,
        newParentValue: '1200',
        currentValues: currentValues,
      );
      expect(noResets.isEmpty, isTrue);
    });

    test('evaluateAutofill maps Sub System to Description', () {
      final currentValues = {
        9: '1200-U-01-01',
      };

      final autofill = engine.evaluateAutofill(currentValues: currentValues);
      expect(autofill[11], 'Plant Air System');

      // Another subsystem
      final currentValues2 = {
        9: '1600-U-03-01',
      };
      final autofill2 = engine.evaluateAutofill(currentValues: currentValues2);
      expect(autofill2[11], 'Cooling Water System');
    });

    test('isFieldReadonly marks target field readonly according to rules', () {
      expect(engine.isFieldReadonly(customFields[0]), isFalse); // Unit
      expect(engine.isFieldReadonly(customFields[1]), isFalse); // Sub System
      expect(engine.isFieldReadonly(customFields[2]), isTrue); // Sub System Description
      expect(engine.isFieldReadonly(customFields[3]), isFalse); // Other
    });
  });
}
