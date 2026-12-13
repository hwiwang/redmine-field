import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Initializes `databaseFactory` for Flutter Web using IndexedDB + SQLite WASM.
Future<void> initPlatformDatabaseFactory() async {
  databaseFactory = databaseFactoryFfiWeb;
}
