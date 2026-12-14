import 'js_lexer.dart';

// === AST Nodes ===

sealed class JsStmt {
  const JsStmt();
}

class BlockStmt extends JsStmt {
  final List<JsStmt> statements;
  const BlockStmt(this.statements);
}

class VarDeclarator {
  final String name;
  final JsExpr? initializer;
  const VarDeclarator(this.name, this.initializer);
}

class VarDeclStmt extends JsStmt {
  final List<VarDeclarator> declarators;
  const VarDeclStmt(this.declarators);
}

class FunctionDeclStmt extends JsStmt {
  final String name;
  final List<String> params;
  final BlockStmt body;
  const FunctionDeclStmt(this.name, this.params, this.body);
}

class IfStmt extends JsStmt {
  final JsExpr condition;
  final JsStmt thenBranch;
  final JsStmt? elseBranch;
  const IfStmt(this.condition, this.thenBranch, [this.elseBranch]);
}

class SwitchCase {
  final JsExpr? test; // null => default
  final List<JsStmt> consequent;
  const SwitchCase(this.test, this.consequent);
}

class SwitchStmt extends JsStmt {
  final JsExpr discriminant;
  final List<SwitchCase> cases;
  const SwitchStmt(this.discriminant, this.cases);
}

class ReturnStmt extends JsStmt {
  final JsExpr? value;
  const ReturnStmt([this.value]);
}

class BreakStmt extends JsStmt {
  const BreakStmt();
}

class ContinueStmt extends JsStmt {
  const ContinueStmt();
}

class ForStmt extends JsStmt {
  final JsStmt? init;
  final JsExpr? test;
  final JsExpr? update;
  final JsStmt body;
  const ForStmt(this.init, this.test, this.update, this.body);
}

class WhileStmt extends JsStmt {
  final JsExpr test;
  final JsStmt body;
  const WhileStmt(this.test, this.body);
}

class ExprStmt extends JsStmt {
  final JsExpr expr;
  const ExprStmt(this.expr);
}

class EmptyStmt extends JsStmt {
  const EmptyStmt();
}

sealed class JsExpr {
  const JsExpr();
}

class LiteralExpr extends JsExpr {
  final Object? value;
  final bool isUndefined;
  const LiteralExpr(this.value, {this.isUndefined = false});
}

class ThisExpr extends JsExpr {
  const ThisExpr();
}

class IdentifierExpr extends JsExpr {
  final String name;
  const IdentifierExpr(this.name);
}

class ArrayExpr extends JsExpr {
  final List<JsExpr> elements;
  const ArrayExpr(this.elements);
}

class ObjectProperty {
  final String key;
  final JsExpr value;
  const ObjectProperty(this.key, this.value);
}

class ObjectExpr extends JsExpr {
  final List<ObjectProperty> properties;
  const ObjectExpr(this.properties);
}

class FunctionExpr extends JsExpr {
  final String? name;
  final List<String> params;
  final BlockStmt body;
  const FunctionExpr({this.name, required this.params, required this.body});
}

class UnaryExpr extends JsExpr {
  final JsTokenType op;
  final JsExpr operand;
  const UnaryExpr(this.op, this.operand);
}

class PostfixUpdateExpr extends JsExpr {
  final JsTokenType op;
  final JsExpr target;
  const PostfixUpdateExpr(this.op, this.target);
}

class BinaryExpr extends JsExpr {
  final JsTokenType op;
  final JsExpr left;
  final JsExpr right;
  const BinaryExpr(this.op, this.left, this.right);
}

class LogicalExpr extends JsExpr {
  final JsTokenType op;
  final JsExpr left;
  final JsExpr right;
  const LogicalExpr(this.op, this.left, this.right);
}

class ConditionalExpr extends JsExpr {
  final JsExpr test;
  final JsExpr consequent;
  final JsExpr alternate;
  const ConditionalExpr(this.test, this.consequent, this.alternate);
}

class AssignExpr extends JsExpr {
  final JsTokenType op;
  final JsExpr target;
  final JsExpr value;
  const AssignExpr(this.op, this.target, this.value);
}

class MemberExpr extends JsExpr {
  final JsExpr object;
  final String property;
  const MemberExpr(this.object, this.property);
}

class ComputedMemberExpr extends JsExpr {
  final JsExpr object;
  final JsExpr index;
  const ComputedMemberExpr(this.object, this.index);
}

