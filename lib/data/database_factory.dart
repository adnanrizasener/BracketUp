// Picks the sqflite factory for the current platform at compile time, so the
// web-only package never reaches the Android build.
export 'database_factory_io.dart'
    if (dart.library.js_interop) 'database_factory_web.dart';
