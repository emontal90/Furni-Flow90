import 'package:sqflite/sqflite.dart';
import 'app_events.dart';
import 'db_helper.dart';

/// مساعد إدارة أسماء المنجدين، اكتشاف المسجلين سابقاً، ودمج الأسماء وتحديث الأرصدة
class UpholstererHelper {
  static Future<void> _ensureTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS upholsterers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        phone TEXT,
        created_at TEXT NOT NULL
      )
    ''');
  }

  /// اكتشاف جميع أسماء المنجدين المسجلين سابقاً في الحركات والدفعات وإدراجهم في جدول upholsterers
  static Future<void> syncFromExistingData([Database? existingDb]) async {
    final db = existingDb ?? await DBHelper.instance.database;
    await _ensureTable(db);

    final existingRows = await db.query('upholsterers', columns: ['name']);
    final Set<String> known = existingRows
        .map((r) => (r['name'] ?? '').toString().trim())
        .where((n) => n.isNotEmpty)
        .toSet();

    final Set<String> discovered = {};
    final batchRows = await db.rawQuery(
      "SELECT DISTINCT TRIM(upholsterer_name) AS name FROM upholsterer_batches WHERE TRIM(upholsterer_name) != ''",
    );
    for (final r in batchRows) {
      final n = (r['name'] ?? '').toString().trim();
      if (n.isNotEmpty) discovered.add(n);
    }

    try {
      final txRows = await db.rawQuery(
        "SELECT DISTINCT TRIM(upholsterer_name) AS name FROM upholsterer_transactions WHERE TRIM(upholsterer_name) != ''",
      );
      for (final r in txRows) {
        final n = (r['name'] ?? '').toString().trim();
        if (n.isNotEmpty) discovered.add(n);
      }
    } catch (_) {}

    final nowIso = DateTime.now().toIso8601String();
    for (final name in discovered) {
      if (!known.contains(name)) {
        await db.insert(
          'upholsterers',
          {'name': name, 'phone': '', 'created_at': nowIso},
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        known.add(name);
      }
    }
  }

  static Future<List<Map<String, dynamic>>> listUpholsterers() async {
    final db = await DBHelper.instance.database;
    await syncFromExistingData(db);
    return await db.query('upholsterers', orderBy: 'name ASC');
  }

  static Future<void> addUpholsterer({
    required String name,
    String phone = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('يرجى كتابة اسم المنجد');
    }
    final db = await DBHelper.instance.database;
    await _ensureTable(db);

    final dup = await db.query(
      'upholsterers',
      where: 'LOWER(TRIM(name)) = LOWER(?)',
      whereArgs: [cleanName],
    );
    if (dup.isNotEmpty) {
      throw StateError('اسم المنجد "$cleanName" مسجل بالفعل');
    }

    await db.insert('upholsterers', {
      'name': cleanName,
      'phone': phone.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
    AppEvents.instance.notifyAll();
  }

  static Future<void> updateUpholsterer({
    required int id,
    required String oldName,
    required String newName,
    String phone = '',
  }) async {
    final cleanOld = oldName.trim();
    final cleanNew = newName.trim();
    if (cleanNew.isEmpty) {
      throw ArgumentError('يرجى كتابة اسم المنجد');
    }
    final db = await DBHelper.instance.database;
    await _ensureTable(db);

    final dup = await db.query(
      'upholsterers',
      where: 'LOWER(TRIM(name)) = LOWER(?) AND id != ?',
      whereArgs: [cleanNew, id],
    );
    if (dup.isNotEmpty) {
      throw StateError('يوجد منجد آخر مسجل بنفس الاسم "$cleanNew" (يمكنك دمجهما بدلاً من ذلك)');
    }

    await db.transaction((txn) async {
      await txn.update(
        'upholsterers',
        {'name': cleanNew, 'phone': phone.trim()},
        where: 'id = ?',
        whereArgs: [id],
      );

      if (cleanOld.isNotEmpty && cleanOld != cleanNew) {
        await txn.rawUpdate(
          'UPDATE upholsterer_batches SET upholsterer_name = ? WHERE TRIM(upholsterer_name) = ?',
          [cleanNew, cleanOld],
        );
        await txn.rawUpdate(
          'UPDATE upholsterer_transactions SET upholsterer_name = ? WHERE TRIM(upholsterer_name) = ?',
          [cleanNew, cleanOld],
        );
      }
    });

    AppEvents.instance.notifyAll();
  }

  /// دمج اسمين من المنجدين تحت اسم واحد وتحويل جميع الأرصدة والفواتير وقوائم التسليم والاستلام
  static Future<void> mergeUpholsterers({
    required String firstName,
    required String secondName,
    required String targetName,
    String? targetPhone,
  }) async {
    final cleanFirst = firstName.trim();
    final cleanSecond = secondName.trim();
    final cleanTarget = targetName.trim();

    if (cleanFirst.isEmpty || cleanSecond.isEmpty || cleanTarget.isEmpty) {
      throw ArgumentError('يرجى تحديد المنجدين والاسم الجديد الموحّد');
    }
    if (cleanFirst == cleanSecond) {
      throw ArgumentError('يرجى اختيار اسمين مختلفين للدمج');
    }

    final db = await DBHelper.instance.database;
    await _ensureTable(db);

    await db.transaction((txn) async {
      // 1. تحويل جميع السجلات والدفعات والأرصدة والفواتير تحت الاسم الجديد
      await txn.rawUpdate(
        'UPDATE upholsterer_batches SET upholsterer_name = ? WHERE TRIM(upholsterer_name) IN (?, ?)',
        [cleanTarget, cleanFirst, cleanSecond],
      );
      await txn.rawUpdate(
        'UPDATE upholsterer_transactions SET upholsterer_name = ? WHERE TRIM(upholsterer_name) IN (?, ?)',
        [cleanTarget, cleanFirst, cleanSecond],
      );

      // 2. حفظ رقم الهاتف إن وجد وتحديث جدول upholsterers
      final oldRows = await txn.query(
        'upholsterers',
        where: 'TRIM(name) IN (?, ?, ?)',
        whereArgs: [cleanFirst, cleanSecond, cleanTarget],
      );

      String resolvedPhone = (targetPhone ?? '').trim();
      if (resolvedPhone.isEmpty) {
        for (final r in oldRows) {
          final p = (r['phone'] ?? '').toString().trim();
          if (p.isNotEmpty) {
            resolvedPhone = p;
            break;
          }
        }
      }

      await txn.delete(
        'upholsterers',
        where: 'TRIM(name) IN (?, ?, ?)',
        whereArgs: [cleanFirst, cleanSecond, cleanTarget],
      );

      await txn.insert('upholsterers', {
        'name': cleanTarget,
        'phone': resolvedPhone,
        'created_at': DateTime.now().toIso8601String(),
      });
    });

    AppEvents.instance.notifyAll();
  }
}
