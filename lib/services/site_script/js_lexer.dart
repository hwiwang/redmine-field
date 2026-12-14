class UnsupportedScriptException implements Exception {
  final String reason;
  const UnsupportedScriptException(this.reason);

  @override
  String toString() => 'UnsupportedScriptException: $reason';
}

enum JsTokenType {
  // Literals & identifiers
  identifier,
  number,
  string,

  // Keywords
  kwVar,
  kwLet,
  kwConst,
  kwFunction,
  kwReturn,
  kwIf,
  kwElse,
  kwSwitch,
  kwCase,
  kwDefault,
  kwBreak,
  kwContinue,
  kwTrue,
  kwFalse,
  kwNull,
  kwUndefined,
  kwThis,
  kwFor,
  kwWhile,

  // Operators & punctuation
  eqEqEq, // ===
  notEqEq, // !==
  eqEq, // ==
  notEq, // !=
  ltEq, // <=
  gtEq, // >=
  andAnd, // &&
  orOr, // ||
  arrow, // =>
  plusPlus, // ++
  minusMinus, // --
  plusEq, // +=
  minusEq, // -=
  eq, // =
  lt, // <
  gt, // >
  plus, // +
  minus, // -
  star, // *
  slash, // /
  percent, // %
  bang, // !
  question, // ?
  colon, // :
  semicolon, // ;
  comma, // ,
  dot, // .
  lParen, // (
  rParen, // )
  lBrace, // {
  rBrace, // }
  lBracket, // [
  rBracket, // ]

  eof,
}

class JsToken {
  final JsTokenType type;
  final String lexeme;
  final Object? literal;
  final int line;
  final bool hadNewlineBefore;

  const JsToken({
    required this.type,
    required this.lexeme,
    this.literal,
    required this.line,
    this.hadNewlineBefore = false,
  });

  @override
  String toString() => 'JsToken($type, "$lexeme", line $line)';
}

class JsLexer {
  final String source;
  int _pos = 0;
  int _line = 1;
  bool _pendingNewline = false;

  JsLexer(this.source);

  static const Map<String, JsTokenType> _keywords = {
    'var': JsTokenType.kwVar,
    'let': JsTokenType.kwLet,
    'const': JsTokenType.kwConst,
    'function': JsTokenType.kwFunction,
    'return': JsTokenType.kwReturn,
    'if': JsTokenType.kwIf,
    'else': JsTokenType.kwElse,
    'switch': JsTokenType.kwSwitch,
    'case': JsTokenType.kwCase,
    'default': JsTokenType.kwDefault,
    'break': JsTokenType.kwBreak,
    'continue': JsTokenType.kwContinue,
    'true': JsTokenType.kwTrue,
    'false': JsTokenType.kwFalse,
    'null': JsTokenType.kwNull,
    'undefined': JsTokenType.kwUndefined,
    'this': JsTokenType.kwThis,
    'for': JsTokenType.kwFor,
    'while': JsTokenType.kwWhile,
  };

  static const Set<String> _rejectedKeywords = {
    'new',
    'class',
    'import',
    'export',
    'with',
    'try',
    'catch',
    'finally',
    'throw',
    'async',
    'await',
    'yield',
    'delete',
    'in',
    'instanceof',
    'do',
    'debugger',
  };

  List<JsToken> tokenize() {
    final tokens = <JsToken>[];
    while (!_isAtEnd) {
      _skipWhitespaceAndComments();
      if (_isAtEnd) break;

      final newlineBefore = _pendingNewline;
      _pendingNewline = false;
      final startLine = _line;
      final ch = source.codeUnitAt(_pos);

      // Template literals rejected explicitly
      if (ch == 0x60 /* ` */) {
        throw const UnsupportedScriptException(
          'Template literals are not supported',
        );
      }

      // Strings
      if (ch == 0x22 /* " */ || ch == 0x27 /* ' */) {
        final str = _readString(ch);
        tokens.add(JsToken(
          type: JsTokenType.string,
          lexeme: str,
          literal: str,
          line: startLine,
          hadNewlineBefore: newlineBefore,
        ));
        continue;
      }

      // Numbers
      if (_isDigit(ch)) {
        tokens.add(_readNumber(startLine, newlineBefore));
        continue;
      }

      // Identifiers / Keywords
      if (_isIdentStart(ch)) {
        tokens.add(_readIdentifier(startLine, newlineBefore));
        continue;
      }

      // Operators and punctuation
      tokens.add(_readOperatorOrPunct(startLine, newlineBefore));
    }

    tokens.add(JsToken(
      type: JsTokenType.eof,
      lexeme: '',
      line: _line,
      hadNewlineBefore: _pendingNewline,
    ));
    return tokens;
  }

