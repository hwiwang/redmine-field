import 'dart:convert';
import '../../data/models/redmine_models.dart';
import '../../data/models/site_script_models.dart';
import 'js_lexer.dart';
import 'js_parser.dart';
import 'site_script_extractor.dart';
import 'virtual_form.dart';

class _JsUndefined {
  const _JsUndefined._();
  static const instance = _JsUndefined._();
}

class _ReturnSignal implements Exception {
  final Object? value;
  const _ReturnSignal(this.value);
}

class _BreakSignal implements Exception {
  const _BreakSignal();
}

class _ContinueSignal implements Exception {
  const _ContinueSignal();
}

class _JsEnv {
  final _JsEnv? parent;
  final Map<String, Object?> _vars = {};

  _JsEnv([this.parent]);

  void define(String name, Object? value) {
    _vars[name] = value;
  }

  bool containsLocal(String name) => _vars.containsKey(name);

  Object? get(String name) {
    if (_vars.containsKey(name)) return _vars[name];
    if (parent != null) return parent!.get(name);
    return _JsUndefined.instance;
  }

  void assign(String name, Object? value) {
    if (_vars.containsKey(name)) {
      _vars[name] = value;
      return;
    }
    if (parent != null) {
      parent!.assign(name, value);
      return;
    }
    _vars[name] = value;
  }
}

abstract class _JsCallable {
  Object? call(_Interpreter interp, Object? thisArg, List<Object?> args);
}

class _JsUserFunction extends _JsCallable {
  final List<String> params;
  final BlockStmt body;
  final _JsEnv closure;

  _JsUserFunction(this.params, this.body, this.closure);

  @override
  Object? call(_Interpreter interp, Object? thisArg, List<Object?> args) {
    final fnEnv = _JsEnv(closure);
    fnEnv.define('this', thisArg ?? _JsUndefined.instance);
    for (var i = 0; i < params.length; i++) {
      fnEnv.define(
        params[i],
        i < args.length ? args[i] : _JsUndefined.instance,
      );
    }
    try {
      interp.execBlock(body, fnEnv);
    } on _ReturnSignal catch (ret) {
      return ret.value;
    }
    return _JsUndefined.instance;
  }
}

class _JsNativeFunction extends _JsCallable {
  final Object? Function(_Interpreter interp, Object? thisArg, List<Object?> args)
      fn;
  _JsNativeFunction(this.fn);

  @override
  Object? call(_Interpreter interp, Object? thisArg, List<Object?> args) =>
      fn(interp, thisArg, args);
}

class _RegisteredFieldHandler {
  final int scriptIndex;
  final String selector;
  final String eventName;
  final String? namespace;
  final _JsCallable fn;

  _RegisteredFieldHandler({
    required this.scriptIndex,
    required this.selector,
    required this.eventName,
    this.namespace,
    required this.fn,
  });
}

class _RegisteredSubmitHandler {
  final int scriptIndex;
  final String target;
  final _JsCallable fn;

  _RegisteredSubmitHandler({
    required this.scriptIndex,
    required this.target,
    required this.fn,
  });
}

class SiteScriptDiagnostic {
  final String scriptHash;
  final SiteScriptStatus status;
  final String? reason;
  final String source;

  const SiteScriptDiagnostic({
    required this.scriptHash,
    required this.status,
    this.reason,
    this.source = '',
  });
}

class SiteScriptEffects {
  final VirtualForm _form;
  final int activeScriptCount;
  final int skippedScriptCount;
  final List<SiteScriptDiagnostic> diagnostics;

  SiteScriptEffects(
    this._form, {
    required this.activeScriptCount,
    required this.skippedScriptCount,
    required this.diagnostics,
  });

  List<RedminePriority> filterPriorities(List<RedminePriority> all) {
    final field = _form.fields['#issue_priority_id'];
    if (field == null) return all;

    if (field.optionsReplaced) {
      final byId = {for (final p in all) '${p.id}': p};
      final out = <RedminePriority>[];
      for (final opt in field.options) {
        if (opt.hidden || opt.disabled) continue;
        final matched = byId[opt.value.trim()];
        if (matched != null) out.add(matched);
      }
      return out;
    }

    final hiddenIds = <String>{};
    for (final opt in field.options) {
      if (opt.hidden || opt.disabled) {
        hiddenIds.add(opt.value.trim());
      }
    }
    if (hiddenIds.isEmpty) return all;
    return all.where((p) => !hiddenIds.contains('${p.id}')).toList();
  }

  List<RedmineCustomFieldPossibleValue> filterCustomFieldOptions(
    int cfId,
    List<RedmineCustomFieldPossibleValue> all,
  ) {
    final field = _form.fields['#issue_custom_field_values_$cfId'];
    if (field == null) return all;

    if (field.optionsReplaced) {
      final byVal = {for (final pv in all) pv.value.trim(): pv};
      final out = <RedmineCustomFieldPossibleValue>[];
      for (final opt in field.options) {
        if (opt.hidden || opt.disabled) continue;
        final val = opt.value.trim();
        if (val.isEmpty) continue;
        final matched = byVal[val];
        out.add(
          matched ??
              RedmineCustomFieldPossibleValue(value: opt.value, label: opt.label),
        );
      }
      return out;
    }

    final hiddenVals = <String>{};
    for (final opt in field.options) {
      if (opt.hidden || opt.disabled) {
        hiddenVals.add(opt.value.trim());
      }
    }
    if (hiddenVals.isEmpty) return all;
    return all.where((pv) => !hiddenVals.contains(pv.value.trim())).toList();
  }

  int? get defaultPriorityId {
    final raw = _form.scriptAssignedValues['#issue_priority_id'];
    if (raw == null || raw.trim().isEmpty) return null;
    return int.tryParse(raw.trim());
  }

