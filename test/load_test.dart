// اختبار حمل قابلية التوسع: زرع آلاف السجلات في قاعدة مؤقتة وقياس
// زمن العمليات الأساسية. كل عملية يجب أن تنتهي خلال حدها الأقصى
// (سخي عمداً ليعمل على أجهزة CI البطيئة) — والأزمنة المقاسة تُطبع
// في ناتج الاختبار (LOAD <العملية>: Nms).
//
// البيانات المزروعة: 5,000 صنف، 5,000 وحدة، 5,000 دفعة، 20,000 حركة
// مخزون، 500 عميل، 500 مورّد، 5,000 فاتورة بيع + 5,000 سطر، 5,000
// فاتورة شراء + 5,000 سطر، 2,000 دفعة، 200 مرتجع بيع + 200 سطر،
// 200 تحويل.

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

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test(
    'load: thousands of records stay fast',
    () async {
      final AppDatabase db = AppDatabase();
      await db.open(path: ':memory:');
      final AccountingService service = AccountingService(db);
      addTearDown(() async {
        await db.close();
      });

      const String today = '2026-11-28';
      final Database database = db.db;

      // ---------- الزرع (دفعات SQL مباشرة للسرعة) ----------
      Batch batch = database.batch();
      for (int i = 1; i <= 5000; i++) {
        batch.insert('items', <String, Object?>{
          'name': 'صنف $i',
          'barcode': 'BC$i',
          'category': 'فئة ${i % 10}',
          'base_unit': 'قطعة',
          'min_stock': 200,
          'has_expiry': 1,
        });
        batch.insert('item_units', <String, Object?>{
          'item_id': i,
          'unit': 'قطعة',
          'factor_to_base': 1,
          'buy_price_minor': 80,
          'sell_price_minor': 100,
        });
        batch.insert('item_batches', <String, Object?>{
          'item_id': i,
          'warehouse_id': 1,
          'expiry_date': '2027-06-01',
          'qty_base': 150,
          'cost_minor_per_base': 75,
          'created_at': today,
        });
      }
      await batch.commit(noResult: true);

      batch = database.batch();
      for (int i = 1; i <= 5000; i++) {
        // صافي كل صنف: 100 + 50 − 20 − 10 = 120.
        batch.insert('stock_moves', <String, Object?>{
          'item_id': i,
          'batch_id': i,
          'warehouse_id': 1,
          'type': 'in',
          'qty_base': 100,
          'ref_type': 'batch',
          'ref_id': i,
          'date': today,
          'cost_minor_per_base': 75,
        });
        batch.insert('stock_moves', <String, Object?>{
          'item_id': i,
          'batch_id': i,
          'warehouse_id': 1,
          'type': 'in',
          'qty_base': 50,
          'ref_type': 'batch',
          'ref_id': i,
          'date': today,
          'cost_minor_per_base': 75,
        });
        batch.insert('stock_moves', <String, Object?>{
          'item_id': i,
          'batch_id': i,
          'warehouse_id': 1,
          'type': 'out',
          'qty_base': -20,
          'ref_type': 'batch',
          'ref_id': i,
          'date': today,
          'cost_minor_per_base': 75,
        });
        batch.insert('stock_moves', <String, Object?>{
          'item_id': i,
          'batch_id': i,
          'warehouse_id': 1,
          'type': 'out',
          'qty_base': -10,
          'ref_type': 'batch',
          'ref_id': i,
          'date': today,
          'cost_minor_per_base': 75,
        });
      }
      await batch.commit(noResult: true);

      batch = database.batch();
      for (int i = 1; i <= 500; i++) {
        batch.insert('customers', <String, Object?>{
          'name': 'عميل $i',
          'phone': '700000$i',
          'credit_limit_minor': 0,
        });
        batch.insert('suppliers', <String, Object?>{
          'name': 'مورد $i',
          'phone': '710000$i',
        });
      }
      await batch.commit(noResult: true);

      batch = database.batch();
      for (int i = 1; i <= 5000; i++) {
        batch.insert('sales_invoices', <String, Object?>{
          'customer_id': (i % 500) + 1,
          'warehouse_id': 1,
          'date': today,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'subtotal_minor': 1000 + i,
          'discount_minor': 0,
          'transport_minor': 0,
          'total_minor': 1000 + i,
          'paid_minor': 0,
          'status': 'approved',
        });
        batch.insert('sales_lines', <String, Object?>{
          'invoice_id': i,
          'item_id': (i % 5000) + 1,
          'batch_id': (i % 5000) + 1,
          'unit': 'قطعة',
          'qty': 1,
          'qty_base': 1,
          'unit_price_minor': 100,
          'line_total_minor': 100,
        });
        batch.insert('purchase_invoices', <String, Object?>{
          'supplier_id': (i % 500) + 1,
          'warehouse_id': 1,
          'date': today,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'subtotal_minor': 1000 + i,
          'discount_minor': 0,
          'transport_minor': 0,
          'total_minor': 1000 + i,
          'paid_minor': 0,
          'status': 'approved',
        });
        batch.insert('purchase_lines', <String, Object?>{
          'invoice_id': i,
          'item_id': (i % 5000) + 1,
          'batch_id': (i % 5000) + 1,
          'unit': 'قطعة',
          'qty': 1,
          'qty_base': 1,
          'unit_price_minor': 80,
          'line_total_minor': 80,
        });
      }
      await batch.commit(noResult: true);

      batch = database.batch();
      for (int i = 1; i <= 1000; i++) {
        batch.insert('payments', <String, Object?>{
          'party_type': 'customer',
          'party_id': (i % 500) + 1,
          'date': today,
          'amount_minor': 100,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'method': 'نقد',
        });
        batch.insert('payments', <String, Object?>{
          'party_type': 'supplier',
          'party_id': (i % 500) + 1,
          'date': today,
          'amount_minor': 100,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'method': 'نقد',
        });
      }
      for (int i = 1; i <= 200; i++) {
        batch.insert('sales_returns', <String, Object?>{
          'invoice_id': i,
          'warehouse_id': 1,
          'date': today,
          'total_minor': 100,
        });
        batch.insert('sales_return_lines', <String, Object?>{
          'return_id': i,
          'item_id': 1,
          'batch_id': 1,
          'unit': 'قطعة',
          'qty': 1,
          'qty_base': 1,
          'unit_price_minor': 100,
          'line_total_minor': 100,
        });
        batch.insert('transfers', <String, Object?>{
          'from_warehouse_id': 1,
          'to_warehouse_id': 1,
          'item_id': 1,
          'batch_id': 1,
          'qty_base': 1,
          'date': today,
          'transport_minor': 0,
        });
      }
      await batch.commit(noResult: true);

      // ---------- تحقق من حجم البيانات المزروعة ----------
      final List<Map<String, Object?>> counts = await database.rawQuery(
        'SELECT (SELECT COUNT(*) FROM items) AS items, '
        '(SELECT COUNT(*) FROM stock_moves) AS moves, '
        '(SELECT COUNT(*) FROM sales_invoices) AS sales, '
        '(SELECT COUNT(*) FROM purchase_invoices) AS purchases',
      );
      expect(counts.first['items'], 5000);
      expect(counts.first['moves'], 20000);
      expect(counts.first['sales'], 5000);
      expect(counts.first['purchases'], 5000);

      // ---------- قياس العمليات الأساسية ----------
      final List<Map<String, Object?>> itemsPage =
          await timed('listItemsWithTotalStock page 1', () {
        return service.listItemsWithTotalStock(limit: 50);
      });
      expect(itemsPage.length, 50);
      // 'صنف 1' أول صف بالترتيب الاسمي، ورصيده 120.
      expect(itemsPage.first['name'], 'صنف 1');
      expect(
        (itemsPage.first['total_qty'] as num).toDouble(),
        120,
      );

      final List<Map<String, Object?>> stockPage =
          await timed('stockByWarehouse page 1', () {
        return service.stockByWarehouse(1, limit: 50);
      });
      expect(stockPage.length, 50);
      expect(
        (stockPage.first['qty_base'] as num).toDouble(),
        120,
      );

      final List<Map<String, Object?>> customersPage =
          await timed('listCustomersWithBalances page 1', () {
        return service.listCustomersWithBalances(limit: 50);
      });
      expect(customersPage.length, 50);
      // عميل 1: فواتير 37,500 − دفعات 200 − مرتجعات 0 = 37,300.
      final Map<String, Object?> customer1 = customersPage.firstWhere(
        (Map<String, Object?> row) => row['name'] == 'عميل 1',
      );
      expect(customer1['balance_minor'], 37300);

      final List<Map<String, Object?>> suppliersPage =
          await timed('listSuppliersWithBalances page 1', () {
        return service.listSuppliersWithBalances(limit: 50);
      });
      expect(suppliersPage.length, 50);

      final List<Map<String, Object?>> salesPage =
          await timed('listSalesInvoices page 1', () {
        return service.listSalesInvoices(limit: 50);
      });
      expect(salesPage.length, 50);
      // اسم العميل يأتي من JOIN (لا «عميل #id»).
      expect(salesPage.first['customer_name'], isNotNull);

      final List<Map<String, Object?>> purchasePage =
          await timed('listPurchaseInvoices page 1', () {
        return service.listPurchaseInvoices(limit: 50);
      });
      expect(purchasePage.length, 50);
      expect(purchasePage.first['supplier_name'], isNotNull);

      final List<Map<String, Object?>> transfersPage =
          await timed('listTransfers page 1', () {
        return service.listTransfers(limit: 50);
      });
      expect(transfersPage.length, 50);
      expect(transfersPage.first['item_name'], 'صنف 1');

      await timed('lowStockItems', () => service.lowStockItems());
      await timed('expiringBatches', () => service.expiringBatches());
      await timed('todayTotals', () => service.todayTotals());
      await timed('cashBalanceMinor', () => service.cashBalanceMinor());

      final int balance = await timed('customerBalanceMinor', () {
        return service.customerBalanceMinor(1);
      });
      expect(balance, 37300);

      final List<Map<String, Object?>> searchResults =
          await timed('search items prefix صنف 499', () {
        return service.listItems(limit: 50, query: 'صنف 499');
      });
      // 'صنف 499' + 'صنف 4990'..'صنف 4999' = 11 صفاً.
      expect(searchResults.length, 11);

      final List<Map<String, Object?>> statement =
          await timed('customerStatement', () {
        return service.customerStatement(1);
      });
      expect(statement.length, 12); // 10 فواتير (paid=0 فلا سطر دفع
      // عند البيع) + 0 مرتجع + 2 دفعات تحصيل = 12.

      // تثبيت فاتورة بيع FEFO على مخزون حقيقي (رصيد صنف 1 = 120).
      final InvoiceResult result = await timed(
        'createSalesInvoice FEFO (1 line)',
        () {
          return service.createSalesInvoice(
            warehouseId: 1,
            currency: 'SAR',
            exchangeRate: 1.0,
            lines: const <InvoiceLineInput>[
              InvoiceLineInput(
                itemId: 1,
                unit: 'قطعة',
                qty: 10,
                unitPriceMinor: 100,
              ),
            ],
            paidMinor: 1000,
          );
        },
        maxMs: 5000,
      );
      expect(result.totalMinor, 1000);
      expect(await service.stockOf(1, 1), 110);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