class CallExpr extends JsExpr {
  final JsExpr callee;
  final List<JsExpr> args;
  const CallExpr(this.callee, this.args);
}

// === Parser ===

class JsParser {
  final List<JsToken> tokens;
  int _pos = 0;

  JsParser(this.tokens);

  static const Set<String> _forbiddenGlobals = {
    'eval',
    'Function',
    'fetch',
    'XMLHttpRequest',
    'window',
    'location',
    'localStorage',
    'sessionStorage',
    'setTimeout',
    'setInterval',
    'ActiveXObject',
    'WebSocket',
    'Worker',
  };

  static const Set<String> _forbiddenMethods = {
    'ajax',
    'get',
    'post',
    'getJSON',
    'load',
    'write',
    'writeln',
    'eval',
  };

  List<JsStmt> parseProgram() {
    final stmts = <JsStmt>[];
    while (!_isAtEnd) {
      stmts.add(_parseStatement());
    }
    validateAstSafety(stmts);
    return stmts;
  }

  JsToken get _current => tokens[_pos];
  bool get _isAtEnd => _current.type == JsTokenType.eof;

  JsToken _peek([int offset = 0]) {
    final idx = _pos + offset;
    if (idx >= tokens.length) return tokens.last;
    return tokens[idx];
  }

  bool _check(JsTokenType type) => !_isAtEnd && _current.type == type;

  bool _match(JsTokenType type) {
    if (_check(type)) {
      _pos++;
      return true;
    }
    return false;
  }

  JsToken _consume(JsTokenType type, String message) {
    if (_check(type)) {
      return tokens[_pos++];
    }
    throw UnsupportedScriptException(
      '$message (got "${_current.lexeme}" at line ${_current.line})',
    );
  }

  void _consumeSemicolon() {
    if (_match(JsTokenType.semicolon)) return;
    if (_isAtEnd || _check(JsTokenType.rBrace) || _current.hadNewlineBefore) {
      return;
    }
    throw UnsupportedScriptException(
      'Expected ";" at line ${_current.line}, got "${_current.lexeme}"',
    );
  }

  JsStmt _parseStatement() {
    if (_match(JsTokenType.semicolon)) return const EmptyStmt();
    if (_check(JsTokenType.lBrace)) return _parseBlock();
    if (_match(JsTokenType.kwVar) ||
        _match(JsTokenType.kwLet) ||
        _match(JsTokenType.kwConst)) {
      return _parseVarDecl();
    }
    if (_match(JsTokenType.kwFunction)) return _parseFunctionDecl();
    if (_match(JsTokenType.kwIf)) return _parseIf();
    if (_match(JsTokenType.kwSwitch)) return _parseSwitch();
    if (_match(JsTokenType.kwReturn)) return _parseReturn();
    if (_match(JsTokenType.kwBreak)) {
      _consumeSemicolon();
      return const BreakStmt();
    }
    if (_match(JsTokenType.kwContinue)) {
      _consumeSemicolon();
      return const ContinueStmt();
    }
    if (_match(JsTokenType.kwFor)) return _parseFor();
    if (_match(JsTokenType.kwWhile)) return _parseWhile();

    final expr = _parseExpression();
    _consumeSemicolon();
    return ExprStmt(expr);
  }

  BlockStmt _parseBlock() {
    _consume(JsTokenType.lBrace, 'Expected "{"');
    final stmts = <JsStmt>[];
    while (!_check(JsTokenType.rBrace) && !_isAtEnd) {
      stmts.add(_parseStatement());
    }
    _consume(JsTokenType.rBrace, 'Expected "}"');
    return BlockStmt(stmts);
  }

  VarDeclStmt _parseVarDecl({bool expectSemi = true}) {
    final decls = <VarDeclarator>[];
    do {
      final idTok = _consume(JsTokenType.identifier, 'Expected variable name');
      JsExpr? init;
      if (_match(JsTokenType.eq)) {
        init = _parseAssignment();
      }
      decls.add(VarDeclarator(idTok.lexeme, init));
    } while (_match(JsTokenType.comma));
    if (expectSemi) _consumeSemicolon();
    return VarDeclStmt(decls);
  }