  Map<int, String> get derivedCustomFieldValues {
    final out = <int, String>{};
    for (final entry in _form.scriptAssignedValues.entries) {
      const prefix = '#issue_custom_field_values_';
      if (entry.key.startsWith(prefix)) {
        final id = int.tryParse(entry.key.substring(prefix.length));
        if (id != null && id > 0) {
          out[id] = entry.value;
        }
      }
    }
    return out;
  }

  Set<int> get readonlyCustomFieldIds {
    final out = <int>{};
    const prefix = '#issue_custom_field_values_';
    for (final sel in _form.readonlyFields) {
      if (sel.startsWith(prefix)) {
        final id = int.tryParse(sel.substring(prefix.length));
        if (id != null && id > 0) {
          out.add(id);
        }
      }
    }
    return out;
  }

  Set<SiteScriptEffectType> effectsForField(String selector) =>
      _form.fieldEffects[selector] ?? const {};

  bool isFieldControlled(String selector) =>
      (_form.fieldEffects[selector]?.isNotEmpty ?? false);
}

class SiteScriptSubmitResult {
  final bool blocked;
  final List<String> messages;

  const SiteScriptSubmitResult({
    this.blocked = false,
    this.messages = const [],
  });
}

class SiteScriptEngine {
  static const int maxSteps = 50000;
  static const int maxCallDepth = 32;

  final List<SiteScript> _scripts;
  final VirtualForm _form;
  final List<_RegisteredFieldHandler> _fieldHandlers = [];
  final List<_RegisteredSubmitHandler> _submitHandlers = [];
  final List<SiteScriptDiagnostic> _diagnostics = [];
  final Set<int> _failedScriptIndices = {};

  SiteScriptEngine._(this._scripts, this._form);

  /// Statically parses and validates raw inline scripts for persistence.
  static List<SiteScript> analyzeScripts({
    required String serverId,
    required int projectId,
    required List<String> rawSources,
  }) {
    final now = DateTime.now().toIso8601String();
    final out = <SiteScript>[];
    final seenHashes = <String>{};

    for (final src in rawSources) {
      final trimmed = src.trim();
      if (trimmed.isEmpty) continue;
      final hash = computeScriptHash(trimmed);
      if (!seenHashes.add(hash)) continue;

      if (utf8.encode(trimmed).length > SiteScriptExtractor.maxScriptBytes) {
        out.add(SiteScript(
          serverId: serverId,
          projectId: projectId,
          scriptHash: hash,
          source: trimmed,
          status: SiteScriptStatus.unsupported,
          reason: 'Script exceeds 200 KB size limit',
          updatedAt: now,
        ));
        continue;
      }

      try {
        final tokens = JsLexer(trimmed).tokenize();
        JsParser(tokens).parseProgram();
        out.add(SiteScript(
          serverId: serverId,
          projectId: projectId,
          scriptHash: hash,
          source: trimmed,
          status: SiteScriptStatus.supported,
          updatedAt: now,
        ));
      } on UnsupportedScriptException catch (e) {
        out.add(SiteScript(
          serverId: serverId,
          projectId: projectId,
          scriptHash: hash,
          source: trimmed,
          status: SiteScriptStatus.unsupported,
          reason: e.reason,
          updatedAt: now,
        ));
      } catch (e) {
        out.add(SiteScript(
          serverId: serverId,
          projectId: projectId,
          scriptHash: hash,
          source: trimmed,
          status: SiteScriptStatus.unsupported,
          reason: 'Parse error: $e',
          updatedAt: now,
        ));
      }
    }

    return out;
  }

  /// Instantiates a live engine for [form] and executes all supported scripts.
  factory SiteScriptEngine.forForm({
    required List<SiteScript> scripts,
    required VirtualForm form,
  }) {
    final engine = SiteScriptEngine._(scripts, form);
    engine._initialize();
    return engine;
  }

  void _initialize() {
    _form.isInitPhase = true;
    for (var i = 0; i < _scripts.length; i++) {
      final script = _scripts[i];
      if (script.status != SiteScriptStatus.supported) {
        _failedScriptIndices.add(i);
        _diagnostics.add(SiteScriptDiagnostic(
          scriptHash: script.scriptHash,
          status: script.status,
          reason: script.reason,
          source: script.source,
        ));
        continue;
      }

      final snap = _form.snapshot();
      final prevFieldCount = _fieldHandlers.length;
      final prevSubmitCount = _submitHandlers.length;

      try {
        final tokens = JsLexer(script.source).tokenize();
        final ast = JsParser(tokens).parseProgram();
        final interp = _Interpreter(
          engine: this,
          scriptIndex: i,
          form: _form,
        );
        interp.runProgram(ast);
        _diagnostics.add(SiteScriptDiagnostic(
          scriptHash: script.scriptHash,
          status: SiteScriptStatus.supported,
          source: script.source,
        ));
      } catch (e) {
        // Atomic rollback on any script failure
        _form.restore(snap);
        if (_fieldHandlers.length > prevFieldCount) {
          _fieldHandlers.removeRange(prevFieldCount, _fieldHandlers.length);
        }
        if (_submitHandlers.length > prevSubmitCount) {
          _submitHandlers.removeRange(prevSubmitCount, _submitHandlers.length);
        }
        _failedScriptIndices.add(i);
        _diagnostics.add(SiteScriptDiagnostic(
          scriptHash: script.scriptHash,
          status: SiteScriptStatus.unsupported,
          reason: e is UnsupportedScriptException ? e.reason : e.toString(),
          source: script.source,
        ));
      }
    }
  }

  SiteScriptEffects get effects {
    final activeCount = _diagnostics
        .where((d) => d.status == SiteScriptStatus.supported)
        .length;
    final skippedCount = _diagnostics.length - activeCount;
    return SiteScriptEffects(
      _form,
      activeScriptCount: activeCount,
      skippedScriptCount: skippedCount,
      diagnostics: List.unmodifiable(_diagnostics),
    );
  }

