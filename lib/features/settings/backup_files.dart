import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Saves and opens backup files: a download on web, the system file dialog
/// (Storage Access Framework) on Android. Tests replace it with a fake.
class BackupFiles {
  const BackupFiles();

  /// Returns false when the user cancelled the save dialog.
  Future<bool> save(String fileName, Uint8List bytes) async {
    final saved = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
    );
    // A web download reports no location, so null only means "cancelled"
    // where a dialog was shown.
    return kIsWeb || saved != null;
  }

  /// Returns null when the user cancelled.
  Future<Uint8List?> open() async {
    final file = await FilePicker.pickFile(
      // Android file managers often label .json files as generic binary
      // data, so the filter would hide them there; the content is validated.
      type: kIsWeb ? FileType.custom : FileType.any,
      allowedExtensions: kIsWeb ? const ['json'] : null,
    );
    return file?.readAsBytes();
  }
}