  FunctionDeclStmt _parseFunctionDecl() {
    final nameTok = _consume(JsTokenType.identifier, 'Expected function name');
    final params = _parseParamList();
    final body = _parseBlock();
    return FunctionDeclStmt(nameTok.lexeme, params, body);
  }

  List<String> _parseParamList() {
    _consume(JsTokenType.lParen, 'Expected "("');
    final params = <String>[];
    if (!_check(JsTokenType.rParen)) {
      do {
        final p = _consume(JsTokenType.identifier, 'Expected parameter name');
        params.add(p.lexeme);
      } while (_match(JsTokenType.comma));
    }
    _consume(JsTokenType.rParen, 'Expected ")"');
    return params;
  }

  IfStmt _parseIf() {
    _consume(JsTokenType.lParen, 'Expected "(" after if');
    final cond = _parseExpression();
    _consume(JsTokenType.rParen, 'Expected ")" after if condition');
    final thenBranch = _parseStatement();
    JsStmt? elseBranch;
    if (_match(JsTokenType.kwElse)) {
      elseBranch = _parseStatement();
    }
    return IfStmt(cond, thenBranch, elseBranch);
  }

  SwitchStmt _parseSwitch() {
    _consume(JsTokenType.lParen, 'Expected "(" after switch');
    final disc = _parseExpression();
    _consume(JsTokenType.rParen, 'Expected ")" after switch expression');
    _consume(JsTokenType.lBrace, 'Expected "{" after switch');
    final cases = <SwitchCase>[];
    while (!_check(JsTokenType.rBrace) && !_isAtEnd) {
      JsExpr? test;
      if (_match(JsTokenType.kwCase)) {
        test = _parseExpression();
        _consume(JsTokenType.colon, 'Expected ":" after case');
      } else if (_match(JsTokenType.kwDefault)) {
        _consume(JsTokenType.colon, 'Expected ":" after default');
        test = null;
      } else {
        throw UnsupportedScriptException(
          'Expected case or default in switch at line ${_current.line}',
        );
      }
      final body = <JsStmt>[];
      while (!_check(JsTokenType.kwCase) &&
          !_check(JsTokenType.kwDefault) &&
          !_check(JsTokenType.rBrace) &&
          !_isAtEnd) {
        body.add(_parseStatement());
      }
      cases.add(SwitchCase(test, body));
    }
    _consume(JsTokenType.rBrace, 'Expected "}" closing switch');
    return SwitchStmt(disc, cases);
  }

  ReturnStmt _parseReturn() {
    if (_check(JsTokenType.semicolon) ||
        _check(JsTokenType.rBrace) ||
        _isAtEnd ||
        _current.hadNewlineBefore) {
      _match(JsTokenType.semicolon);
      return const ReturnStmt();
    }
    final val = _parseExpression();
    _consumeSemicolon();
    return ReturnStmt(val);
  }

  ForStmt _parseFor() {
    _consume(JsTokenType.lParen, 'Expected "(" after for');
    JsStmt? init;
    if (_match(JsTokenType.semicolon)) {
      init = null;
    } else if (_match(JsTokenType.kwVar) ||
        _match(JsTokenType.kwLet) ||
        _match(JsTokenType.kwConst)) {
      init = _parseVarDecl(expectSemi: false);
      _consume(JsTokenType.semicolon, 'Expected ";" in for initializer');
    } else {
      final expr = _parseExpression();
      _consume(JsTokenType.semicolon, 'Expected ";" in for initializer');
      init = ExprStmt(expr);
    }

    JsExpr? test;
    if (!_check(JsTokenType.semicolon)) {
      test = _parseExpression();
    }
    _consume(JsTokenType.semicolon, 'Expected ";" after for condition');

    JsExpr? update;
    if (!_check(JsTokenType.rParen)) {
      update = _parseExpression();
    }
    _consume(JsTokenType.rParen, 'Expected ")" after for clauses');
    final body = _parseStatement();
    return ForStmt(init, test, update, body);
  }

  WhileStmt _parseWhile() {
    _consume(JsTokenType.lParen, 'Expected "(" after while');
    final test = _parseExpression();
    _consume(JsTokenType.rParen, 'Expected ")" after while condition');
    final body = _parseStatement();
    return WhileStmt(test, body);
  }

  // === Expressions ===