  void onFieldChanged(String selector, String newValue) {
    _form.isInitPhase = false;
    _form.scriptAssignedValues.clear();
    final field = _form.fields[selector];
    if (field != null) {
      field.value = newValue;
    }

    final matching = _fieldHandlers
        .where((h) =>
            !_failedScriptIndices.contains(h.scriptIndex) &&
            h.selector == selector &&
            (h.eventName == 'change' || h.eventName == 'keyup'))
        .toList();

    for (final h in matching) {
      final snap = _form.snapshot();
      try {
        final interp = _Interpreter(
          engine: this,
          scriptIndex: h.scriptIndex,
          form: _form,
        );
        final evt = _EventObject();
        interp.callFunction(h.fn, _form.fields[selector], [evt]);
      } catch (e) {
        _form.restore(snap);
        _markScriptFailedRuntime(h.scriptIndex, e);
      }
    }
  }

  SiteScriptSubmitResult validateSubmit(Map<String, String> latestValues) {
    _form.isInitPhase = false;
    for (final entry in latestValues.entries) {
      final f = _form.fields[entry.key];
      if (f != null) {
        f.value = entry.value;
      }
    }

    final blockedMessages = <String>[];
    final seenMsgs = <String>{};
    var blocked = false;

    final seenHandlers = <int, List<_JsCallable>>{};
    for (final h in List<_RegisteredSubmitHandler>.of(_submitHandlers)) {
      if (_failedScriptIndices.contains(h.scriptIndex)) continue;
      final list = seenHandlers.putIfAbsent(h.scriptIndex, () => []);
      if (list.any((existing) => identical(existing, h.fn))) {
        continue;
      }
      list.add(h.fn);

      final snap = _form.snapshot();
      try {
        final interp = _Interpreter(
          engine: this,
          scriptIndex: h.scriptIndex,
          form: _form,
        );
        final evt = _EventObject();
        final ret = interp.callFunction(h.fn, FormJqObject(h.target), [evt]);
        final handlerBlocked = evt.defaultPrevented || ret == false;
        if (handlerBlocked) {
          blocked = true;
          for (final msg in interp.alerts) {
            if (msg.trim().isNotEmpty && seenMsgs.add(msg)) {
              blockedMessages.add(msg);
            }
          }
        }
      } catch (e) {
        _form.restore(snap);
        _markScriptFailedRuntime(h.scriptIndex, e);
      }
    }

    return SiteScriptSubmitResult(
      blocked: blocked,
      messages: blockedMessages,
    );
  }

  void _markScriptFailedRuntime(int scriptIndex, Object error) {
    if (_failedScriptIndices.add(scriptIndex)) {
      _fieldHandlers.removeWhere((h) => h.scriptIndex == scriptIndex);
      _submitHandlers.removeWhere((h) => h.scriptIndex == scriptIndex);
      if (scriptIndex >= 0 && scriptIndex < _diagnostics.length) {
        final old = _diagnostics[scriptIndex];
        _diagnostics[scriptIndex] = SiteScriptDiagnostic(
          scriptHash: old.scriptHash,
          status: SiteScriptStatus.unsupported,
          reason: error is UnsupportedScriptException
              ? error.reason
              : error.toString(),
          source: old.source,
        );
      }
    }
  }

