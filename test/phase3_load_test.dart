// اختبار حمل — المرحلة 3: التقارير على آلاف الفواتير (Worker D).
// زرع مباشر بـ Batch (مثل test/load_test.dart): 2,000 فاتورة بيع +
// 2,000 فاتورة شراء مع سطورها، و2,000 حركة استهلاك، و500 مصروف،
// و200 تحويل. ثم قياس profitLoss وbalanceSheet وtrialBalance
// بالساعة والتحقق أن كلاً منها ينتهي في أقل من 5000ms وأن القيم
// صحيحة ومتسقة داخلياً.
//
// الأرقام المتوقعة (SAR، سعر صرف 1.0، كلها بتاريخ اليوم):
// - كل فاتورة بيع: subtotal 100، خصم 10، نقل 5، ضريبة 0 →
//   sales = 95 × 2000 = 190,000؛ وكل فاتورة شراء إجماليها 800.
// - COGS: كل عملية بيع تستهلك وحدة واحدة بتكلفة 80 → 160,000.
// - المصروفات: 500 × 100 = 50,000؛ نقل التحويلات: 200 × 30 = 6,000.
// - P&L: netSales 190,000؛ gross 30,000؛ netProfit -26,000.
// - الميزانية: cash 0؛ receivables 190,000؛ inventory
//   (100 دفعة × 10 × 80) = 80,000؛ totalAssets 270,000؛
//   payables 1,600,000؛ retainedProfit -26,000؛
//   roundingDifference = 270,000 - 1,574,000 = -1,304,000.
// - ميزان المراجعة: مدين 1,600,000 = دائن 1,600,000.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// يقيس زمن [fn] ويطبعه ويفشل إن تجاوز [maxMs].
Future<T> timed<T>(
  String label,
  Future<T> Function() fn, {
  int maxMs = 5000,
}) async {
  final Stopwatch sw = Stopwatch()..start();
  final T result = await fn();
  sw.stop();
  // ignore: avoid_print
  print('LOAD $label: ${sw.elapsedMilliseconds}ms');
  expect(
    sw.elapsedMilliseconds,
    lessThan(maxMs),
    reason: '$label exceeded ${maxMs}ms',
  );
  return result;
}

