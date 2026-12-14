class SiteScriptExtractor {
  static const int maxScriptBytes = 200 * 1024;

  static const Set<String> _allowedTypes = {
    '',
    'text/javascript',
    'application/javascript',
    'application/x-javascript',
    'text/ecmascript',
    'application/ecmascript',
  };

  static final RegExp _scriptTagRe = RegExp(
    r'<script\b([^>]*)>([\s\S]*?)</script>',
    caseSensitive: false,
  );

  static final RegExp _srcAttrRe = RegExp(
    r'''(?:^|\s)src\s*=''',
    caseSensitive: false,
  );

  static final RegExp _typeAttrRe = RegExp(
    r'''(?:^|\s)type\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  );

  static final RegExp _issueFormRefRe = RegExp(
    r'#issue_|#issue-form|issue_custom_field_values_|new_issue|issue\[custom_field_values\]',
  );

  static final RegExp _actionableOpRe = RegExp(
    r'\.(?:hide|show|val|prop|attr|empty|append)\s*\(|alert\s*\(|preventDefault\s*\(|\.(?:on|off)\s*\(\s*["\x27](?:submit|change|keyup)|\bswitch\s*\(|\breadonly\b',
  );

  static List<String> extractInlineScripts(String html) {
    if (html.isEmpty) return const [];
    final results = <String>[];
    final seen = <String>{};

    for (final match in _scriptTagRe.allMatches(html)) {
      final attrs = match.group(1) ?? '';
      if (_srcAttrRe.hasMatch(attrs)) continue;

      final typeMatch = _typeAttrRe.firstMatch(attrs);
      final rawType = (typeMatch?.group(1) ??
              typeMatch?.group(2) ??
              typeMatch?.group(3) ??
              '')
          .trim()
          .toLowerCase()
          .split(';')
          .first
          .trim();
      if (!_allowedTypes.contains(rawType)) continue;

      var body = (match.group(2) ?? '').trim();
      if (body.isEmpty) continue;

      if (body.startsWith('<![CDATA[')) {
        body = body.substring('<![CDATA['.length).trim();
        if (body.endsWith(']]>')) {
          body = body.substring(0, body.length - 3).trim();
        }
      }

      if (body.isEmpty) continue;
      if (!_issueFormRefRe.hasMatch(body)) continue;
      if (!_actionableOpRe.hasMatch(body)) continue;

      if (seen.add(body)) {
        results.add(body);
      }
    }

    return results;
  }
}
