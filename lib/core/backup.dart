// النسخ الاحتياطي والاستيراد — Dart خالص + sqflite_common_ffi.
// التصدير عبر VACUUM INTO (يعمل حتى مع قواعد الذاكرة وبلا إغلاق)،
// والاستيراد يتحقق أولاً من أن الملف قاعدة SQLite صالحة فيها جدول items.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database.dart';

/// خدمة تصدير قاعدة البيانات إلى ملف واستيرادها منه.
class BackupService {
  BackupService(this._db);

  final AppDatabase _db;

  /// تصدير نسخة من قاعدة البيانات المفتوحة إلى [destination].
  /// يُستبدل ملف الوجهة إن وُجد. لا حاجة لإغلاق قاعدة البيانات.
  Future<void> exportTo(File destination) async {
    final Database db = _db.db;
    if (await destination.exists()) {
      await destination.delete();
    }
    final String escaped = destination.path.replaceAll("'", "''");
    await db.execute('VACUUM INTO \'$escaped\'');
  }

  /// تصدير نسخة إلى مجلد [dir] باسم
  /// accounting-backup-YYYYMMDD-HHmmss.db، ويُرجع الملف المنشأ.
  Future<File> exportToDirectory(Directory dir) async {
    await dir.create(recursive: true);
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String name = 'accounting-backup-'
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.db';
    final File file = File(p.join(dir.path, name));
    await exportTo(file);
    return file;
  }

  /// استيراد نسخة احتياطية من [source] لتحل محل قاعدة البيانات الحالية.
  /// يتحقق أولاً بأن الملف يفتح كقاعدة SQLite وفيه جدول 'items'، وإلا
  /// يرمي [StateError] ولا يمس قاعدة البيانات الحالية.
  /// ملاحظة: إن كانت قاعدة البيانات الحالية في الذاكرة (':memory:') فلا
  /// ملف ليُستبدل، لذا تُعاد فتحها من ملف النسخة نفسه بعد التحقق.
  Future<void> importFrom(File source) async {
    if (!await source.exists()) {
      throw ArgumentError('Backup file does not exist: ${source.path}');
    }
    final Database check = await databaseFactoryFfi.openDatabase(
      source.path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    try {
      final List<Map<String, Object?>> rows = await check.rawQuery(
        'SELECT name FROM sqlite_master '
        "WHERE type = 'table' AND name = 'items'",
      );
      if (rows.isEmpty) {
        throw StateError(
          'Not a valid accounting backup: table items not found',
        );
      }
    } finally {
      await check.close();
    }
    final String? currentPath = _db.path;
    await _db.close();
    if (currentPath == null || currentPath == ':memory:') {
      await _db.open(path: source.path);
      return;
    }
    final File target = File(currentPath);
    if (await target.exists()) {
      await target.delete();
    }
    await source.copy(currentPath);
    await _db.open(path: currentPath);
  }
}
