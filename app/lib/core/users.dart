// عمليات المستخدمين والـ PIN — ملف part من accounting_service.dart.
// يُوصَل بالموحِّد عبر: part 'users.dart'; في accounting_service.dart،
// مع إضافة هذين الاستيرادين إلى ملف المكتبة نفسه (لا يجوز وضع
// استيرادات في ملف part):
//   import 'permissions.dart';
//   import 'pin.dart';
// يعتمد على مخطط قاعدة البيانات v2 (users فيها pin_hash وpin_salt،
// وجدول roles مزروع بالأدوار الأربعة) وعلى _audit الذي يستخدم
// actorName (تغيير العامل الأساسي الموازي).

part of 'accounting_service.dart';

/// الأدوار الصالحة — مطابقة لمفاتيح rolePermissions وللبذرة.
const Set<String> _validUserRoles = <String>{
  'admin',
  'accountant',
  'cashier',
  'viewer',
};

/// عمليات المستخدمين (إنشاء، PIN، أدوار، قوائم) على AccountingService.
extension AppUsers on AccountingService {
  /// إنشاء مستخدم جديد برقم PIN، ويُرجع رقمه.
  /// يرمي [ArgumentError] عند اسم فارغ، أو دور غير صالح، أو PIN غير
  /// صالح، أو اسم مستخدم موجود مسبقاً (بلا حساسية لحالة الأحرف).
  Future<int> createUser({
    required String name,
    required String role,
    required String pin,
  }) async {
    final String trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('User name must not be empty');
    }
    if (!_validUserRoles.contains(role)) {
      throw ArgumentError('Invalid role: $role');
    }
    validatePin(pin);
    final int id = await _database.transaction((Transaction txn) async {
      final List<Map<String, Object?>> existing = await txn.query(
        'users',
        columns: <String>['id'],
        where: 'LOWER(name) = ?',
        whereArgs: <Object?>[trimmedName.toLowerCase()],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw ArgumentError('User already exists');
      }
      final String salt = generateSalt();
      final int userId = await txn.insert('users', <String, Object?>{
        'name': trimmedName,
        'role': role,
        'pin_hash': hashPin(pin, salt),
        'pin_salt': salt,
      });
      await _audit(txn, 'create', 'user', userId, trimmedName);
      return userId;
    });
    return id;
  }

  /// التحقق من PIN مستخدم. يُرجع [AppUser] عند PIN صحيح، وnull عند
  /// PIN خاطئ أو مستخدم غير موجود أو مستخدم بلا PIN.
  /// قراءة فقط (بلا سطر تدقيق على المحاولات الفاشلة) وبلا رمي عند
  /// PIN خاطئ.
  Future<AppUser?> verifyUserPin({
    required int userId,
    required String pin,
  }) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'users',
      columns: <String>['id', 'name', 'role', 'pin_hash', 'pin_salt'],
      where: 'id = ?',
      whereArgs: <Object?>[userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final Map<String, Object?> row = rows.first;
    final String? storedHash = row['pin_hash'] as String?;
    final String? storedSalt = row['pin_salt'] as String?;
    if (storedHash == null || storedSalt == null) {
      return null;
    }
    if (!verifyPin(pin, storedSalt, storedHash)) {
      return null;
    }
    return AppUser(
      id: row['id'] as int,
      name: row['name'] as String,
      role: row['role'] as String,
    );
  }

  /// تعيين (أو تغيير) PIN مستخدم. يرمي [ArgumentError] عند PIN غير
  /// صالح أو مستخدم غير موجود.
  Future<void> setUserPin(int userId, String pin) async {
    validatePin(pin);
    await _database.transaction((Transaction txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        'users',
        columns: <String>['id'],
        where: 'id = ?',
        whereArgs: <Object?>[userId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw ArgumentError('User not found: $userId');
      }
      final String salt = generateSalt();
      await txn.update(
        'users',
        <String, Object?>{
          'pin_hash': hashPin(pin, salt),
          'pin_salt': salt,
        },
        where: 'id = ?',
        whereArgs: <Object?>[userId],
      );
      await _audit(txn, 'update', 'user', userId, 'pin changed');
    });
  }

  /// قائمة المستخدمين مرتبة بالاسم: {id, name, role} فقط.
  /// لا تُرجع pin_hash أو pin_salt أبداً.
  Future<List<Map<String, Object?>>> listUsers() async {
    final List<Map<String, Object?>> rows = await _database.query(
      'users',
      columns: <String>['id', 'name', 'role'],
      orderBy: 'name ASC',
    );
    return rows
        .map(
          (Map<String, Object?> row) => <String, Object?>{
            'id': row['id'],
            'name': row['name'],
            'role': row['role'],
          },
        )
        .toList();
  }

  /// مستخدم واحد بالرقم، أو null إن لم يوجد.
  Future<AppUser?> getUser(int userId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'users',
      columns: <String>['id', 'name', 'role'],
      where: 'id = ?',
      whereArgs: <Object?>[userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    final Map<String, Object?> row = rows.first;
    return AppUser(
      id: row['id'] as int,
      name: row['name'] as String,
      role: row['role'] as String,
    );
  }

  /// تغيير دور مستخدم. يرمي [ArgumentError] عند دور غير صالح أو
  /// مستخدم غير موجود، و[StateError] برسالة
  /// 'Cannot demote the last admin' عند محاولة تنزيل آخر مدير
  /// إلى دور غير مدير.
  Future<void> updateUserRole(int userId, String role) async {
    if (!_validUserRoles.contains(role)) {
      throw ArgumentError('Invalid role: $role');
    }
    await _database.transaction((Transaction txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        'users',
        columns: <String>['id', 'role'],
        where: 'id = ?',
        whereArgs: <Object?>[userId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw ArgumentError('User not found: $userId');
      }
      final String currentRole = rows.first['role'] as String;
      if (currentRole == 'admin' && role != 'admin') {
        final List<Map<String, Object?>> admins =
            await txn.rawQuery(
          'SELECT COUNT(*) AS c FROM users WHERE role = ?',
          <Object?>['admin'],
        );
        final int adminCount = (admins.first['c'] as num).toInt();
        if (adminCount <= 1) {
          throw StateError('Cannot demote the last admin');
        }
      }
      await txn.update(
        'users',
        <String, Object?>{'role': role},
        where: 'id = ?',
        whereArgs: <Object?>[userId],
      );
      await _audit(
        txn,
        'update',
        'user',
        userId,
        'role $currentRole -> $role',
      );
    });
  }

  /// هل يوجد أي مستخدم لديه PIN مضبوط؟
  Future<bool> anyUserHasPin() async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT EXISTS(SELECT 1 FROM users WHERE pin_hash IS NOT NULL) '
      'AS v',
    );
    return (rows.first['v'] as num).toInt() == 1;
  }

  /// قائمة الأدوار من جدول roles مرتبة بالرقم: {id, name, permissions}.
  Future<List<Map<String, Object?>>> listRoles() async {
    return _database.query(
      'roles',
      columns: <String>['id', 'name', 'permissions'],
      orderBy: 'id ASC',
    );
  }
}