  JsExpr _parseExpression() {
    var expr = _parseAssignment();
    while (_match(JsTokenType.comma)) {
      // Comma operator evaluates left then right, returning right.
      final right = _parseAssignment();
      expr = BinaryExpr(JsTokenType.comma, expr, right);
    }
    return expr;
  }

  JsExpr _parseAssignment() {
    final expr = _parseConditional();
    if (_match(JsTokenType.eq) ||
        _match(JsTokenType.plusEq) ||
        _match(JsTokenType.minusEq)) {
      final op = tokens[_pos - 1].type;
      final value = _parseAssignment();
      if (expr is IdentifierExpr ||
          expr is MemberExpr ||
          expr is ComputedMemberExpr) {
        return AssignExpr(op, expr, value);
      }
      throw UnsupportedScriptException(
        'Invalid assignment target at line ${_current.line}',
      );
    }
    return expr;
  }

  JsExpr _parseConditional() {
    final expr = _parseOr();
    if (_match(JsTokenType.question)) {
      final cons = _parseAssignment();
      _consume(JsTokenType.colon, 'Expected ":" in ternary expression');
      final alt = _parseAssignment();
      return ConditionalExpr(expr, cons, alt);
    }
    return expr;
  }

  JsExpr _parseOr() {
    var expr = _parseAnd();
    while (_match(JsTokenType.orOr)) {
      final right = _parseAnd();
      expr = LogicalExpr(JsTokenType.orOr, expr, right);
    }
    return expr;
  }

  JsExpr _parseAnd() {
    var expr = _parseEquality();
    while (_match(JsTokenType.andAnd)) {
      final right = _parseEquality();
      expr = LogicalExpr(JsTokenType.andAnd, expr, right);
    }
    return expr;
  }

  JsExpr _parseEquality() {
    var expr = _parseComparison();
    while (_match(JsTokenType.eqEqEq) ||
        _match(JsTokenType.notEqEq) ||
        _match(JsTokenType.eqEq) ||
        _match(JsTokenType.notEq)) {
      final op = tokens[_pos - 1].type;
      final right = _parseComparison();
      expr = BinaryExpr(op, expr, right);
    }
    return expr;
  }

  JsExpr _parseComparison() {
    var expr = _parseAdditive();
    while (_match(JsTokenType.lt) ||
        _match(JsTokenType.ltEq) ||
        _match(JsTokenType.gt) ||
        _match(JsTokenType.gtEq)) {
      final op = tokens[_pos - 1].type;
      final right = _parseAdditive();
      expr = BinaryExpr(op, expr, right);
    }
    return expr;
  }

  JsExpr _parseAdditive() {
    var expr = _parseMultiplicative();
    while (_match(JsTokenType.plus) || _match(JsTokenType.minus)) {
      final op = tokens[_pos - 1].type;
      final right = _parseMultiplicative();
      expr = BinaryExpr(op, expr, right);
    }
    return expr;
  }

  JsExpr _parseMultiplicative() {
    var expr = _parseUnary();
    while (_match(JsTokenType.star) ||
        _match(JsTokenType.slash) ||
        _match(JsTokenType.percent)) {
      final op = tokens[_pos - 1].type;
      final right = _parseUnary();
      expr = BinaryExpr(op, expr, right);
    }
    return expr;
  }

  JsExpr _parseUnary() {
    if (_match(JsTokenType.bang) ||
        _match(JsTokenType.minus) ||
        _match(JsTokenType.plus) ||
        _match(JsTokenType.plusPlus) ||
        _match(JsTokenType.minusMinus)) {
      final op = tokens[_pos - 1].type;
      final right = _parseUnary();
      return UnaryExpr(op, right);
    }
    return _parsePostfix();
  }

  JsExpr _parsePostfix() {
    var expr = _parsePrimary();
    while (true) {
      if (_match(JsTokenType.lParen)) {
        final args = <JsExpr>[];
        if (!_check(JsTokenType.rParen)) {
          do {
            args.add(_parseAssignment());
          } while (_match(JsTokenType.comma));
        }
        _consume(JsTokenType.rParen, 'Expected ")" after arguments');
        expr = CallExpr(expr, args);
      } else if (_match(JsTokenType.dot)) {
        final prop = _consumePropertyName();
        expr = MemberExpr(expr, prop);
      } else if (_match(JsTokenType.lBracket)) {
        final idx = _parseExpression();
        _consume(JsTokenType.rBracket, 'Expected "]"');
        expr = ComputedMemberExpr(expr, idx);
      } else if (!_current.hadNewlineBefore &&
          (_match(JsTokenType.plusPlus) || _match(JsTokenType.minusMinus))) {
        final op = tokens[_pos - 1].type;
        expr = PostfixUpdateExpr(op, expr);
      } else {
        break;
      }
    }
    return expr;
  }