/// زرع بيانات الحمل في قاعدة مفتوحة.
Future<void> seedLoadData(AppDatabase db) async {
  const String today = '2026-11-28';
  final Database database = db.db;

  Batch batch = database.batch();
  batch.insert('branches', <String, Object?>{
    'name': 'الفرع الرئيسي',
    'is_main': 1,
  });
  batch.insert('warehouses', <String, Object?>{
    'branch_id': 1,
    'name': 'المستودع الرئيسي',
  });
  batch.insert('warehouses', <String, Object?>{
    'branch_id': 1,
    'name': 'المستودع الثاني',
  });
  for (int i = 1; i <= 100; i++) {
    batch.insert('items', <String, Object?>{
      'name': 'صنف $i',
      'category': 'فئة ${i % 10}',
      'base_unit': 'قطعة',
      'min_stock': 0,
      'has_expiry': 0,
    });
    batch.insert('item_batches', <String, Object?>{
      'item_id': i,
      'warehouse_id': 1,
      'expiry_date': null,
      'qty_base': 10,
      'cost_minor_per_base': 80,
      'created_at': today,
    });
    batch.insert('stock_moves', <String, Object?>{
      'item_id': i,
      'batch_id': i,
      'warehouse_id': 1,
      'type': 'in',
      'qty_base': 10,
      'ref_type': 'batch',
      'ref_id': i,
      'date': today,
      'cost_minor_per_base': 80,
    });
  }
  await batch.commit(noResult: true);

  batch = database.batch();
  for (int i = 1; i <= 500; i++) {
    batch.insert('customers', <String, Object?>{
      'name': 'عميل $i',
      'credit_limit_minor': 0,
    });
    batch.insert('suppliers', <String, Object?>{
      'name': 'مورد $i',
    });
  }
  await batch.commit(noResult: true);

  batch = database.batch();
  for (int i = 1; i <= 2000; i++) {
    batch.insert('sales_invoices', <String, Object?>{
      'customer_id': (i % 500) + 1,
      'warehouse_id': 1,
      'date': today,
      'currency': 'SAR',
      'exchange_rate': 1.0,
      'subtotal_minor': 100,
      'discount_minor': 10,
      'transport_minor': 5,
      'tax_minor': 0,
      'total_minor': 95,
      'paid_minor': 0,
      'status': 'approved',
    });
    batch.insert('sales_lines', <String, Object?>{
      'invoice_id': i,
      'item_id': (i % 100) + 1,
      'batch_id': null,
      'unit': 'قطعة',
      'qty': 1,
      'qty_base': 1,
      'unit_price_minor': 100,
      'line_total_minor': 100,
    });
    // حركة استهلاك البيع (تكلفة الوحدة 80) — أساس COGS.
    batch.insert('stock_moves', <String, Object?>{
      'item_id': (i % 100) + 1,
      'batch_id': null,
      'warehouse_id': 1,
      'type': 'out',
      'qty_base': -1,
      'ref_type': 'sales_invoice',
      'ref_id': i,
      'date': today,
      'cost_minor_per_base': 80,
    });
    batch.insert('purchase_invoices', <String, Object?>{
      'supplier_id': (i % 500) + 1,
      'warehouse_id': 1,
      'date': today,
      'currency': 'SAR',
      'exchange_rate': 1.0,
      'subtotal_minor': 800,
      'discount_minor': 0,
      'transport_minor': 0,
      'tax_minor': 0,
      'total_minor': 800,
      'paid_minor': 0,
      'status': 'approved',
    });
    batch.insert('purchase_lines', <String, Object?>{
      'invoice_id': i,
      'item_id': (i % 100) + 1,
      'batch_id': null,
      'unit': 'قطعة',
      'qty': 10,
      'qty_base': 10,
      'unit_price_minor': 80,
      'line_total_minor': 800,
    });
  }
  await batch.commit(noResult: true);

  batch = database.batch();
  for (int i = 1; i <= 500; i++) {
    batch.insert('expenses', <String, Object?>{
      'category': 'إيجار',
      'date': today,
      'amount_minor': 100,
      'currency': 'SAR',
      'exchange_rate': 1.0,
      'notes': null,
    });
  }
  for (int i = 1; i <= 200; i++) {
    batch.insert('transfers', <String, Object?>{
      'from_warehouse_id': 1,
      'to_warehouse_id': 2,
      'item_id': 1,
      'batch_id': null,
      'qty_base': 1,
      'date': today,
      'transport_minor': 30,
      'notes': null,
    });
  }
  await batch.commit(noResult: true);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test(
    'load: profitLoss + balanceSheet + trialBalance stay fast and consistent',
    () async {
      final AppDatabase db = AppDatabase();
      await db.open(path: ':memory:');
      final AccountingService service = AccountingService(db);
      addTearDown(() async {
        await db.close();
      });
      await seedLoadData(db);

      final List<Map<String, Object?>> counts = await db.db.rawQuery(
        'SELECT (SELECT COUNT(*) FROM sales_invoices) AS sales, '
        '(SELECT COUNT(*) FROM purchase_invoices) AS purchases, '
        '(SELECT COUNT(*) FROM expenses) AS expenses, '
        '(SELECT COUNT(*) FROM transfers) AS transfers',
      );
      expect(counts.first['sales'], 2000);
      expect(counts.first['purchases'], 2000);
      expect(counts.first['expenses'], 500);
      expect(counts.first['transfers'], 200);

      const String today = '2026-11-28';
      final Map<String, int> pl = await timed('profitLoss (2000+2000)', () {
        return service.profitLoss(from: today, to: today);
      });
      expect(pl['sales'], greaterThan(0));
      expect(
        pl['netProfit'],
        pl['grossProfit']! - pl['expenses']! - pl['transferTransport']!,
      );

      final Map<String, int> bs =
          await timed('balanceSheet (2000+2000)', () {
        return service.balanceSheet(asOf: today);
      });
      expect(bs['totalAssets'], greaterThan(0));
      expect(bs['totalAssets'], bs['totalLiabilitiesEquity']);

      final List<Map<String, Object?>> tb =
          await timed('trialBalance (2000+2000)', () {
        return service.trialBalance(asOf: today);
      });
      int debits = 0;
      int credits = 0;
      for (final Map<String, Object?> row in tb) {
        debits += (row['debit_minor'] as num).toInt();
        credits += (row['credit_minor'] as num).toInt();
      }
      expect(debits, credits);
      expect(debits, greaterThan(0));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'load: report values match hand-computed totals on 2000+2000 invoices',
    () async {
      final AppDatabase db = AppDatabase();
      await db.open(path: ':memory:');
      final AccountingService service = AccountingService(db);
      addTearDown(() async {
        await db.close();
      });
      await seedLoadData(db);

      const String today = '2026-11-28';
      final Map<String, int> pl =
          await service.profitLoss(from: today, to: today);
      expect(pl['sales'], 190000);
      expect(pl['salesReturns'], 0);
      expect(pl['netSales'], 190000);
      expect(pl['cogs'], 160000);
      expect(pl['grossProfit'], 30000);
      expect(pl['expenses'], 50000);
      expect(pl['transferTransport'], 6000);
      expect(pl['netProfit'], -26000);

      final Map<String, int> bs = await service.balanceSheet(asOf: today);
      expect(bs['cash'], 0);
      expect(bs['receivables'], 190000);
      expect(bs['inventory'], 80000);
      expect(bs['taxReceivable'], 0);
      expect(bs['totalAssets'], 270000);
      expect(bs['payables'], 1600000);
      expect(bs['taxPayable'], 0);
      expect(bs['openingCapital'], 0);
      expect(bs['retainedProfit'], -26000);
      expect(bs['roundingDifference'], -1304000);
      expect(bs['totalLiabilitiesEquity'], 270000);

      final List<Map<String, Object?>> tb =
          await service.trialBalance(asOf: today);
      int debits = 0;
      int credits = 0;
      for (final Map<String, Object?> row in tb) {
        debits += (row['debit_minor'] as num).toInt();
        credits += (row['credit_minor'] as num).toInt();
      }
      expect(debits, 1600000);
      expect(credits, 1600000);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
