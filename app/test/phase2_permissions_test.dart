// اختبارات المرحلة 2 — الصلاحيات + PIN + عمليات المستخدمين.
// تعتمد على مخطط قاعدة البيانات v2 (users فيها pin_hash وpin_salt،
// وجدول roles مزروع بالأدوار الأربعة) وعلى توصيل users.dart كـ part
// في accounting_service.dart وعلى setActor() من العامل الأساسي.
// كل اختبار يفتح قاعدة جديدة في الذاكرة ويغلقها في tearDown.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:accounting/core/permissions.dart';
import 'package:accounting/core/pin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late AppDatabase db;
  late AccountingService service;

  setUp(() async {
    final opened = await openService();
    db = opened.db;
    service = opened.service;
  });

  tearDown(() async {
    await db.close();
  });

  // ---------- مصفوفة الأدوار ----------

  group('role matrix', () {
    test('admin can do everything via *', () {
      expect(roleCan('admin', 'users.manage'), isTrue);
      expect(roleCan('admin', 'settings.manage'), isTrue);
      expect(roleCan('admin', 'sales.create'), isTrue);
      expect(roleCan('admin', 'items.manage'), isTrue);
      expect(roleCan('admin', 'anything.at.all'), isTrue);
      expect(permissionsForRole('admin'), <String>{'*'});
    });

    test('accountant can sell and age debts but not manage users', () {
      expect(roleCan('accountant', 'sales.create'), isTrue);
      expect(roleCan('accountant', 'sales.return'), isTrue);
      expect(roleCan('accountant', 'purchases.create'), isTrue);
      expect(roleCan('accountant', 'stock.transfer'), isTrue);
      expect(roleCan('accountant', 'suppliers.pay'), isTrue);
      expect(roleCan('accountant', 'cash.transfer'), isTrue);
      expect(roleCan('accountant', 'cheques.manage'), isTrue);
      expect(roleCan('accountant', 'collections.collect'), isTrue);
      expect(roleCan('accountant', 'aging.view'), isTrue);
      expect(roleCan('accountant', 'reports.view'), isTrue);
      expect(roleCan('accountant', 'users.manage'), isFalse);
      expect(roleCan('accountant', 'settings.manage'), isFalse);
      expect(roleCan('accountant', 'items.manage'), isFalse);
    });

    test('cashier can sell and collect but not purchases or transfers',
        () {
      expect(roleCan('cashier', 'sales.create'), isTrue);
      expect(roleCan('cashier', 'sales.view'), isTrue);
      expect(roleCan('cashier', 'customers.collect'), isTrue);
      expect(roleCan('cashier', 'cash.view'), isTrue);
      expect(roleCan('cashier', 'purchases.view'), isFalse);
      expect(roleCan('cashier', 'purchases.create'), isFalse);
      expect(roleCan('cashier', 'cheques.manage'), isFalse);
      expect(roleCan('cashier', 'stock.transfer'), isFalse);
      expect(roleCan('cashier', 'stock.view'), isFalse);
      expect(roleCan('cashier', 'reports.view'), isFalse);
      expect(roleCan('cashier', 'users.manage'), isFalse);
    });

    test('viewer can view everything but cannot create or manage', () {
      for (final String permission in <String>[
        'sales.view',
        'purchases.view',
        'items.view',
        'stock.view',
        'customers.view',
        'suppliers.view',
        'cash.view',
        'cheques.view',
        'collections.view',
        'aging.view',
        'reports.view',
      ]) {
        expect(roleCan('viewer', permission), isTrue,
            reason: 'viewer should have $permission');
      }
      expect(roleCan('viewer', 'sales.create'), isFalse);
      expect(roleCan('viewer', 'purchases.create'), isFalse);
      expect(roleCan('viewer', 'cash.manage'), isFalse);
      expect(roleCan('viewer', 'customers.manage'), isFalse);
      expect(roleCan('viewer', 'users.manage'), isFalse);
      expect(roleCan('viewer', 'settings.manage'), isFalse);
    });

    test('unknown role has no permissions and does not throw', () {
      expect(permissionsForRole('nobody'), isEmpty);
      expect(permissionsForRole(''), isEmpty);
      expect(roleCan('nobody', 'sales.view'), isFalse);
      expect(roleCan('nobody', '*'), isFalse);
    });

    test('rolePermissions has exactly the four roles', () {
      expect(
        rolePermissions.keys.toSet(),
        <String>{'admin', 'accountant', 'cashier', 'viewer'},
      );
    });
  });

  // ---------- الجلسة ----------

  group('AppSession', () {
    test('login/logout and can() follow the current user', () {
      final AppSession session = AppSession();
      expect(session.isLoggedIn, isFalse);
      expect(session.isAdmin, isFalse);
      expect(session.can('sales.view'), isFalse);

      session.login(const AppUser(id: 1, name: 'أمين', role: 'cashier'));
      expect(session.isLoggedIn, isTrue);
      expect(session.isAdmin, isFalse);
      expect(session.can('sales.create'), isTrue);
      expect(session.can('purchases.view'), isFalse);

      session.login(const AppUser(id: 2, name: 'مدير', role: 'admin'));
      expect(session.isAdmin, isTrue);
      expect(session.can('users.manage'), isTrue);

      session.logout();
      expect(session.isLoggedIn, isFalse);
      expect(session.can('sales.view'), isFalse);
    });

    test('the global appSession starts logged out', () {
      appSession.logout();
      expect(appSession.isLoggedIn, isFalse);
      expect(appSession.can('sales.view'), isFalse);
    });
  });

  // ---------- PIN ----------

  group('PIN hashing', () {
    test('generateSalt returns hex of the requested length', () {
      final String salt = generateSalt();
      expect(salt.length, 16);
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(salt), isTrue);
      expect(generateSalt(32).length, 32);
      expect(generateSalt(), isNot(generateSalt()));
    });

    test('hashPin is deterministic for the same salt', () {
      expect(hashPin('1234', 'abcdef0123456789'),
          hashPin('1234', 'abcdef0123456789'));
      expect(hashPin('1234', 'abcdef0123456789').length, 16);
      expect(
        RegExp(r'^[0-9a-f]{16}$').hasMatch(hashPin('1234', 'salt')),
        isTrue,
      );
    });

    test('different salts give different hashes', () {
      expect(hashPin('1234', 'aaaaaaaaaaaaaaaa'),
          isNot(hashPin('1234', 'bbbbbbbbbbbbbbbb')));
    });

    test('verifyPin accepts the correct PIN only', () {
      const String salt = '0123456789abcdef';
      final String hash = hashPin('9876', salt);
      expect(verifyPin('9876', salt, hash), isTrue);
      expect(verifyPin('9875', salt, hash), isFalse);
      expect(verifyPin('9876', 'fedcba9876543210', hash), isFalse);
      expect(verifyPin('9876', salt, '0000000000000000'), isFalse);
    });

    test('validatePin accepts 4/5/6 digits', () {
      validatePin('1234');
      validatePin('12345');
      validatePin('123456');
    });

    test('validatePin rejects bad PINs', () {
      expect(() => validatePin('123'), throwsArgumentError);
      expect(() => validatePin('1234567'), throwsArgumentError);
      expect(() => validatePin(''), throwsArgumentError);
      expect(() => validatePin('12a4'), throwsArgumentError);
      expect(() => validatePin('١٢٣٤'), throwsArgumentError);
      expect(() => validatePin(' 1234'), throwsArgumentError);
      expect(() => validatePin('1234 '), throwsArgumentError);
    });
  });

  // ---------- عمليات المستخدمين ----------

  group('users service', () {
    test('createUser validation errors', () async {
      await expectLater(
        service.createUser(name: 'x', role: 'superuser', pin: '1234'),
        throwsArgumentError,
      );
      await expectLater(
        service.createUser(name: 'x', role: 'cashier', pin: '12'),
        throwsArgumentError,
      );
      await expectLater(
        service.createUser(name: '  ', role: 'cashier', pin: '1234'),
        throwsArgumentError,
      );
      await expectLater(
        service.createUser(name: '', role: 'cashier', pin: '1234'),
        throwsArgumentError,
      );
    });

    test('duplicate name is rejected case-insensitively', () async {
      await service.createUser(name: 'أحمد', role: 'cashier', pin: '1234');
      await expectLater(
        service.createUser(name: 'أحمد', role: 'viewer', pin: '5678'),
        throwsArgumentError,
      );
      await service.createUser(name: 'SARA', role: 'viewer', pin: '1234');
      await expectLater(
        service.createUser(name: 'sara', role: 'viewer', pin: '1234'),
        throwsArgumentError,
      );
    });

    test('verifyUserPin round-trip', () async {
      final int id = await service.createUser(
        name: 'محمد',
        role: 'accountant',
        pin: '2468',
      );
      final AppUser? ok =
          await service.verifyUserPin(userId: id, pin: '2468');
      expect(ok, isNotNull);
      expect(ok!.id, id);
      expect(ok.name, 'محمد');
      expect(ok.role, 'accountant');

      expect(await service.verifyUserPin(userId: id, pin: '2469'), isNull);
      expect(await service.verifyUserPin(userId: id + 999, pin: '2468'),
          isNull);
    });

    test('user without a PIN returns null on verify', () async {
      // المدير المزروع بلا PIN.
      final List<Map<String, Object?>> users = await service.listUsers();
      final Map<String, Object?> admin =
          users.firstWhere((Map<String, Object?> u) => u['name'] == 'admin');
      expect(
        await service.verifyUserPin(
          userId: admin['id'] as int,
          pin: '1234',
        ),
        isNull,
      );
    });

    test('setUserPin changes the PIN (old fails, new works)', () async {
      final int id = await service.createUser(
        name: 'خالد',
        role: 'cashier',
        pin: '1111',
      );
      expect(await service.verifyUserPin(userId: id, pin: '1111'),
          isNotNull);
      await service.setUserPin(id, '2222');
      expect(await service.verifyUserPin(userId: id, pin: '1111'), isNull);
      expect(await service.verifyUserPin(userId: id, pin: '2222'),
          isNotNull);
    });

    test('setUserPin rejects bad PIN and missing user', () async {
      final int id = await service.createUser(
        name: 'سالم',
        role: 'viewer',
        pin: '1234',
      );
      await expectLater(service.setUserPin(id, '12'), throwsArgumentError);
      await expectLater(service.setUserPin(id + 999, '1234'),
          throwsArgumentError);
    });

    test('listUsers never exposes hashes or salts', () async {
      await service.createUser(name: 'نورة', role: 'viewer', pin: '1357');
      final List<Map<String, Object?>> users = await service.listUsers();
      expect(users, isNotEmpty);
      for (final Map<String, Object?> user in users) {
        expect(user.containsKey('pin_hash'), isFalse);
        expect(user.containsKey('pin_salt'), isFalse);
        expect(user.keys.toSet(), <String>{'id', 'name', 'role'});
      }
      // مرتبة بالاسم.
      final List<String> names =
          users.map((Map<String, Object?> u) => u['name'] as String).toList();
      final List<String> sorted = List<String>.from(names)..sort();
      expect(names, sorted);
    });

    test('getUser returns the user or null', () async {
      final int id = await service.createUser(
        name: 'هند',
        role: 'accountant',
        pin: '4321',
      );
      final AppUser? user = await service.getUser(id);
      expect(user, isNotNull);
      expect(user!.name, 'هند');
      expect(user.role, 'accountant');
      expect(await service.getUser(id + 999), isNull);
    });

    test('updateUserRole demotes a second admin but not the last one',
        () async {
      // المدير المزروع هو المدير الوحيد أولاً.
      final List<Map<String, Object?>> users = await service.listUsers();
      final int seededAdminId =
          users.firstWhere((Map<String, Object?> u) => u['name'] == 'admin')['id']
              as int;
      await expectLater(
        service.updateUserRole(seededAdminId, 'viewer'),
        throwsStateError,
      );

      // مدير ثانٍ: تنزيله مسموح.
      final int secondAdmin = await service.createUser(
        name: 'مدير ثانٍ',
        role: 'admin',
        pin: '1234',
      );
      await service.updateUserRole(secondAdmin, 'accountant');
      expect((await service.getUser(secondAdmin))!.role, 'accountant');

      // الآن المدير المزروع وحيد مجدداً — تنزيله مرفوض.
      await expectLater(
        service.updateUserRole(seededAdminId, 'cashier'),
        throwsStateError,
      );
      expect((await service.getUser(seededAdminId))!.role, 'admin');
    });

    test('updateUserRole rejects bad role and missing user', () async {
      final int id = await service.createUser(
        name: 'ليلى',
        role: 'viewer',
        pin: '1234',
      );
      await expectLater(
        service.updateUserRole(id, 'superuser'),
        throwsArgumentError,
      );
      await expectLater(
        service.updateUserRole(id + 999, 'cashier'),
        throwsArgumentError,
      );
    });

    test('anyUserHasPin: false on fresh DB, true after a PIN is set',
        () async {
      expect(await service.anyUserHasPin(), isFalse);
      final List<Map<String, Object?>> users = await service.listUsers();
      final int adminId =
          users.firstWhere((Map<String, Object?> u) => u['name'] == 'admin')['id']
              as int;
      await service.setUserPin(adminId, '1234');
      expect(await service.anyUserHasPin(), isTrue);
    });

    test('listRoles returns the four seeded roles in order', () async {
      final List<Map<String, Object?>> roles = await service.listRoles();
      expect(
        roles.map((Map<String, Object?> r) => r['name']).toList(),
        <String>['admin', 'accountant', 'cashier', 'viewer'],
      );
      for (final Map<String, Object?> role in roles) {
        expect(role.keys.toSet(), <String>{'id', 'name', 'permissions'});
      }
    });

    test('seeded role permissions match rolePermissions exactly', () async {
      final List<Map<String, Object?>> roles = await service.listRoles();
      for (final Map<String, Object?> role in roles) {
        final String name = role['name'] as String;
        final String stored = role['permissions'] as String;
        final Set<String> expected = permissionsForRole(name);
        if (expected.contains('*')) {
          expect(stored, '*');
        } else {
          expect(stored.split(',').toSet(), expected);
        }
      }
    });

    test('audit actor: setActor name appears in the audit row', () async {
      try {
        // ignore: avoid_dynamic_calls — setActor يأتي من العامل الأساسي
        // الموازي؛ الاستدعاء الديناميكي يبقي الملف قابلاً للتجميع
        // قبله، ويُتخطى هذا الاختبار حينها بدل إسقاط كل الملف.
        (service as dynamic).setActor('اختبار');
      } on NoSuchMethodError {
        markTestSkipped(
          'setActor() not yet present — core worker change pending',
        );
        return;
      }
      final int id = await service.createUser(
        name: 'مختبر',
        role: 'viewer',
        pin: '1234',
      );
      final List<Map<String, Object?>> rows = await db.db.query(
        'audit_log',
        where: 'entity = ? AND entity_id = ?',
        whereArgs: <Object?>['user', id],
      );
      expect(rows, isNotEmpty);
      expect(rows.first['actor'], 'اختبار');
    });
  });
}
