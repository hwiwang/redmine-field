import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;

Future<void> writeFileBytes(String filePath, Uint8List bytes) async {
  final dir = Directory(p.dirname(filePath));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  await File(filePath).writeAsBytes(bytes, flush: true);
}

Future<Uint8List> readFileBytes(String filePath) async {
  return File(filePath).readAsBytes();
}

Future<bool> fileExists(String filePath) async {
  return File(filePath).exists();
}

Future<void> deleteFile(String filePath) async {
  final f = File(filePath);
  if (await f.exists()) {
    await f.delete();
  }
}

Future<Uint8List> readWebUriBytes(String uri) {
  throw UnsupportedError('readWebUriBytes is only supported on Web');
}
