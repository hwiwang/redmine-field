import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:redmine_field/data/local/app_database.dart';
import 'package:redmine_field/data/models/redmine_models.dart';
import 'package:redmine_field/data/models/site_script_models.dart';
import 'package:redmine_field/services/site_script/site_script_engine.dart';
import 'package:redmine_field/services/site_script/site_script_extractor.dart';
import 'package:redmine_field/services/site_script/virtual_form.dart';
import 'package:redmine_field/utils/redmine_form_schema_parser.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _readFixture(String name) =>
    File('test/fixtures/site_scripts/$name').readAsStringSync();

List<RedminePriority> _samplePriorities() => const [
      RedminePriority(id: 1, name: 'Low'),
      RedminePriority(id: 2, name: 'Normal'),
      RedminePriority(id: 3, name: 'High'),
      RedminePriority(id: 4, name: 'Urgent'),
      RedminePriority(id: 10, name: 'Punch A'),
      RedminePriority(id: 11, name: 'Punch B'),
      RedminePriority(id: 12, name: 'Punch C'),
      RedminePriority(id: 13, name: 'Punch D'),
      RedminePriority(id: 16, name: 'Critical'),
    ];

VirtualForm _makeForm({
  bool isNewIssue = true,
  String trackerId = '10',
  String priorityId = '1',
  String subject = '',
  Map<int, VirtualField> customFields = const {},
}) {
  final fields = <String, VirtualField>{
    '#issue_tracker_id': VirtualField(
      selector: '#issue_tracker_id',
      value: trackerId,
    ),
    '#issue_priority_id': VirtualField(
      selector: '#issue_priority_id',
      value: priorityId,
      options: _samplePriorities()
          .map((p) => VirtualOption(value: '${p.id}', label: p.name))
          .toList(),
    ),
    '#issue_subject': VirtualField(
      selector: '#issue_subject',
      value: subject,
    ),
  };
  for (final e in customFields.entries) {
    fields['#issue_custom_field_values_${e.key}'] = e.value;
  }
  return VirtualForm(isNewIssue: isNewIssue, fields: fields);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('SiteScriptExtractor', () {
    test('extracts inline form scripts while ignoring src, JSON, CDATA and boilerplate', () {
      final html = '''
<html>
  <head>
    <script src="/javascripts/application.js"></script>
    <script type="application/json">{"foo": "#issue_subject"}</script>
  </head>
  <body>
    <form id="issue-form" action="/issues">
      <input id="issue_subject" name="issue[subject]" />
      <select id="issue_tracker_id" name="issue[tracker_id]"><option value="10">Punch</option></select>
    </form>
    <script>
      // Redmine focus boilerplate (no actionable form mutation)
      \$(function() { \$('#issue_subject').focus(); });
    </script>
    <script type="text/javascript">
      //<![CDATA[
      \$(function() {
        switch(\$('#issue_tracker_id').val()) {
          case '10': \$('#issue_priority_id').val('12'); break;
        }
      });
      //]]>
    </script>
    <script>
      <![CDATA[
      \$('#issue-form').on('submit', function(e) {
        if (\$('#issue_subject').val().includes('x')) { alert('bad'); e.preventDefault(); }
      });
      ]]>
    </script>
  </body>
</html>
''';
      final extracted = RedmineFormSchemaParser.extractInlineScripts(html);
      expect(extracted.length, 2);
      expect(extracted[0], contains("#issue_priority_id"));
      expect(extracted[1], startsWith("\$('#issue-form')"));

      final schema = RedmineFormSchemaParser.parseNewIssueForm(html);
      expect(schema, isNotNull);
      expect(schema!.inlineScripts.length, 2);
    });
  });

  group('Real Redmine user scripts', () {
    test('Script #1 (priority_by_tracker.js) filters priority options by tracker', () {
      final src = _readFixture('priority_by_tracker.js');
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: 's1',
        projectId: 1,
        rawSources: [src],
      );
      expect(analyzed.single.status, SiteScriptStatus.supported);

      // Tracker 10: hides 16, 11, 10; keeps 1, 2, 12, etc.
      final engine10 = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(trackerId: '10'),
      );
      final visible10 =
          engine10.effects.filterPriorities(_samplePriorities()).map((e) => e.id);
      expect(visible10, isNot(anyOf(contains(10), contains(11), contains(16))));
      expect(visible10, containsAll([1, 2, 12]));
      expect(
        engine10.effects.effectsForField('#issue_priority_id'),
        contains(SiteScriptEffectType.optionsFiltered),
      );

      // Tracker 7: hides 11, 10, 12, 13; keeps 3, 4
      final engine7 = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(trackerId: '7'),
      );
      final visible7 =
          engine7.effects.filterPriorities(_samplePriorities()).map((e) => e.id);
      expect(
        visible7,
        isNot(anyOf(contains(10), contains(11), contains(12), contains(13))),
      );
      expect(visible7, containsAll([3, 4]));

      // Default branch: shows 1, 2, 3, 4
      final engineDefault = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(trackerId: '99'),
      );
      final visibleDefault = engineDefault.effects
          .filterPriorities(_samplePriorities())
          .map((e) => e.id);
      expect(visibleDefault, containsAll([1, 2, 3, 4]));
    });

    test('Image 2 (default_priority_new_issue.js) sets priority 12 only on new issue', () {
      final src = _readFixture('default_priority_new_issue.js');
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: 's1',
        projectId: 1,
        rawSources: [src],
      );
      expect(analyzed.single.status, SiteScriptStatus.supported);

      // New issue + Tracker 6 => priority defaults to 12
      final newEngine = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(isNewIssue: true, trackerId: '6', priorityId: '1'),
      );
      expect(newEngine.effects.defaultPriorityId, 12);
      expect(
        newEngine.effects.effectsForField('#issue_priority_id'),
        contains(SiteScriptEffectType.defaultValue),
      );

      // New issue + Tracker 4 => no override
      final newOther = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(isNewIssue: true, trackerId: '4', priorityId: '3'),
      );
      expect(newOther.effects.defaultPriorityId, isNull);

      // Edit issue + Tracker 10 => skipped due to !$('form').hasClass('new_issue')
      final editEngine = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(isNewIssue: false, trackerId: '10', priorityId: '1'),
      );
      expect(editEngine.effects.defaultPriorityId, isNull);
    });

    test('Image 3/4 (general_topic_validation.js) blocks General/通项/通用 with Punch A/B', () {
      final src = _readFixture('general_topic_validation.js');
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: 's1',
        projectId: 1,
        rawSources: [src],
      );
      expect(analyzed.single.status, SiteScriptStatus.supported);

      final engine = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(trackerId: '4', priorityId: '10', subject: '关于通项问题'),
      );

      // Priority 10 + 通项 => blocked
      final res1 = engine.validateSubmit({
        '#issue_subject': '通项整改',
        '#issue_priority_id': '10',
      });
      expect(res1.blocked, isTrue);
      expect(res1.messages, ['General Topic please choice Punch C']);

      // Priority 11 + General => blocked
      final res2 = engine.validateSubmit({
        '#issue_subject': 'General defect',
        '#issue_priority_id': '11',
      });
      expect(res2.blocked, isTrue);
      expect(res2.messages, ['General Topic please choice Punch C']);

      // Priority 12 (Punch C) + 通用 => allowed
      final res3 = engine.validateSubmit({
        '#issue_subject': '通用整改',
        '#issue_priority_id': '12',
      });
      expect(res3.blocked, isFalse);
      expect(res3.messages, isEmpty);
    });

    test('Script #2 (fwd_and_attachment.js) blocks restricted FWD subsystem without false attachment block', () {
      final src = _readFixture('fwd_and_attachment.js');
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: 's1',
        projectId: 1,
        rawSources: [src],
      );
      expect(analyzed.single.status, SiteScriptStatus.supported);

      final engine = SiteScriptEngine.forForm(
        scripts: analyzed,
        form: _makeForm(
          trackerId: '4',
          customFields: {
            1: VirtualField(selector: '#issue_custom_field_values_1'),
          },
        ),
      );

      // Restricted MC value 5.3.07 + Tracker 4 => blocked with single unique alert
      final blockedMc = engine.validateSubmit({
        '#issue_tracker_id': '4',
        '#issue_custom_field_values_1': '5.3.07',
      });
      expect(blockedMc.blocked, isTrue);
      expect(blockedMc.messages, [
        'The subsystem FWD was done for a while, please check or input with the Tracker of "Punch after FWD".',
      ]);

      // Restricted FWD value 5.3.08 + Tracker 8 => blocked
      final blockedFwd = engine.validateSubmit({
        '#issue_tracker_id': '8',
        '#issue_custom_field_values_1': '5.3.08',
      });
      expect(blockedFwd.blocked, isTrue);

      // Unrestricted value or Tracker 10 => allowed (attachment DOM check stays JsUnknown, not blocking)
      final allowed = engine.validateSubmit({
        '#issue_tracker_id': '10',
        '#issue_custom_field_values_1': '5.3.08',
      });
      expect(allowed.blocked, isFalse);
      expect(allowed.messages, isEmpty);
    });

    test('PMMA script (pmma_unit_subsystem.js) handles cascade filtering, autofill, readonly, and reset', () {
      final src = _readFixture('pmma_unit_subsystem.js');
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: 's_pmma',
        projectId: 2,
        rawSources: [src],
      );
      expect(analyzed.single.status, SiteScriptStatus.supported);

      const allSubSystems = [
        RedmineCustomFieldPossibleValue(value: '1200-U-01-01', label: '1200-U-01-01'),
        RedmineCustomFieldPossibleValue(value: '1200-U-02-01', label: '1200-U-02-01'),
        RedmineCustomFieldPossibleValue(value: '1600-U-03-01', label: '1600-U-03-01'),
      ];

      final form = _makeForm(
        customFields: {
          8: VirtualField(
            selector: '#issue_custom_field_values_8',
            value: '',
            options: [
              VirtualOption(value: '', label: ''),
              VirtualOption(value: '1200', label: '1200'),
              VirtualOption(value: '1600', label: '1600'),
            ],
          ),
          9: VirtualField(
            selector: '#issue_custom_field_values_9',
            value: '',
            options: [
              VirtualOption(value: '', label: ''),
              for (final pv in allSubSystems)
                VirtualOption(value: pv.value, label: pv.label),
            ],
          ),
          11: VirtualField(
            selector: '#issue_custom_field_values_11',
            value: '',
          ),
        },
      );

      final engine = SiteScriptEngine.forForm(scripts: analyzed, form: form);

      // Description should be locked readonly
      expect(engine.effects.readonlyCustomFieldIds, contains(11));
      expect(
        engine.effects.effectsForField('#issue_custom_field_values_11'),
        contains(SiteScriptEffectType.readonly),
      );

      // Initially Unit is empty -> 0 non-empty Sub System options
      expect(engine.effects.filterCustomFieldOptions(9, allSubSystems), isEmpty);

      // Select Unit = '1200' -> filtered to 1200-*
      engine.onFieldChanged('#issue_custom_field_values_8', '1200');
      final filtered1200 = engine.effects
          .filterCustomFieldOptions(9, allSubSystems)
          .map((e) => e.value)
          .toList();
      expect(filtered1200, ['1200-U-01-01', '1200-U-02-01']);

      // Select Sub System = '1200-U-01-01' -> autofills 'Plant Air System'
      engine.onFieldChanged('#issue_custom_field_values_9', '1200-U-01-01');
      expect(
        engine.effects.derivedCustomFieldValues[11],
        'Plant Air System',
      );

      // Change Unit = '1600' -> clears Sub System & Description and updates options
      engine.onFieldChanged('#issue_custom_field_values_8', '1600');
      expect(engine.effects.derivedCustomFieldValues[9], '');
      expect(engine.effects.derivedCustomFieldValues[11], '');
      expect(
        engine.effects
            .filterCustomFieldOptions(9, allSubSystems)
            .map((e) => e.value)
            .toList(),
        ['1600-U-03-01'],
      );
    });
  });

  group('Security, resource caps, atomicity, and isolation', () {
    test('rejects dangerous globals, network calls, template literals, oversized scripts, and infinite loops', () {
      final evalScripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: ["if (false) { eval('1+1'); }"],
      );
      expect(evalScripts.single.status, SiteScriptStatus.unsupported);

      final fetchScripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: ["fetch('https://evil.test');"],
      );
      expect(fetchScripts.single.status, SiteScriptStatus.unsupported);

      final xhrScripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: ['var x = new XMLHttpRequest();'],
      );
      expect(xhrScripts.single.status, SiteScriptStatus.unsupported);

      final ajaxScripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: [r"$.ajax({ url: '/x' });"],
      );
      expect(ajaxScripts.single.status, SiteScriptStatus.unsupported);

      final oversized = 'var a = "${'x' * (SiteScriptExtractor.maxScriptBytes + 10)}";';
      final largeScripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: [oversized],
      );
      expect(largeScripts.single.status, SiteScriptStatus.unsupported);

      final loopScripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: [r"while(true) { $('#issue_priority_id').val('12'); }"],
      );
      final engine = SiteScriptEngine.forForm(
        scripts: loopScripts,
        form: _makeForm(priorityId: '1'),
      );
      expect(engine.effects.skippedScriptCount, 1);
      expect(engine.effects.activeScriptCount, 0);
      expect(engine.effects.defaultPriorityId, isNull);
    });

    test('rolls back mutations atomically if a script fails mid-execution', () {
      final partialBad = r'''
$(function() {
  $('#issue_priority_id').val('12');
  $('#issue_priority_id > option[value="16"]').hide();
  while (true) {}
});
''';
      final scripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: [partialBad],
      );
      final engine = SiteScriptEngine.forForm(
        scripts: scripts,
        form: _makeForm(priorityId: '1'),
      );
      expect(engine.effects.skippedScriptCount, 1);
      expect(engine.effects.defaultPriorityId, isNull);
      expect(
        engine.effects.filterPriorities(_samplePriorities()).map((e) => e.id),
        contains(16),
      );
      expect(engine.effects.isFieldControlled('#issue_priority_id'), isFalse);
    });

    test('PMMA cascade continues working even when a subsequent script fails and rolls back', () {
      final pmmaSrc = _readFixture('pmma_unit_subsystem.js');
      const failingAfterScript = r'''
$(function() {
  $('#issue_custom_field_values_8').val('BAD_VALUE');
  while (true) {}
});
''';
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: 's_pmma',
        projectId: 2,
        rawSources: [pmmaSrc, failingAfterScript],
      );

      const allSubSystems = [
        RedmineCustomFieldPossibleValue(value: '500-U-01-01', label: '500-U-01-01'),
        RedmineCustomFieldPossibleValue(value: '1200-U-01-01', label: '1200-U-01-01'),
      ];

      final form = _makeForm(
        customFields: {
          8: VirtualField(
            selector: '#issue_custom_field_values_8',
            value: '',
            options: [
              VirtualOption(value: '', label: ''),
              VirtualOption(value: '500', label: '500'),
              VirtualOption(value: '1200', label: '1200'),
            ],
          ),
          9: VirtualField(
            selector: '#issue_custom_field_values_9',
            value: '',
            options: [
              VirtualOption(value: '', label: ''),
              for (final pv in allSubSystems)
                VirtualOption(value: pv.value, label: pv.label),
            ],
          ),
          11: VirtualField(
            selector: '#issue_custom_field_values_11',
            value: '',
          ),
        },
      );

      final engine = SiteScriptEngine.forForm(scripts: analyzed, form: form);
      expect(engine.effects.activeScriptCount, 1);
      expect(engine.effects.skippedScriptCount, 1);
      expect(engine.effects.diagnostics[0].source, contains('subSystemMap'));
      expect(engine.effects.diagnostics[1].source, contains('BAD_VALUE'));
      expect(engine.effects.diagnostics[1].reason, isNotEmpty);

      // Selecting Unit = 500 without switching tracker must still filter Sub Sys No.
      engine.onFieldChanged('#issue_custom_field_values_8', '500');
      final filtered500 = engine.effects
          .filterCustomFieldOptions(9, allSubSystems)
          .map((e) => e.value)
          .toList();
      expect(filtered500, ['500-U-01-01']);

      engine.onFieldChanged('#issue_custom_field_values_9', '500-U-01-01');
      expect(
        engine.effects.derivedCustomFieldValues[11],
        'Fire Water Main System',
      );
    });

    test('supports VirtualFieldCollection.each() iteration', () {
      const eachScript = r'''
$(function() {
  $('#issue_custom_field_values_8, #issue_custom_field_values_9').each(function() {
    $(this).prop('readonly', true);
  });
});
''';
      final scripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: [eachScript],
      );
      final engine = SiteScriptEngine.forForm(
        scripts: scripts,
        form: _makeForm(
          customFields: {
            8: VirtualField(selector: '#issue_custom_field_values_8'),
            9: VirtualField(selector: '#issue_custom_field_values_9'),
          },
        ),
      );
      expect(engine.effects.activeScriptCount, 1);
      expect(engine.effects.readonlyCustomFieldIds, containsAll([8, 9]));
    });

    test('treats style-only scripts as no-op without marking field controlled', () {
      final styleOnly = r'''
$(function() {
  $('#issue_subject').css({'background-color': '#eee'}).addClass('highlight');
});
''';
      final scripts = SiteScriptEngine.analyzeScripts(
        serverId: 's',
        projectId: 1,
        rawSources: [styleOnly],
      );
      final engine = SiteScriptEngine.forForm(
        scripts: scripts,
        form: _makeForm(),
      );
      expect(engine.effects.activeScriptCount, 1);
      expect(engine.effects.isFieldControlled('#issue_subject'), isFalse);
    });

    test('AppDatabase v4 isolates site scripts strictly by (serverId, projectId)', () async {
      final sqliteDb = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, _) => AppDatabase.createSchema(db),
        ),
      );
      final db = AppDatabase(injectedDb: sqliteDb);

      final s1p1 = SiteScriptEngine.analyzeScripts(
        serverId: 'srvA',
        projectId: 1,
        rawSources: [_readFixture('priority_by_tracker.js')],
      );
      final s1p2 = SiteScriptEngine.analyzeScripts(
        serverId: 'srvA',
        projectId: 2,
        rawSources: [_readFixture('pmma_unit_subsystem.js')],
      );

      await db.replaceSiteScripts('srvA', 1, s1p1);
      await db.replaceSiteScripts('srvA', 2, s1p2);

      final loadedA1 = await db.loadSiteScripts('srvA', 1);
      final loadedA2 = await db.loadSiteScripts('srvA', 2);
      final loadedB1 = await db.loadSiteScripts('srvB', 1);

      expect(loadedA1.single.source, contains('hideOption'));
      expect(loadedA2.single.source, contains('subSystemMap'));
      expect(loadedB1, isEmpty);

      await db.clearSiteScriptsForServer('srvA');
      expect(await db.loadSiteScripts('srvA', 1), isEmpty);
      expect(await db.loadSiteScripts('srvA', 2), isEmpty);
      await sqliteDb.close();
    });
  });
}
