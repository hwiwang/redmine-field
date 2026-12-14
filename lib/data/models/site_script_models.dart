enum SiteScriptStatus {
  supported,
  unsupported,
  ignored;

  static SiteScriptStatus fromString(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'supported':
        return SiteScriptStatus.supported;
      case 'ignored':
        return SiteScriptStatus.ignored;
      case 'unsupported':
      default:
        return SiteScriptStatus.unsupported;
    }
  }
}

/// Pure-Dart, 32-bit JS-safe dual FNV-1a hash returning a 16-char hex string.
String computeScriptHash(String source) {
  var h1 = 0x811c9dc5;
  var h2 = 0x9e3779b9;
  final units = source.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    h1 ^= c & 0xff;
    h1 = (h1 * 0x01000193) & 0xffffffff;
    h1 ^= (c >> 8) & 0xff;
    h1 = (h1 * 0x01000193) & 0xffffffff;

    h2 ^= (c + i) & 0xff;
    h2 = (h2 * 0x01000193) & 0xffffffff;
    h2 ^= ((c >> 8) + i) & 0xff;
    h2 = (h2 * 0x01000193) & 0xffffffff;
  }
  final s1 = h1.toRadixString(16).padLeft(8, '0');
  final s2 = h2.toRadixString(16).padLeft(8, '0');
  return '$s1$s2';
}

class SiteScript {
  final String serverId;
  final int projectId;
  final String scriptHash;
  final String source;
  final SiteScriptStatus status;
  final String? reason;
  final String updatedAt;

  const SiteScript({
    required this.serverId,
    required this.projectId,
    required this.scriptHash,
    required this.source,
    required this.status,
    this.reason,
    required this.updatedAt,
  });

  Map<String, dynamic> toDbMap() => {
        'server_id': serverId,
        'project_id': projectId,
        'script_hash': scriptHash,
        'source': source,
        'status': status.name,
        'reason': reason,
        'updated_at': updatedAt,
      };

  factory SiteScript.fromDbMap(Map<String, dynamic> map) {
    return SiteScript(
      serverId: (map['server_id'] as String?) ?? '',
      projectId: (map['project_id'] as num?)?.toInt() ?? 0,
      scriptHash: (map['script_hash'] as String?) ?? '',
      source: (map['source'] as String?) ?? '',
      status: SiteScriptStatus.fromString(map['status'] as String?),
      reason: map['reason'] as String?,
      updatedAt: (map['updated_at'] as String?) ?? '',
    );
  }
}
