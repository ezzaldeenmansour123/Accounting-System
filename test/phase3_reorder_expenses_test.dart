// اختبارات القبول — المرحلة 3: نقطة إعادة الطلب والمصروفات (Worker D).
// بلا جهاز وبلا شبكة؛ كل المبالغ بالوحدات الصغرى (هللات).

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

Future<int> makeItem(
  AccountingService service, {
  required String name,
  double reorderPoint = 0,
}) async {
  return service.createItem(
    name: name,
    category: 'مواد غذائية',
    baseUnit: 'قطعة',
    reorderPoint: reorderPoint,
  );
}

Future<int> makeWarehouse(AccountingService service) =>
    service.createWarehouse('المستودع الرئيسي');

Future<void> stock(
  AccountingService service, {
  required int itemId,
  required int warehouseId,
  required double qty,
}) async {
  await service.createBatch(
    itemId: itemId,
    warehouseId: warehouseId,
    qtyBase: qty,
    costMinorPerBase: 80,
  );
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

  group('reorder point', () {
    test('createItem stores the reorder point', () async {
      final int itemId = await makeItem(service, name: 'سكر', reorderPoint: 10);
      final List<Map<String, Object?>> items = await service.listItems();
      expect(items.length, 1);
      expect(items.first['id'], itemId);
      expect((items.first['reorder_point'] as num).toDouble(), 10);
    });

    test('createItem defaults reorder point to 0 and rejects negatives',
        () async {
      await makeItem(service, name: 'سكر');
      final List<Map<String, Object?>> items = await service.listItems();
      expect((items.first['reorder_point'] as num).toDouble(), 0);
      expect(
        () => service.createItem(
          name: 'أرز',
          category: 'مواد غذائية',
          baseUnit: 'قطعة',
          reorderPoint: -1,
        ),
        throwsArgumentError,
      );
      expect(items.length, 1);
    });

    test('setReorderPoint updates the point and validates input', () async {
      final int itemId = await makeItem(service, name: 'سكر', reorderPoint: 5);
      await service.setReorderPoint(itemId, 20);
      final List<Map<String, Object?>> items = await service.listItems();
      expect((items.first['reorder_point'] as num).toDouble(), 20);
      await service.setReorderPoint(itemId, 0);
      final List<Map<String, Object?>> items2 = await service.listItems();
      expect((items2.first['reorder_point'] as num).toDouble(), 0);
      expect(
        () => service.setReorderPoint(itemId, -1),
        throwsArgumentError,
      );
      expect(
        () => service.setReorderPoint(99999, 5),
        throwsArgumentError,
      );
    });

    test('reorderAlerts: at/below point alerts, above does not', () async {
      final int w = await makeWarehouse(service);
      // دون النقطة: رصيد 5 < نقطة 10 → تنبيه.
      final int lowId = await makeItem(service, name: 'سكر', reorderPoint: 10);
      await stock(service, itemId: lowId, warehouseId: w, qty: 5);
      // فوق النقطة: رصيد 20 > نقطة 10 → بلا تنبيه.
      final int okId = await makeItem(service, name: 'أرز', reorderPoint: 10);
      await stock(service, itemId: okId, warehouseId: w, qty: 20);
      // عند النقطة تماماً: رصيد 10 = نقطة 10 → تنبيه (عند النقطة
      // أو دونها: total_qty <= reorder_point).
      final int exactId =
          await makeItem(service, name: 'دقيق', reorderPoint: 10);
      await stock(service, itemId: exactId, warehouseId: w, qty: 10);
      // بلا نقطة (0): رصيد 0 → بلا تنبيه (الشرط reorder_point > 0).
      final int zeroId = await makeItem(service, name: 'ملح', reorderPoint: 0);
      // بلا مخزون إطلاقاً ونقطة موجبة: رصيد 0 < 10 → تنبيه.
      final int emptyId =
          await makeItem(service, name: 'زيت', reorderPoint: 10);

      final List<Map<String, Object?>> alerts =
          await service.reorderAlerts();
      final Set<int> alerted = alerts
          .map((Map<String, Object?> r) => r['item_id'] as int)
          .toSet();
      expect(alerted, <int>{lowId, emptyId, exactId});
      expect(alerted.contains(okId), isFalse);
      expect(alerted.contains(exactId), isTrue);
      expect(alerted.contains(zeroId), isFalse);

      final Map<String, Object?> lowAlert = alerts.firstWhere(
        (Map<String, Object?> r) => r['item_id'] == lowId,
      );
      expect(lowAlert['name'], 'سكر');
      expect((lowAlert['total_qty'] as num).toDouble(), 5);
      expect((lowAlert['reorder_point'] as num).toDouble(), 10);
    });
  });

  group('expenses listing', () {
    test('listExpenses filters by category', () async {
      await service.recordExpense(
        category: 'إيجار',
        amountMinor: 100,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      await service.recordExpense(
        category: 'كهرباء',
        amountMinor: 200,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      await service.recordExpense(
        category: 'إيجار',
        amountMinor: 50,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      final List<Map<String, Object?>> rent =
          await service.listExpenses(category: 'إيجار');
      expect(rent.length, 2);
      final int rentTotal = rent.fold<int>(
        0,
        (int sum, Map<String, Object?> r) =>
            sum + (r['amount_minor'] as int),
      );
      expect(rentTotal, 150);
      final List<Map<String, Object?>> power =
          await service.listExpenses(category: 'كهرباء');
      expect(power.length, 1);
      expect(power.first['amount_minor'], 200);
      final List<Map<String, Object?>> all = await service.listExpenses();
      expect(all.length, 3);
      // كل صف يحمل اسم الحساب النقدي من JOIN.
      expect(all.first['cash_account_name'], 'الصندوق الرئيسي');
    });

    test('listExpenses filters by date range', () async {
      await service.recordExpense(
        category: 'إيجار',
        amountMinor: 100,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      final String today = todayIsoString();
      final List<Map<String, Object?>> inRange = await service.listExpenses(
        from: today,
        to: today,
      );
      expect(inRange.length, 1);
      final List<Map<String, Object?>> outOfRange =
          await service.listExpenses(from: '2000-01-01', to: '2000-01-31');
      expect(outOfRange, isEmpty);
    });

    test('listExpenseCategories returns the used categories sorted',
        () async {
      expect(await service.listExpenseCategories(), isEmpty);
      await service.recordExpense(
        category: 'كهرباء',
        amountMinor: 200,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      await service.recordExpense(
        category: 'إيجار',
        amountMinor: 100,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      await service.recordExpense(
        category: 'نقل',
        amountMinor: 30,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      // تكرار الفئة لا يكررها في القائمة.
      await service.recordExpense(
        category: 'إيجار',
        amountMinor: 50,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
      expect(
        await service.listExpenseCategories(),
        <String>['إيجار', 'كهرباء', 'نقل'],
      );
    });
  });
}