  void _registerOnHandler({
    required int scriptIndex,
    required String targetKey,
    required String eventsRaw,
    required _JsCallable fn,
    List<String> selectors = const [],
  }) {
    final tokens = eventsRaw
        .split(RegExp(r'\s+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    for (final tok in tokens) {
      final dotIdx = tok.indexOf('.');
      final baseEvent = dotIdx >= 0 ? tok.substring(0, dotIdx) : tok;
      final ns = dotIdx >= 0 ? tok.substring(dotIdx + 1) : null;

      if (baseEvent == 'submit') {
        _submitHandlers.add(_RegisteredSubmitHandler(
          scriptIndex: scriptIndex,
          target: targetKey,
          fn: fn,
        ));
      } else if (baseEvent == 'change' || baseEvent == 'keyup') {
        for (final sel in selectors) {
          _fieldHandlers.add(_RegisteredFieldHandler(
            scriptIndex: scriptIndex,
            selector: sel,
            eventName: baseEvent,
            namespace: ns,
            fn: fn,
          ));
        }
      }
    }
  }

  void _removeHandlers({
    required int scriptIndex,
    String? eventsRaw,
    List<String>? selectors,
    bool isFormOrDocument = false,
  }) {
    if (eventsRaw == null || eventsRaw.trim().isEmpty) {
      if (isFormOrDocument) {
        _submitHandlers.removeWhere((h) => h.scriptIndex == scriptIndex);
      } else if (selectors != null) {
        _fieldHandlers.removeWhere(
          (h) => h.scriptIndex == scriptIndex && selectors.contains(h.selector),
        );
      }
      return;
    }

    final tokens = eventsRaw
        .split(RegExp(r'\s+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    for (final tok in tokens) {
      final dotIdx = tok.indexOf('.');
      final baseEvent = dotIdx >= 0 ? tok.substring(0, dotIdx) : tok;
      final ns = dotIdx >= 0 ? tok.substring(dotIdx + 1) : null;

      if (baseEvent == 'submit' && isFormOrDocument) {
        _submitHandlers.removeWhere((h) => h.scriptIndex == scriptIndex);
      } else if (selectors != null) {
        _fieldHandlers.removeWhere((h) {
          if (h.scriptIndex != scriptIndex) return false;
          if (!selectors.contains(h.selector)) return false;
          if (baseEvent.isNotEmpty && h.eventName != baseEvent) return false;
          if (ns != null && h.namespace != ns) return false;
          return true;
        });
      }
    }
  }
}

class _EventObject {
  bool defaultPrevented = false;
  bool propagationStopped = false;

  void preventDefault() {
    defaultPrevented = true;
  }

  void stopPropagation() {
    propagationStopped = true;
  }
}

class _Interpreter {
  final SiteScriptEngine engine;
  final int scriptIndex;
  final VirtualForm form;
  final List<String> alerts = [];

  int _steps = 0;
  int _callDepth = 0;

  _Interpreter({
    required this.engine,
    required this.scriptIndex,
    required this.form,
  });

  void _tick() {
    if (++_steps > SiteScriptEngine.maxSteps) {
      throw const UnsupportedScriptException(
        'Script exceeded execution step limit',
      );
    }
  }

  void runProgram(List<JsStmt> stmts) {
    final globalEnv = _JsEnv();
    _installGlobals(globalEnv);
    _hoistFunctions(stmts, globalEnv);
    for (final s in stmts) {
      _execStmt(s, globalEnv);
    }
  }

  void _installGlobals(_JsEnv env) {
    final dollarFn = _JsNativeFunction((interp, thisArg, args) {
      final arg = args.isEmpty ? null : args.first;
      if (arg is _JsCallable) {
        interp.callFunction(arg, const DocumentJqObject(), []);
        return const DocumentJqObject();
      }
      return resolveJqSelector(arg, interp.form);
    });
    env.define(r'$', dollarFn);
    env.define('jQuery', dollarFn);
    env.define('document', const DocumentJqObject());
    env.define(
      'alert',
      _JsNativeFunction((interp, _, args) {
        if (args.isNotEmpty && args.first is! JsUnknown) {
          interp.alerts.add(_toJsString(args.first));
        }
        return _JsUndefined.instance;
      }),
    );
  }

  void _hoistFunctions(List<JsStmt> stmts, _JsEnv env) {
    for (final s in stmts) {
      if (s is FunctionDeclStmt) {
        env.define(s.name, _JsUserFunction(s.params, s.body, env));
      }
    }
  }

  Object? callFunction(
    _JsCallable fn,
    Object? thisArg,
    List<Object?> args,
  ) {
    if (++_callDepth > SiteScriptEngine.maxCallDepth) {
      throw const UnsupportedScriptException(
        'Script exceeded call stack depth limit',
      );
    }
    try {
      return fn.call(this, thisArg, args);
    } finally {
      _callDepth--;
    }
  }

  void execBlock(BlockStmt block, _JsEnv env) {
    final blockEnv = _JsEnv(env);
    _hoistFunctions(block.statements, blockEnv);
    for (final s in block.statements) {
      _execStmt(s, blockEnv);
    }
  }

  void _execStmt(JsStmt stmt, _JsEnv env) {
    _tick();
    switch (stmt) {
      case EmptyStmt():
        break;
      case BlockStmt():
        execBlock(stmt, env);
      case VarDeclStmt():
        for (final d in stmt.declarators) {
          final val = d.initializer != null
              ? _evalExpr(d.initializer!, env)
              : _JsUndefined.instance;
          env.define(d.name, val);
        }
      case FunctionDeclStmt():
        if (!env.containsLocal(stmt.name)) {
          env.define(
            stmt.name,
            _JsUserFunction(stmt.params, stmt.body, env),
          );
        }
      case ExprStmt():
        _evalExpr(stmt.expr, env);
      case IfStmt():
        final cond = _evalExpr(stmt.condition, env);
        if (cond is JsUnknown) {
          // Unknown DOM conditions must be skipped cleanly (neither branch)
          return;
        }
        if (_isTruthy(cond)) {
          _execStmt(stmt.thenBranch, env);
        } else if (stmt.elseBranch != null) {
          _execStmt(stmt.elseBranch!, env);
        }
      case SwitchStmt():
        final disc = _evalExpr(stmt.discriminant, env);
        if (disc is JsUnknown) return;
        var matched = false;
        var defaultIdx = -1;
        try {
          for (var i = 0; i < stmt.cases.length; i++) {
            final c = stmt.cases[i];
            if (c.test == null) {
              if (!matched && defaultIdx < 0) defaultIdx = i;
              if (matched) {
                for (final s in c.consequent) {
                  _execStmt(s, env);
                }
              }
              continue;
            }
            if (!matched) {
              final testVal = _evalExpr(c.test!, env);
              if (testVal is! JsUnknown && _strictEquals(disc, testVal)) {
                matched = true;
              }
            }
            if (matched) {
              for (final s in c.consequent) {
                _execStmt(s, env);
              }
            }
          }
          if (!matched && defaultIdx >= 0) {
            for (var i = defaultIdx; i < stmt.cases.length; i++) {
              for (final s in stmt.cases[i].consequent) {
                _execStmt(s, env);
              }
            }
          }
        } on _BreakSignal {
          // exit switch
        }
      case ReturnStmt():
        final val = stmt.value != null
            ? _evalExpr(stmt.value!, env)
            : _JsUndefined.instance;
        throw _ReturnSignal(val);
      case BreakStmt():
        throw const _BreakSignal();
      case ContinueStmt():
        throw const _ContinueSignal();
      case WhileStmt():
        try {
          while (true) {
            _tick();
            final cond = _evalExpr(stmt.test, env);
            if (cond is JsUnknown || !_isTruthy(cond)) break;
            try {
              _execStmt(stmt.body, env);
            } on _ContinueSignal {
              continue;
            }
          }
        } on _BreakSignal {
          // exit loop
        }
      case ForStmt():
        final loopEnv = _JsEnv(env);
        if (stmt.init != null) _execStmt(stmt.init!, loopEnv);
        try {
          while (true) {
            _tick();
            if (stmt.test != null) {
              final cond = _evalExpr(stmt.test!, loopEnv);
              if (cond is JsUnknown || !_isTruthy(cond)) break;
            }
            try {
              _execStmt(stmt.body, loopEnv);
            } on _ContinueSignal {
              // continue to update
            }
            if (stmt.update != null) {
              _evalExpr(stmt.update!, loopEnv);
            }
          }
        } on _BreakSignal {
          // exit loop
        }
    }
  }

  Object? _evalExpr(JsExpr expr, _JsEnv env) {
    _tick();
    switch (expr) {
      case LiteralExpr():
        return expr.isUndefined ? _JsUndefined.instance : expr.value;
      case ThisExpr():
        return env.get('this');
      case IdentifierExpr():
        return env.get(expr.name);
      case ArrayExpr():
        return [for (final e in expr.elements) _evalExpr(e, env)];
      case ObjectExpr():
        final map = <String, Object?>{};
        for (final p in expr.properties) {
          map[p.key] = _evalExpr(p.value, env);
        }
        return map;
      case FunctionExpr():
        return _JsUserFunction(expr.params, expr.body, env);
      case UnaryExpr():
        return _evalUnary(expr, env);
      case PostfixUpdateExpr():
        return _evalPostfixUpdate(expr, env);
      case LogicalExpr():
        return _evalLogical(expr, env);
      case BinaryExpr():
        return _evalBinary(expr, env);
      case ConditionalExpr():
        final test = _evalExpr(expr.test, env);
        if (test is JsUnknown) return JsUnknown.instance;
        return _isTruthy(test)
            ? _evalExpr(expr.consequent, env)
            : _evalExpr(expr.alternate, env);
      case AssignExpr():
        return _evalAssign(expr, env);
      case MemberExpr():
        final obj = _evalExpr(expr.object, env);
        return _getProperty(obj, expr.property);
      case ComputedMemberExpr():
        final obj = _evalExpr(expr.object, env);
        final idx = _evalExpr(expr.index, env);
        if (obj is JsUnknown || idx is JsUnknown) return JsUnknown.instance;
        if (obj is Map<String, Object?>) {
          final key = _toJsString(idx);
          return obj.containsKey(key) ? obj[key] : _JsUndefined.instance;
        }
        if (obj is List && idx is num) {
          final i = idx.toInt();
          return (i >= 0 && i < obj.length) ? obj[i] : _JsUndefined.instance;
        }
        return _JsUndefined.instance;
      case CallExpr():
        return _evalCall(expr, env);
    }
  }

  Object? _evalUnary(UnaryExpr expr, _JsEnv env) {
    if (expr.op == JsTokenType.plusPlus || expr.op == JsTokenType.minusMinus) {
      final delta = expr.op == JsTokenType.plusPlus ? 1 : -1;
      if (expr.operand is IdentifierExpr) {
        final name = (expr.operand as IdentifierExpr).name;
        final cur = env.get(name);
        if (cur is num) {
          final next = cur + delta;
          env.assign(name, next);
          return next;
        }
      }
      throw const UnsupportedScriptException('Unsupported update target');
    }

    final val = _evalExpr(expr.operand, env);
    if (val is JsUnknown) return JsUnknown.instance;
    switch (expr.op) {
      case JsTokenType.bang:
        return !_isTruthy(val);
      case JsTokenType.minus:
        final n = _toNum(val);
        return n != null ? -n : JsUnknown.instance;
      case JsTokenType.plus:
        final n = _toNum(val);
        return n ?? JsUnknown.instance;
      default:
        throw UnsupportedScriptException('Unsupported unary op ${expr.op}');
    }
  }

  Object? _evalPostfixUpdate(PostfixUpdateExpr expr, _JsEnv env) {
    final delta = expr.op == JsTokenType.plusPlus ? 1 : -1;
    if (expr.target is IdentifierExpr) {
      final name = (expr.target as IdentifierExpr).name;
      final cur = env.get(name);
      if (cur is num) {
        env.assign(name, cur + delta);
        return cur;
      }
    }
    throw const UnsupportedScriptException('Unsupported postfix target');
  }

  Object? _evalLogical(LogicalExpr expr, _JsEnv env) {
    final left = _evalExpr(expr.left, env);
    if (expr.op == JsTokenType.andAnd) {
      if (left is JsUnknown) return JsUnknown.instance;
      if (!_isTruthy(left)) return left;
      return _evalExpr(expr.right, env);
    } else {
      // ||
      if (left is JsUnknown) return JsUnknown.instance;
      if (_isTruthy(left)) return left;
      return _evalExpr(expr.right, env);
    }
  }

  Object? _evalBinary(BinaryExpr expr, _JsEnv env) {
    if (expr.op == JsTokenType.comma) {
      _evalExpr(expr.left, env);
      return _evalExpr(expr.right, env);
    }

    final left = _evalExpr(expr.left, env);
    final right = _evalExpr(expr.right, env);
    if (left is JsUnknown || right is JsUnknown) {
      return JsUnknown.instance;
    }

    switch (expr.op) {
      case JsTokenType.eqEqEq:
        return _strictEquals(left, right);
      case JsTokenType.notEqEq:
        return !_strictEquals(left, right);
      case JsTokenType.eqEq:
        return _looseEquals(left, right);
      case JsTokenType.notEq:
        return !_looseEquals(left, right);
      case JsTokenType.plus:
        if (left is String || right is String) {
          return '${_toJsString(left)}${_toJsString(right)}';
        }
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null) return ln + rn;
        return '${_toJsString(left)}${_toJsString(right)}';
      case JsTokenType.minus:
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null) return ln - rn;
        return JsUnknown.instance;
      case JsTokenType.star:
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null) return ln * rn;
        return JsUnknown.instance;
      case JsTokenType.slash:
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null && rn != 0) return ln / rn;
        return JsUnknown.instance;
      case JsTokenType.percent:
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null && rn != 0) return ln % rn;
        return JsUnknown.instance;
      case JsTokenType.lt:
      case JsTokenType.ltEq:
      case JsTokenType.gt:
      case JsTokenType.gtEq:
        final ln = _toNum(left);
        final rn = _toNum(right);
        if (ln != null && rn != null) {
          switch (expr.op) {
            case JsTokenType.lt:
              return ln < rn;
            case JsTokenType.ltEq:
              return ln <= rn;
            case JsTokenType.gt:
              return ln > rn;
            case JsTokenType.gtEq:
              return ln >= rn;
            default:
              return false;
          }
        }
        final ls = _toJsString(left);
        final rs = _toJsString(right);
        final cmp = ls.compareTo(rs);
        switch (expr.op) {
          case JsTokenType.lt:
            return cmp < 0;
          case JsTokenType.ltEq:
            return cmp <= 0;
          case JsTokenType.gt:
            return cmp > 0;
          case JsTokenType.gtEq:
            return cmp >= 0;
          default:
            return false;
        }
      default:
        throw UnsupportedScriptException('Unsupported binary op ${expr.op}');
    }
  }

  Object? _evalAssign(AssignExpr expr, _JsEnv env) {
    var val = _evalExpr(expr.value, env);
    if (expr.target is IdentifierExpr) {
      final name = (expr.target as IdentifierExpr).name;
      if (expr.op == JsTokenType.plusEq) {
        final cur = env.get(name);
        if (cur is String || val is String) {
          val = '${_toJsString(cur)}${_toJsString(val)}';
        } else if (cur is num && val is num) {
          val = cur + val;
        }
      } else if (expr.op == JsTokenType.minusEq) {
        final cur = _toNum(env.get(name));
        final vn = _toNum(val);
        if (cur != null && vn != null) val = cur - vn;
      }
      env.assign(name, val);
      return val;
    }

    if (expr.target is MemberExpr) {
      final m = expr.target as MemberExpr;
      final obj = _evalExpr(m.object, env);
      if (obj is Map<String, Object?>) {
        obj[m.property] = val;
        return val;
      }
    }

    if (expr.target is ComputedMemberExpr) {
      final cm = expr.target as ComputedMemberExpr;
      final obj = _evalExpr(cm.object, env);
      final idx = _evalExpr(cm.index, env);
      if (obj is Map<String, Object?> && idx is! JsUnknown) {
        obj[_toJsString(idx)] = val;
        return val;
      }
    }

    throw const UnsupportedScriptException('Unsupported assignment target');
  }

  Object? _evalCall(CallExpr expr, _JsEnv env) {
    final calleeExpr = expr.callee;
    if (calleeExpr is MemberExpr) {
      final receiver = _evalExpr(calleeExpr.object, env);
      final args = [for (final a in expr.args) _evalExpr(a, env)];
      return _callMethod(receiver, calleeExpr.property, args);
    }

    final callee = _evalExpr(calleeExpr, env);
    final args = [for (final a in expr.args) _evalExpr(a, env)];
    if (callee is _JsCallable) {
      return callFunction(callee, _JsUndefined.instance, args);
    }
    throw UnsupportedScriptException(
      'Unsupported function call: $callee',
    );
  }

  Object? _getProperty(Object? obj, String prop) {
    if (obj is JsUnknown) return JsUnknown.instance;
    if (obj is UnknownJqCollection) {
      if (prop == 'length') return JsUnknown.instance;
      return _JsUndefined.instance;
    }
    if (obj is DocumentJqObject || obj is FormJqObject) {
      if (prop == 'length') return 1;
      return _JsUndefined.instance;
    }
    if (obj is VirtualFieldCollection) {
      if (prop == 'length') return obj.fields.length;
      return _JsUndefined.instance;
    }
    if (obj is VirtualOptionCollection) {
      if (prop == 'length') return obj.options.length;
      return _JsUndefined.instance;
    }
    if (obj is String && prop == 'length') return obj.length;
    if (obj is List && prop == 'length') return obj.length;
    if (obj is Map<String, Object?>) {
      return obj.containsKey(prop) ? obj[prop] : _JsUndefined.instance;
    }
    return _JsUndefined.instance;
  }

  Object? _callMethod(Object? receiver, String method, List<Object?> args) {
    if (receiver is JsUnknown) return JsUnknown.instance;

    // $.trim(...)
    if (receiver is _JsNativeFunction && method == 'trim') {
      final v = args.isEmpty ? '' : args.first;
      if (v is JsUnknown) return JsUnknown.instance;
      if (v == null || v is _JsUndefined) return '';
      return _toJsString(v).trim();
    }

    // Event object
    if (receiver is _EventObject) {
      if (method == 'preventDefault') {
        receiver.preventDefault();
        return _JsUndefined.instance;
      }
      if (method == 'stopPropagation') {
        receiver.stopPropagation();
        return _JsUndefined.instance;
      }
      return _JsUndefined.instance;
    }

    // Document jQuery object
    if (receiver is DocumentJqObject) {
      switch (method) {
        case 'ready':
          if (args.isNotEmpty && args.first is _JsCallable) {
            callFunction(args.first as _JsCallable, receiver, []);
          }
          return receiver;
        case 'on':
          final events = args.isNotEmpty ? _toJsString(args[0]) : '';
          _JsCallable? fn;
          for (var i = args.length - 1; i >= 1; i--) {
            if (args[i] is _JsCallable) {
              fn = args[i] as _JsCallable;
              break;
            }
          }
          if (fn != null) {
            engine._registerOnHandler(
              scriptIndex: scriptIndex,
              targetKey: 'document',
              eventsRaw: events,
              fn: fn,
            );
          }
          return receiver;
        case 'off':
          final events = args.isNotEmpty ? _toJsString(args[0]) : null;
          engine._removeHandlers(
            scriptIndex: scriptIndex,
            eventsRaw: events,
            isFormOrDocument: true,
          );
          return receiver;
        case 'ajaxComplete':
          // Handled automatically when Flutter refreshes schema/tracker
          return receiver;
      }
    }

    // Form jQuery object
    if (receiver is FormJqObject) {
      switch (method) {
        case 'hasClass':
          final cls = args.isNotEmpty ? _toJsString(args.first).trim() : '';
          if (cls == 'new_issue') return form.isNewIssue;
          if (cls == 'edit_issue') return !form.isNewIssue;
          return false;
        case 'on':
          final events = args.isNotEmpty ? _toJsString(args[0]) : '';
          _JsCallable? fn;
          for (var i = args.length - 1; i >= 1; i--) {
            if (args[i] is _JsCallable) {
              fn = args[i] as _JsCallable;
              break;
            }
          }
          if (fn != null) {
            engine._registerOnHandler(
              scriptIndex: scriptIndex,
              targetKey: receiver.selector,
              eventsRaw: events,
              fn: fn,
            );
          }
          return receiver;
        case 'off':
          final events = args.isNotEmpty ? _toJsString(args[0]) : null;
          engine._removeHandlers(
            scriptIndex: scriptIndex,
            eventsRaw: events,
            isFormOrDocument: true,
          );
          return receiver;
      }
    }

    // Unknown DOM element collection -> propagate unknown cleanly
    if (receiver is UnknownJqCollection) {
      switch (method) {
        case 'closest':
        case 'find':
        case 'filter':
        case 'children':
        case 'parent':
          return receiver;
        case 'val':
          return JsUnknown.instance;
        case 'on':
        case 'each':
        case 'off':
        case 'css':
        case 'addClass':
        case 'removeClass':
        case 'hide':
        case 'show':
        case 'prop':
        case 'attr':
          return receiver;
      }
    }

    // Known form field collection
    if (receiver is VirtualFieldCollection) {
      switch (method) {
        case 'val':
          if (args.isEmpty) {
            return receiver.fields.isEmpty ? '' : receiver.fields.first.value;
          }
          final rawVal = args.first;
          if (rawVal is JsUnknown) return receiver;
          final strVal = (rawVal == null || rawVal is _JsUndefined)
              ? ''
              : _toJsString(rawVal);
          for (final f in receiver.fields) {
            final prevVal = f.value;
            f.value = strVal;
            form.scriptAssignedValues[f.selector] = strVal;
            if (form.isInitPhase &&
                strVal.isNotEmpty &&
                !f.selector.startsWith('#issue_custom_field_values_')) {
              form.addEffect(f.selector, SiteScriptEffectType.defaultValue);
            } else if (strVal != prevVal || strVal.isNotEmpty) {
              form.addEffect(f.selector, SiteScriptEffectType.autofill);
            }
          }
          return receiver;

        case 'prop':
          final propName = args.isNotEmpty ? _toJsString(args[0]) : '';
          if (args.length == 1) {
            if (receiver.fields.isEmpty) return false;
            if (propName == 'readonly') return receiver.fields.first.readonly;
            if (propName == 'disabled') return receiver.fields.first.disabled;
            return false;
          }
          final b = _isTruthy(args[1]);
          for (final f in receiver.fields) {
            if (propName == 'readonly') {
              f.readonly = b;
              if (b) {
                form.readonlyFields.add(f.selector);
                form.addEffect(f.selector, SiteScriptEffectType.readonly);
              } else {
                form.readonlyFields.remove(f.selector);
              }
            } else if (propName == 'disabled') {
              f.disabled = b;
            }
          }
          return receiver;

        case 'css':
        case 'addClass':
        case 'removeClass':
        case 'attr':
          // Style-only mutations are intentionally benign no-ops.
          return receiver;

        case 'find':
          final sub = args.isNotEmpty ? _toJsString(args.first) : '';
          if (VirtualFieldCollection.matchesAnyOption(sub)) {
            final valFilter =
                VirtualFieldCollection.parseOptionValueFilter(sub);
            final matchedOpts = <VirtualOption>[];
            VirtualField? parent;
            for (final f in receiver.fields) {
              parent ??= f;
              for (final o in f.options) {
                if (valFilter == null || o.value.trim() == valFilter.trim()) {
                  matchedOpts.add(o);
                }
              }
            }
            return VirtualOptionCollection(
              parentField: parent,
              options: matchedOpts,
            );
          }
          return const UnknownJqCollection();

        case 'empty':
          for (final f in receiver.fields) {
            f.options.clear();
            f.optionsReplaced = true;
            form.addEffect(f.selector, SiteScriptEffectType.optionsFiltered);
          }
          return receiver;

        case 'append':
          if (args.isNotEmpty && args.first is VirtualOptionCollection) {
            final col = args.first as VirtualOptionCollection;
            for (final f in receiver.fields) {
              f.options.addAll(col.options);
              f.optionsReplaced = true;
              form.addEffect(f.selector, SiteScriptEffectType.optionsFiltered);
            }
          }
          return receiver;

        case 'on':
          final events = args.isNotEmpty ? _toJsString(args[0]) : '';
          _JsCallable? fn;
          for (var i = args.length - 1; i >= 1; i--) {
            if (args[i] is _JsCallable) {
              fn = args[i] as _JsCallable;
              break;
            }
          }
          if (fn != null) {
            engine._registerOnHandler(
              scriptIndex: scriptIndex,
              targetKey: receiver.selectors.join(','),
              eventsRaw: events,
              fn: fn,
              selectors: receiver.selectors,
            );
          }
          return receiver;

        case 'each':
          if (args.isNotEmpty && args.first is _JsCallable) {
            final cb = args.first as _JsCallable;
            final liveFields = receiver.fields;
            for (var i = 0; i < liveFields.length; i++) {
              final f = liveFields[i];
              final res = callFunction(cb, f, [i, f]);
              if (res == false) break;
            }
          }
          return receiver;

        case 'off':
          final events = args.isNotEmpty ? _toJsString(args[0]) : null;
          engine._removeHandlers(
            scriptIndex: scriptIndex,
            eventsRaw: events,
            selectors: receiver.selectors,
          );
          return receiver;
      }
    }

    // VirtualOptionCollection
    if (receiver is VirtualOptionCollection) {
      switch (method) {
        case 'val':
          return receiver.options.isEmpty ? '' : receiver.options.first.value;
        case 'hide':
          if (receiver.options.isNotEmpty) {
            for (final o in receiver.options) {
              o.hidden = true;
            }
            if (receiver.parentField != null) {
              form.addEffect(
                receiver.parentField!.selector,
                SiteScriptEffectType.optionsFiltered,
              );
            }
          }
          return receiver;
        case 'show':
          if (receiver.options.isNotEmpty) {
            for (final o in receiver.options) {
              o.hidden = false;
            }
            if (receiver.parentField != null) {
              form.addEffect(
                receiver.parentField!.selector,
                SiteScriptEffectType.optionsFiltered,
              );
            }
          }
          return receiver;
        case 'prop':
          final propName = args.isNotEmpty ? _toJsString(args[0]) : '';
          if (args.length == 1) {
            if (receiver.options.isEmpty) return false;
            if (propName == 'disabled') return receiver.options.first.disabled;
            if (propName == 'selected') return receiver.options.first.selected;
            return false;
          }
          final b = _isTruthy(args[1]);
          if (receiver.options.isNotEmpty) {
            for (final o in receiver.options) {
              if (propName == 'disabled') o.disabled = b;
              if (propName == 'selected') o.selected = b;
            }
            if (propName == 'disabled' && receiver.parentField != null) {
              form.addEffect(
                receiver.parentField!.selector,
                SiteScriptEffectType.optionsFiltered,
              );
            }
          }
          return receiver;
        case 'attr':
          if (args.length >= 2) {
            final attrName = _toJsString(args[0]);
            if (attrName == 'selected') {
              final b = _isTruthy(args[1]);
              for (final o in receiver.options) {
                o.selected = b;
              }
            }
          }
          return receiver;
        case 'clone':
          return VirtualOptionCollection(
            parentField: null,
            options: receiver.options.map((o) => o.clone()).toList(),
          );
        case 'each':
          if (args.isNotEmpty && args.first is _JsCallable) {
            final cb = args.first as _JsCallable;
            for (var i = 0; i < receiver.options.length; i++) {
              final opt = receiver.options[i];
              final res = callFunction(cb, opt, [i, opt]);
              if (res == false) break;
            }
          }
          return receiver;
        case 'css':
        case 'addClass':
        case 'removeClass':
          return receiver;
      }
    }

    // String built-ins
    if (receiver is String) {
      switch (method) {
        case 'trim':
          return receiver.trim();
        case 'includes':
          if (args.isEmpty) return false;
          if (args.first is JsUnknown) return JsUnknown.instance;
          return receiver.contains(_toJsString(args.first));
        case 'indexOf':
          if (args.isEmpty) return -1;
          if (args.first is JsUnknown) return JsUnknown.instance;
          final start = args.length > 1 ? (_toNum(args[1])?.toInt() ?? 0) : 0;
          return receiver.indexOf(_toJsString(args.first), start < 0 ? 0 : start);
        case 'startsWith':
          if (args.isEmpty) return false;
          if (args.first is JsUnknown) return JsUnknown.instance;
          return receiver.startsWith(_toJsString(args.first));
        case 'endsWith':
          if (args.isEmpty) return false;
          if (args.first is JsUnknown) return JsUnknown.instance;
          return receiver.endsWith(_toJsString(args.first));
        case 'toLowerCase':
          return receiver.toLowerCase();
        case 'toUpperCase':
          return receiver.toUpperCase();
      }
    }

    // Array built-ins
    if (receiver is List) {
      switch (method) {
        case 'includes':
          if (args.isEmpty) return false;
          final target = args.first;
          if (target is JsUnknown) return JsUnknown.instance;
          return receiver.any((e) => _strictEquals(e, target));
        case 'indexOf':
          if (args.isEmpty) return -1;
          final target = args.first;
          if (target is JsUnknown) return JsUnknown.instance;
          for (var i = 0; i < receiver.length; i++) {
            if (_strictEquals(receiver[i], target)) return i;
          }
          return -1;
        case 'concat':
          final out = List<Object?>.of(receiver);
          for (final a in args) {
            if (a is List) {
              out.addAll(a);
            } else {
              out.add(a);
            }
          }
          return out;
      }
    }

    // Object built-ins
    if (receiver is Map<String, Object?>) {
      if (method == 'hasOwnProperty') {
        final k = args.isNotEmpty ? _toJsString(args.first) : '';
        return receiver.containsKey(k);
      }
    }

    throw UnsupportedScriptException(
      'Unsupported method call ".$method()" on ${receiver.runtimeType}',
    );
  }

  static bool _isTruthy(Object? val) {
    if (val == null || val is _JsUndefined) return false;
    if (val is bool) return val;
    if (val is num) return val != 0 && !val.isNaN;
    if (val is String) return val.isNotEmpty;
    return true;
  }

  static num? _toNum(Object? val) {
    if (val is num) return val;
    if (val is bool) return val ? 1 : 0;
    if (val == null) return 0;
    if (val is String) {
      final t = val.trim();
      if (t.isEmpty) return 0;
      return num.tryParse(t);
    }
    return null;
  }

  static String _toJsString(Object? val) {
    if (val == null) return 'null';
    if (val is _JsUndefined) return 'undefined';
    return val.toString();
  }

  static bool _strictEquals(Object? a, Object? b) {
    if (a is _JsUndefined && b is _JsUndefined) return true;
    if (a is _JsUndefined || b is _JsUndefined) return false;
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a is num && b is num) return a == b;
    return identical(a, b) || a == b;
  }

  static bool _looseEquals(Object? a, Object? b) {
    if (_strictEquals(a, b)) return true;
    if ((a == null || a is _JsUndefined) && (b == null || b is _JsUndefined)) {
      return true;
    }
    if ((a is num && b is String) || (a is String && b is num)) {
      final na = _toNum(a);
      final nb = _toNum(b);
      if (na != null && nb != null) return na == nb;
    }
    if (a is bool || b is bool) {
      final na = _toNum(a);
      final nb = _toNum(b);
      if (na != null && nb != null) return na == nb;
    }
    return false;
  }
}