  String _consumePropertyName() {
    if (_isAtEnd) {
      throw const UnsupportedScriptException('Unexpected end of input after "."');
    }
    final tok = tokens[_pos++];
    if (tok.type == JsTokenType.identifier || tok.lexeme.isNotEmpty) {
      return tok.lexeme;
    }
    throw UnsupportedScriptException(
      'Expected property name at line ${tok.line}',
    );
  }

  JsExpr _parsePrimary() {
    if (_match(JsTokenType.kwTrue)) return const LiteralExpr(true);
    if (_match(JsTokenType.kwFalse)) return const LiteralExpr(false);
    if (_match(JsTokenType.kwNull)) return const LiteralExpr(null);
    if (_match(JsTokenType.kwUndefined)) {
      return const LiteralExpr(null, isUndefined: true);
    }
    if (_match(JsTokenType.kwThis)) return const ThisExpr();
    if (_match(JsTokenType.number)) {
      return LiteralExpr(tokens[_pos - 1].literal);
    }
    if (_match(JsTokenType.string)) {
      return LiteralExpr(tokens[_pos - 1].literal);
    }

    if (_match(JsTokenType.kwFunction)) {
      String? fnName;
      if (_check(JsTokenType.identifier)) {
        fnName = tokens[_pos++].lexeme;
      }
      final params = _parseParamList();
      final body = _parseBlock();
      return FunctionExpr(name: fnName, params: params, body: body);
    }

    if (_match(JsTokenType.lBracket)) {
      final elements = <JsExpr>[];
      while (!_check(JsTokenType.rBracket) && !_isAtEnd) {
        elements.add(_parseAssignment());
        if (!_match(JsTokenType.comma)) break;
      }
      _consume(JsTokenType.rBracket, 'Expected "]"');
      return ArrayExpr(elements);
    }

    if (_match(JsTokenType.lBrace)) {
      final props = <ObjectProperty>[];
      while (!_check(JsTokenType.rBrace) && !_isAtEnd) {
        final keyTok = tokens[_pos++];
        final String key;
        if (keyTok.type == JsTokenType.string ||
            keyTok.type == JsTokenType.number) {
          key = keyTok.literal.toString();
        } else if (keyTok.type == JsTokenType.identifier ||
            keyTok.lexeme.isNotEmpty) {
          key = keyTok.lexeme;
        } else {
          throw UnsupportedScriptException(
            'Invalid object key at line ${keyTok.line}',
          );
        }
        _consume(JsTokenType.colon, 'Expected ":" after object property key');
        final val = _parseAssignment();
        props.add(ObjectProperty(key, val));
        if (!_match(JsTokenType.comma)) break;
      }
      _consume(JsTokenType.rBrace, 'Expected "}"');
      return ObjectExpr(props);
    }

    if (_check(JsTokenType.identifier)) {
      if (_peek(1).type == JsTokenType.arrow) {
        final param = tokens[_pos++].lexeme;
        _pos++; // consume =>
        return _parseArrowBody([param]);
      }
      return IdentifierExpr(tokens[_pos++].lexeme);
    }

    if (_check(JsTokenType.lParen)) {
      final arrowParams = _tryArrowParamList();
      if (arrowParams != null) {
        return _parseArrowBody(arrowParams);
      }
      _pos++; // consume (
      final expr = _parseExpression();
      _consume(JsTokenType.rParen, 'Expected ")"');
      return expr;
    }

    throw UnsupportedScriptException(
      'Unsupported syntax near "${_current.lexeme}" at line ${_current.line}',
    );
  }