  bool get _isAtEnd => _pos >= source.length;

  int _peek([int offset = 0]) {
    final idx = _pos + offset;
    if (idx >= source.length) return -1;
    return source.codeUnitAt(idx);
  }

  void _skipWhitespaceAndComments() {
    while (!_isAtEnd) {
      final ch = _peek();
      if (ch == 0x20 /* ' ' */ || ch == 0x09 /* \t */ || ch == 0x0d /* \r */) {
        _pos++;
        continue;
      }
      if (ch == 0x0a /* \n */) {
        _pos++;
        _line++;
        _pendingNewline = true;
        continue;
      }
      // Line comment //
      if (ch == 0x2f /* / */ && _peek(1) == 0x2f) {
        _pos += 2;
        while (!_isAtEnd && _peek() != 0x0a) {
          _pos++;
        }
        continue;
      }
      // Block comment /* ... */
      if (ch == 0x2f /* / */ && _peek(1) == 0x2a) {
        _pos += 2;
        var closed = false;
        while (!_isAtEnd) {
          final c = _peek();
          if (c == 0x2a && _peek(1) == 0x2f) {
            _pos += 2;
            closed = true;
            break;
          }
          if (c == 0x0a) {
            _line++;
            _pendingNewline = true;
          }
          _pos++;
        }
        if (!closed) {
          throw UnsupportedScriptException(
            'Unterminated block comment at line $_line',
          );
        }
        continue;
      }
      break;
    }
  }

  String _readString(int quote) {
    _pos++; // consume opening quote
    final buf = StringBuffer();
    while (!_isAtEnd) {
      final ch = source.codeUnitAt(_pos++);
      if (ch == quote) {
        return buf.toString();
      }
      if (ch == 0x0a || ch == 0x0d) {
        throw UnsupportedScriptException(
          'Unterminated string literal at line $_line',
        );
      }
      if (ch == 0x5c /* \ */) {
        if (_isAtEnd) {
          throw UnsupportedScriptException(
            'Unterminated escape sequence at line $_line',
          );
        }
        final esc = source.codeUnitAt(_pos++);
        switch (esc) {
          case 0x6e: // n
            buf.writeCharCode(0x0a);
            break;
          case 0x72: // r
            buf.writeCharCode(0x0d);
            break;
          case 0x74: // t
            buf.writeCharCode(0x09);
            break;
          case 0x5c: // \
            buf.writeCharCode(0x5c);
            break;
          case 0x27: // '
            buf.writeCharCode(0x27);
            break;
          case 0x22: // "
            buf.writeCharCode(0x22);
            break;
          case 0x75: // uXXXX
            if (_pos + 4 <= source.length) {
              final hex = source.substring(_pos, _pos + 4);
              final code = int.tryParse(hex, radix: 16);
              if (code != null) {
                buf.writeCharCode(code);
                _pos += 4;
                break;
              }
            }
            throw UnsupportedScriptException(
              'Invalid unicode escape at line $_line',
            );
          case 0x0d:
            if (_peek() == 0x0a) _pos++;
            _line++;
            break;
          case 0x0a:
            _line++;
            break;
          default:
            buf.writeCharCode(esc);
        }
      } else {
        buf.writeCharCode(ch);
      }
    }
    throw UnsupportedScriptException(
      'Unterminated string literal at line $_line',
    );
  }

  JsToken _readNumber(int startLine, bool newlineBefore) {
    final start = _pos;
    while (!_isAtEnd && _isDigit(_peek())) {
      _pos++;
    }
    var isDouble = false;
    if (_peek() == 0x2e /* . */ && _isDigit(_peek(1))) {
      isDouble = true;
      _pos++;
      while (!_isAtEnd && _isDigit(_peek())) {
        _pos++;
      }
    }
    final lexeme = source.substring(start, _pos);
    final num val = isDouble ? double.parse(lexeme) : int.parse(lexeme);
    return JsToken(
      type: JsTokenType.number,
      lexeme: lexeme,
      literal: val,
      line: startLine,
      hadNewlineBefore: newlineBefore,
    );
  }

