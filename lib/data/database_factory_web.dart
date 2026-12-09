import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// Web: SQLite compiled to WebAssembly, stored in the browser's IndexedDB.
/// Needs `web/sqlite3.wasm` and `web/sqflite_sw.js`, created by
/// `dart run sqflite_common_ffi_web:setup`.
DatabaseFactory get platformDatabaseFactory => databaseFactoryFfiWeb;