  List<String>? _tryArrowParamList() {
    var look = 1;
    final params = <String>[];
    if (_peek(look).type != JsTokenType.rParen) {
      while (true) {
        final p = _peek(look);
        if (p.type != JsTokenType.identifier) return null;
        params.add(p.lexeme);
        look++;
        if (_peek(look).type == JsTokenType.comma) {
          look++;
          continue;
        }
        if (_peek(look).type == JsTokenType.rParen) {
          break;
        }
        return null;
      }
    }
    look++; // past )
    if (_peek(look).type != JsTokenType.arrow) return null;
    _pos += look + 1;
    return params;
  }

  FunctionExpr _parseArrowBody(List<String> params) {
    if (_check(JsTokenType.lBrace)) {
      return FunctionExpr(params: params, body: _parseBlock());
    }
    final expr = _parseAssignment();
    return FunctionExpr(params: params, body: BlockStmt([ReturnStmt(expr)]));
  }

  // === Static AST Whitelist Validation ===

  static void validateAstSafety(List<JsStmt> stmts) {
    for (final s in stmts) {
      _validateStmt(s);
    }
  }

  static void _validateStmt(JsStmt stmt) {
    switch (stmt) {
      case BlockStmt():
        for (final s in stmt.statements) {
          _validateStmt(s);
        }
      case VarDeclStmt():
        for (final d in stmt.declarators) {
          if (_forbiddenGlobals.contains(d.name)) {
            throw UnsupportedScriptException('Forbidden identifier "${d.name}"');
          }
          if (d.initializer != null) _validateExpr(d.initializer!);
        }
      case FunctionDeclStmt():
        if (_forbiddenGlobals.contains(stmt.name)) {
          throw UnsupportedScriptException('Forbidden function "${stmt.name}"');
        }
        _validateStmt(stmt.body);
      case IfStmt():
        _validateExpr(stmt.condition);
        _validateStmt(stmt.thenBranch);
        if (stmt.elseBranch != null) _validateStmt(stmt.elseBranch!);
      case SwitchStmt():
        _validateExpr(stmt.discriminant);
        for (final c in stmt.cases) {
          if (c.test != null) _validateExpr(c.test!);
          for (final s in c.consequent) {
            _validateStmt(s);
          }
        }
      case ReturnStmt():
        if (stmt.value != null) _validateExpr(stmt.value!);
      case BreakStmt():
      case ContinueStmt():
      case EmptyStmt():
        break;
      case ForStmt():
        if (stmt.init != null) _validateStmt(stmt.init!);
        if (stmt.test != null) _validateExpr(stmt.test!);
        if (stmt.update != null) _validateExpr(stmt.update!);
        _validateStmt(stmt.body);
      case WhileStmt():
        _validateExpr(stmt.test);
        _validateStmt(stmt.body);
      case ExprStmt():
        _validateExpr(stmt.expr);
    }
  }

  static void _validateExpr(JsExpr expr) {
    switch (expr) {
      case LiteralExpr():
      case ThisExpr():
        break;
      case IdentifierExpr():
        if (_forbiddenGlobals.contains(expr.name)) {
          throw UnsupportedScriptException(
            'Forbidden global identifier "${expr.name}"',
          );
        }
      case ArrayExpr():
        for (final e in expr.elements) {
          _validateExpr(e);
        }
      case ObjectExpr():
        for (final p in expr.properties) {
          _validateExpr(p.value);
        }
      case FunctionExpr():
        _validateStmt(expr.body);
      case UnaryExpr():
        _validateExpr(expr.operand);
      case PostfixUpdateExpr():
        _validateExpr(expr.target);
      case BinaryExpr():
        _validateExpr(expr.left);
        _validateExpr(expr.right);
      case LogicalExpr():
        _validateExpr(expr.left);
        _validateExpr(expr.right);
      case ConditionalExpr():
        _validateExpr(expr.test);
        _validateExpr(expr.consequent);
        _validateExpr(expr.alternate);
      case AssignExpr():
        _validateExpr(expr.target);
        _validateExpr(expr.value);
      case MemberExpr():
        _validateExpr(expr.object);
      case ComputedMemberExpr():
        _validateExpr(expr.object);
        _validateExpr(expr.index);
      case CallExpr():
        _validateExpr(expr.callee);
        final callee = expr.callee;
        if (callee is MemberExpr &&
            _forbiddenMethods.contains(callee.property)) {
          throw UnsupportedScriptException(
            'Forbidden method call ".${callee.property}()"',
          );
        }
        for (final a in expr.args) {
          _validateExpr(a);
        }
    }
  }
}