  JsToken _readIdentifier(int startLine, bool newlineBefore) {
    final start = _pos;
    _pos++;
    while (!_isAtEnd && _isIdentPart(_peek())) {
      _pos++;
    }
    final lexeme = source.substring(start, _pos);
    if (_rejectedKeywords.contains(lexeme)) {
      throw UnsupportedScriptException(
        'Unsupported keyword "$lexeme" at line $startLine',
      );
    }
    final kw = _keywords[lexeme];
    if (kw != null) {
      Object? lit;
      if (kw == JsTokenType.kwTrue) lit = true;
      if (kw == JsTokenType.kwFalse) lit = false;
      return JsToken(
        type: kw,
        lexeme: lexeme,
        literal: lit,
        line: startLine,
        hadNewlineBefore: newlineBefore,
      );
    }
    return JsToken(
      type: JsTokenType.identifier,
      lexeme: lexeme,
      line: startLine,
      hadNewlineBefore: newlineBefore,
    );
  }

  JsToken _readOperatorOrPunct(int startLine, bool newlineBefore) {
    final ch = source.codeUnitAt(_pos);
    final c2 = _peek(1);
    final c3 = _peek(2);

    JsToken make(JsTokenType type, int len) {
      final lex = source.substring(_pos, _pos + len);
      _pos += len;
      return JsToken(
        type: type,
        lexeme: lex,
        line: startLine,
        hadNewlineBefore: newlineBefore,
      );
    }

    // 3-char ops
    if (ch == 0x3d && c2 == 0x3d && c3 == 0x3d) return make(JsTokenType.eqEqEq, 3);
    if (ch == 0x21 && c2 == 0x3d && c3 == 0x3d) return make(JsTokenType.notEqEq, 3);

    // 2-char ops
    if (ch == 0x3d && c2 == 0x3d) return make(JsTokenType.eqEq, 2);
    if (ch == 0x21 && c2 == 0x3d) return make(JsTokenType.notEq, 2);
    if (ch == 0x3c && c2 == 0x3d) return make(JsTokenType.ltEq, 2);
    if (ch == 0x3e && c2 == 0x3d) return make(JsTokenType.gtEq, 2);
    if (ch == 0x26 && c2 == 0x26) return make(JsTokenType.andAnd, 2);
    if (ch == 0x7c && c2 == 0x7c) return make(JsTokenType.orOr, 2);
    if (ch == 0x3d && c2 == 0x3e) return make(JsTokenType.arrow, 2);
    if (ch == 0x2b && c2 == 0x2b) return make(JsTokenType.plusPlus, 2);
    if (ch == 0x2d && c2 == 0x2d) return make(JsTokenType.minusMinus, 2);
    if (ch == 0x2b && c2 == 0x3d) return make(JsTokenType.plusEq, 2);
    if (ch == 0x2d && c2 == 0x3d) return make(JsTokenType.minusEq, 2);

    // 1-char ops / punctuation
    switch (ch) {
      case 0x3d:
        return make(JsTokenType.eq, 1);
      case 0x3c:
        return make(JsTokenType.lt, 1);
      case 0x3e:
        return make(JsTokenType.gt, 1);
      case 0x2b:
        return make(JsTokenType.plus, 1);
      case 0x2d:
        return make(JsTokenType.minus, 1);
      case 0x2a:
        return make(JsTokenType.star, 1);
      case 0x2f:
        return make(JsTokenType.slash, 1);
      case 0x25:
        return make(JsTokenType.percent, 1);
      case 0x21:
        return make(JsTokenType.bang, 1);
      case 0x3f:
        return make(JsTokenType.question, 1);
      case 0x3a:
        return make(JsTokenType.colon, 1);
      case 0x3b:
        return make(JsTokenType.semicolon, 1);
      case 0x2c:
        return make(JsTokenType.comma, 1);
      case 0x2e:
        return make(JsTokenType.dot, 1);
      case 0x28:
        return make(JsTokenType.lParen, 1);
      case 0x29:
        return make(JsTokenType.rParen, 1);
      case 0x7b:
        return make(JsTokenType.lBrace, 1);
      case 0x7d:
        return make(JsTokenType.rBrace, 1);
      case 0x5b:
        return make(JsTokenType.lBracket, 1);
      case 0x5d:
        return make(JsTokenType.rBracket, 1);
      default:
        final charStr = String.fromCharCode(ch);
        throw UnsupportedScriptException(
          'Unsupported character "$charStr" at line $startLine',
        );
    }
  }

  static bool _isDigit(int ch) => ch >= 0x30 && ch <= 0x39;

  static bool _isIdentStart(int ch) =>
      (ch >= 0x41 && ch <= 0x5a) || // A-Z
      (ch >= 0x61 && ch <= 0x7a) || // a-z
      ch == 0x5f || // _
      ch == 0x24; // $

  static bool _isIdentPart(int ch) => _isIdentStart(ch) || _isDigit(ch);
}
