import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

/// Shared location for dump / export / restore / import files.
class FileStorageHelper {
  static const String _androidPublicDir = '/storage/emulated/0/Download/MyDB';

  /// Requests legacy storage permission on Android (only effective on
  /// Android 10 and below; newer versions allow app-created files in Download).
  static Future<void> ensureStoragePermission() async {
    if (!Platform.isAndroid) return;
    try {
      final status = await Permission.storage.status;
      if (!status.isGranted) {
        await Permission.storage.request();
      }
    } catch (_) {}
  }

  /// Returns (and creates) the directory used for backup files.
  /// Android: Download/MyDB, Desktop: Downloads/MyDB (fallback: app documents).
  static Future<Directory> getBackupDirectory() async {
    await ensureStoragePermission();

    final candidates = <String>[];
    if (Platform.isAndroid) {
      candidates.add(_androidPublicDir);
      final ext = await getExternalStorageDirectory();
      if (ext != null) candidates.add(p.join(ext.path, 'MyDB'));
    } else {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) candidates.add(p.join(downloads.path, 'MyDB'));
    }
    candidates.add(
      p.join((await getApplicationDocumentsDirectory()).path, 'MyDB'),
    );

    for (final path in candidates) {
      try {
        final dir = Directory(path);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        // Verify the directory is writable.
        final probe = File(p.join(dir.path, '.write_test'));
        await probe.writeAsString('ok', flush: true);
        await probe.delete();
        return dir;
      } catch (_) {
        continue;
      }
    }
    return getApplicationDocumentsDirectory();
  }

  /// Lists files in MyDB backup folder and Downloads folder matching [extensions] (newest first).
  static Future<List<File>> listBackupFiles(List<String> extensions) async {
    final primaryDir = await getBackupDirectory();
    final dirs = <Directory>[primaryDir];

    if (Platform.isAndroid) {
      final dl = Directory('/storage/emulated/0/Download');
      if (dl.path != primaryDir.path) dirs.add(dl);
    } else {
      final dl = await getDownloadsDirectory();
      if (dl != null && dl.path != primaryDir.path) dirs.add(dl);
    }

    final lowerExt = extensions.map((e) => e.toLowerCase()).toList();
    final seen = <String>{};
    final files = <File>[];

    for (final dir in dirs) {
      try {
        if (!await dir.exists()) continue;
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is File &&
              lowerExt.any((e) => entity.path.toLowerCase().endsWith(e)) &&
              seen.add(entity.path)) {
            files.add(entity);
          }
        }
      } catch (_) {}
    }

    files.sort((a, b) {
      try {
        return b.lastModifiedSync().compareTo(a.lastModifiedSync());
      } catch (_) {
        return 0;
      }
    });
    return files;
  }

  static String timestamp() {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }
}
