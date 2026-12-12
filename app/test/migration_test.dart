// اختبار الترحيل v1 → v2.
// لقطة مخطط v1 (كما كان في database.dart قبل المرحلة 2) منسوخة هنا
// كـ fixture حرفياً: 25 جدولاً + VIEW ‏stock_levels + فهارس v1
// + بذرة v1. تُفتح بها قاعدة v1 حقيقية، تُملأ ببيانات المرحلة 1،
// ثم تُعاد فتحها بـ AppDatabase (مخطط v2) فيعمل onUpgrade.

import 'dart:io';

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// --- لقطة مخطط v1 (fixture — لا تُعدَّل؛ تمثل ما كان عليه المخطط) ---
const List<String> v1Ddl = <String>[
  'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
  'CREATE TABLE branches(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, is_main INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE warehouses(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'branch_id INTEGER NOT NULL, name TEXT NOT NULL)',
  'CREATE TABLE users(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, role TEXT NOT NULL)',
  'CREATE TABLE roles(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      "name TEXT NOT NULL, permissions TEXT NOT NULL DEFAULT '')",
  'CREATE TABLE currencies(code TEXT PRIMARY KEY, '
      'name_ar TEXT NOT NULL, is_base INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE exchange_rates(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'currency TEXT NOT NULL, rate_to_base REAL NOT NULL, '
      'date TEXT NOT NULL)',
  'CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, barcode TEXT, category TEXT NOT NULL, '
      'base_unit TEXT NOT NULL, min_stock REAL NOT NULL DEFAULT 0, '
      'has_expiry INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE item_units(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'item_id INTEGER NOT NULL, unit TEXT NOT NULL, '
      'factor_to_base REAL NOT NULL, buy_price_minor INTEGER NOT NULL, '
      'sell_price_minor INTEGER NOT NULL, UNIQUE(item_id, unit))',
  'CREATE TABLE item_batches(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'item_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, '
      'expiry_date TEXT, qty_base REAL NOT NULL, '
      'cost_minor_per_base INTEGER NOT NULL DEFAULT 0, '
      'created_at TEXT NOT NULL)',
  'CREATE TABLE stock_moves(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'item_id INTEGER NOT NULL, batch_id INTEGER, '
      'warehouse_id INTEGER NOT NULL, type TEXT NOT NULL, '
      'qty_base REAL NOT NULL, ref_type TEXT NOT NULL, '
      'ref_id INTEGER NOT NULL, date TEXT NOT NULL, '
      'cost_minor_per_base INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, phone TEXT, address TEXT, '
      'credit_limit_minor INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE suppliers(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, phone TEXT, address TEXT)',
  'CREATE TABLE sales_invoices(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'customer_id INTEGER, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, subtotal_minor INTEGER NOT NULL, '
      'discount_minor INTEGER NOT NULL DEFAULT 0, '
      'transport_minor INTEGER NOT NULL DEFAULT 0, '
      'total_minor INTEGER NOT NULL, paid_minor INTEGER NOT NULL DEFAULT 0, '
      "status TEXT NOT NULL DEFAULT 'approved')",
  'CREATE TABLE sales_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
  'CREATE TABLE sales_returns(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, total_minor INTEGER NOT NULL)',
  'CREATE TABLE sales_return_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'return_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
  'CREATE TABLE purchase_invoices(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'supplier_id INTEGER, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, subtotal_minor INTEGER NOT NULL, '
      'discount_minor INTEGER NOT NULL DEFAULT 0, '
      'transport_minor INTEGER NOT NULL DEFAULT 0, '
      'total_minor INTEGER NOT NULL, paid_minor INTEGER NOT NULL DEFAULT 0, '
      "status TEXT NOT NULL DEFAULT 'approved')",
  'CREATE TABLE purchase_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
  'CREATE TABLE purchase_returns(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, total_minor INTEGER NOT NULL)',
  'CREATE TABLE purchase_return_lines('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'return_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
  'CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'party_type TEXT NOT NULL, party_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, amount_minor INTEGER NOT NULL, '
      'currency TEXT NOT NULL, exchange_rate REAL NOT NULL, '
      "method TEXT NOT NULL DEFAULT 'نقد', ref_invoice_id INTEGER)",
  'CREATE TABLE transfers(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'from_warehouse_id INTEGER NOT NULL, to_warehouse_id INTEGER NOT NULL, '
      'item_id INTEGER NOT NULL, batch_id INTEGER, '
      'qty_base REAL NOT NULL, date TEXT NOT NULL, '
      'transport_minor INTEGER NOT NULL DEFAULT 0, notes TEXT)',
  'CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'category TEXT NOT NULL, date TEXT NOT NULL, '
      'amount_minor INTEGER NOT NULL, currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, notes TEXT)',
  'CREATE TABLE audit_log(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      "actor TEXT NOT NULL DEFAULT 'admin', action TEXT NOT NULL, "
      'entity TEXT NOT NULL, entity_id INTEGER NOT NULL, details TEXT, '
      'created_at TEXT NOT NULL)',
  'CREATE VIEW stock_levels AS '
      'SELECT item_id, warehouse_id, COALESCE(SUM(qty_base), 0) AS qty_base '
      'FROM stock_moves GROUP BY item_id, warehouse_id',
  'CREATE INDEX idx_stock_moves_item_warehouse '
      'ON stock_moves(item_id, warehouse_id)',
  'CREATE INDEX idx_sales_lines_invoice ON sales_lines(invoice_id)',
  'CREATE INDEX idx_purchase_lines_invoice '
      'ON purchase_lines(invoice_id)',
  'CREATE INDEX idx_items_name ON items(name)',
  'CREATE INDEX idx_items_barcode ON items(barcode)',
  'CREATE INDEX idx_customers_name ON customers(name)',
  'CREATE INDEX idx_suppliers_name ON suppliers(name)',
  'CREATE INDEX idx_sales_invoices_customer '
      'ON sales_invoices(customer_id)',
  'CREATE INDEX idx_sales_invoices_date '
      'ON sales_invoices(date DESC, id DESC)',
  'CREATE INDEX idx_purchase_invoices_supplier '
      'ON purchase_invoices(supplier_id)',
  'CREATE INDEX idx_purchase_invoices_date '
      'ON purchase_invoices(date DESC, id DESC)',
  'CREATE INDEX idx_sales_returns_invoice '
      'ON sales_returns(invoice_id)',
  'CREATE INDEX idx_purchase_returns_invoice '
      'ON purchase_returns(invoice_id)',
  'CREATE INDEX idx_sales_return_lines_return '
      'ON sales_return_lines(return_id)',
  'CREATE INDEX idx_purchase_return_lines_return '
      'ON purchase_return_lines(return_id)',
  'CREATE INDEX idx_payments_party '
      'ON payments(party_type, party_id)',
  'CREATE INDEX idx_payments_party_date '
      'ON payments(party_type, date)',
  'CREATE INDEX idx_stock_moves_batch ON stock_moves(batch_id)',
  'CREATE INDEX idx_stock_moves_warehouse_item '
      'ON stock_moves(warehouse_id, item_id)',
  'CREATE INDEX idx_item_batches_item_warehouse '
      'ON item_batches(item_id, warehouse_id)',
  'CREATE INDEX idx_item_batches_expiry ON item_batches(expiry_date)',
  'CREATE INDEX idx_exchange_rates_currency '
      'ON exchange_rates(currency, date DESC, id DESC)',
  'CREATE INDEX idx_transfers_date '
      'ON transfers(date DESC, id DESC)',
];

Future<void> seedV1(Database db) async {
  const String today = '2026-11-28';
  await db.insert('branches', <String, Object?>{
    'name': 'الفرع الرئيسي',
    'is_main': 1,
  });
  await db.insert('warehouses', <String, Object?>{
    'branch_id': 1,
    'name': 'المستودع الرئيسي',
  });
  await db.insert('users', <String, Object?>{
    'name': 'admin',
    'role': 'admin',
  });
  await db.insert('currencies', <String, Object?>{
    'code': 'SAR',
    'name_ar': 'ريال سعودي',
    'is_base': 1,
  });
  await db.insert('currencies', <String, Object?>{
    'code': 'YER',
    'name_ar': 'ريال يمني',
    'is_base': 0,
  });
  await db.insert('currencies', <String, Object?>{
    'code': 'USD',
    'name_ar': 'دولار أمريكي',
    'is_base': 0,
  });
  await db.insert('exchange_rates', <String, Object?>{
    'currency': 'SAR',
    'rate_to_base': 1.0,
    'date': today,
  });
  await db.insert('exchange_rates', <String, Object?>{
    'currency': 'USD',
    'rate_to_base': 3.75,
    'date': today,
  });
  await db.insert('exchange_rates', <String, Object?>{
    'currency': 'YER',
    'rate_to_base': 0.0099,
    'date': today,
  });
  await db.insert('settings', <String, Object?>{
    'key': 'base_currency',
    'value': 'SAR',
  });
  await db.insert('settings', <String, Object?>{
    'key': 'company_name',
    'value': '',
  });
  await db.insert('settings', <String, Object?>{
    'key': 'rates_verified',
    'value': '0',
  });
}

Future<int> tableCount(Database db, String table) async {
  final List<Map<String, Object?>> rows =
      await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
  return (rows.first['c'] as num).toInt();
}

Future<bool> tableExists(Database db, String name) async {
  final List<Map<String, Object?>> rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
    <Object?>[name],
  );
  return rows.isNotEmpty;
}

Future<bool> columnExists(Database db, String table, String column) async {
  final List<Map<String, Object?>> rows =
      await db.rawQuery('PRAGMA table_info($table)');
  return rows.any((Map<String, Object?> row) => row['name'] == column);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('v1 database migrates to v2 without losing Phase 1 data', () async {
    final Directory temp =
        await Directory.systemTemp.createTemp('accounting-migration-test');
    final String path = '${temp.path}/accounting-v1.db';
    try {
      // --- 1) بناء قاعدة v1 حقيقية من اللقطة ---
      final Database v1db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (Database db, int version) async {
            for (final String stmt in v1Ddl) {
              await db.execute(stmt);
            }
            await seedV1(db);
          },
        ),
      );

      // --- 2) بيانات المرحلة 1 عبر SQL خام ---
      const String date = '2026-11-28';
      final int itemId = await v1db.insert('items', <String, Object?>{
        'name': 'سكر',
        'category': 'مواد غذائية',
        'base_unit': 'قطعة',
        'min_stock': 10,
        'has_expiry': 1,
      });
      await v1db.insert('item_units', <String, Object?>{
        'item_id': itemId,
        'unit': 'قطعة',
        'factor_to_base': 1,
        'buy_price_minor': 80,
        'sell_price_minor': 100,
      });
      await v1db.insert('item_units', <String, Object?>{
        'item_id': itemId,
        'unit': 'كرتون',
        'factor_to_base': 20,
        'buy_price_minor': 1500,
        'sell_price_minor': 1800,
      });
      final int batchId = await v1db.insert('item_batches', <String, Object?>{
        'item_id': itemId,
        'warehouse_id': 1,
        'expiry_date': '2027-06-01',
        'qty_base': 200,
        'cost_minor_per_base': 75,
        'created_at': date,
      });
      await v1db.insert('stock_moves', <String, Object?>{
        'item_id': itemId,
        'batch_id': batchId,
        'warehouse_id': 1,
        'type': 'in',
        'qty_base': 200,
        'ref_type': 'batch',
        'ref_id': batchId,
        'date': date,
        'cost_minor_per_base': 75,
      });
      final int customerId = await v1db.insert('customers', <String, Object?>{
        'name': 'عميل اختبار',
        'credit_limit_minor': 0,
      });
      final int supplierId = await v1db.insert('suppliers', <String, Object?>{
        'name': 'مورد اختبار',
      });
      // فاتورة بيع آجلة 18000 مدفوع منها 3000.
      final int saleId = await v1db.insert('sales_invoices', <String, Object?>{
        'customer_id': customerId,
        'warehouse_id': 1,
        'date': date,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'subtotal_minor': 18000,
        'discount_minor': 0,
        'transport_minor': 0,
        'total_minor': 18000,
        'paid_minor': 3000,
        'status': 'approved',
      });
      await v1db.insert('sales_lines', <String, Object?>{
        'invoice_id': saleId,
        'item_id': itemId,
        'batch_id': batchId,
        'unit': 'كرتون',
        'qty': 10,
        'qty_base': 200,
        'unit_price_minor': 1800,
        'line_total_minor': 18000,
      });
      await v1db.insert('stock_moves', <String, Object?>{
        'item_id': itemId,
        'batch_id': batchId,
        'warehouse_id': 1,
        'type': 'out',
        'qty_base': -200,
        'ref_type': 'sales_invoice',
        'ref_id': saleId,
        'date': date,
        'cost_minor_per_base': 75,
      });
      // فاتورة شراء 7500 مدفوع منها 1000.
      final int purchaseId =
          await v1db.insert('purchase_invoices', <String, Object?>{
        'supplier_id': supplierId,
        'warehouse_id': 1,
        'date': date,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'subtotal_minor': 7500,
        'discount_minor': 0,
        'transport_minor': 0,
        'total_minor': 7500,
        'paid_minor': 1000,
        'status': 'approved',
      });
      final int purchaseBatchId =
          await v1db.insert('item_batches', <String, Object?>{
        'item_id': itemId,
        'warehouse_id': 1,
        'expiry_date': null,
        'qty_base': 100,
        'cost_minor_per_base': 75,
        'created_at': date,
      });
      await v1db.insert('purchase_lines', <String, Object?>{
        'invoice_id': purchaseId,
        'item_id': itemId,
        'batch_id': purchaseBatchId,
        'unit': 'كرتون',
        'qty': 5,
        'qty_base': 100,
        'unit_price_minor': 1500,
        'line_total_minor': 7500,
      });
      await v1db.insert('stock_moves', <String, Object?>{
        'item_id': itemId,
        'batch_id': purchaseBatchId,
        'warehouse_id': 1,
        'type': 'in',
        'qty_base': 100,
        'ref_type': 'purchase',
        'ref_id': purchaseId,
        'date': date,
        'cost_minor_per_base': 75,
      });
      // تحصيل عميل 5000 + سداد مورّد 2000.
      await v1db.insert('payments', <String, Object?>{
        'party_type': 'customer',
        'party_id': customerId,
        'date': date,
        'amount_minor': 5000,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'method': 'نقد',
      });
      await v1db.insert('payments', <String, Object?>{
        'party_type': 'supplier',
        'party_id': supplierId,
        'date': date,
        'amount_minor': 2000,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'method': 'نقد',
      });
      // مصروف 500.
      await v1db.insert('expenses', <String, Object?>{
        'category': 'كهرباء',
        'date': date,
        'amount_minor': 500,
        'currency': 'SAR',
        'exchange_rate': 1.0,
      });
      // تحويل مستودع: مستودع ثانٍ + سند تحويل 30 وحدة بتكلفة نقل 500.
      final int secondWarehouse =
          await v1db.insert('warehouses', <String, Object?>{
        'branch_id': 1,
        'name': 'المستودع الثاني',
      });
      await v1db.insert('transfers', <String, Object?>{
        'from_warehouse_id': 1,
        'to_warehouse_id': secondWarehouse,
        'item_id': itemId,
        'batch_id': batchId,
        'qty_base': 30,
        'date': date,
        'transport_minor': 500,
      });

      // --- 3) إجمالي الصندوق قبل الترحيل بالصيغة القديمة v1 ---
      final List<Map<String, Object?>> oldRows = await v1db.rawQuery(
        'SELECT '
        '(SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
        ' FROM sales_invoices) '
        "+ (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) "
        " FROM payments WHERE party_type = 'customer') "
        '- (SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
        ' FROM purchase_invoices) '
        "- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) "
        " FROM payments WHERE party_type = 'supplier') "
        '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
        ' FROM expenses) AS v',
      );
      // 3000 + 5000 − 1000 − 2000 − 500 = 4500
      expect((oldRows.first['v'] as num).round(), 4500);

      final Map<String, int> countsBefore = <String, int>{
        'items': await tableCount(v1db, 'items'),
        'customers': await tableCount(v1db, 'customers'),
        'suppliers': await tableCount(v1db, 'suppliers'),
        'sales_invoices': await tableCount(v1db, 'sales_invoices'),
        'sales_lines': await tableCount(v1db, 'sales_lines'),
        'purchase_invoices': await tableCount(v1db, 'purchase_invoices'),
        'purchase_lines': await tableCount(v1db, 'purchase_lines'),
        'payments': await tableCount(v1db, 'payments'),
        'expenses': await tableCount(v1db, 'expenses'),
        'transfers': await tableCount(v1db, 'transfers'),
        'stock_moves': await tableCount(v1db, 'stock_moves'),
      };
      await v1db.close();

      // --- 4) إعادة الفتح بـ AppDatabase (مخطط v2 → onUpgrade) ---
      final AppDatabase db = AppDatabase();
      await db.open(path: path);
      final AccountingService service = AccountingService(db);
      try {
        expect(AppDatabase.schemaVersion, 3);

        // كل صفوف المرحلة 1 باقية بأعدادها وقيمها نفسها.
        for (final MapEntry<String, int> entry in countsBefore.entries) {
          expect(
            await tableCount(db.db, entry.key),
            entry.value,
            reason: 'count of ${entry.key} changed by migration',
          );
        }
        final List<Map<String, Object?>> items =
            await db.db.query('items');
        expect(items.first['name'], 'سكر');
        final List<Map<String, Object?>> sales = await db.db.query(
          'sales_invoices',
        );
        expect(sales.first['total_minor'], 18000);
        expect(sales.first['paid_minor'], 3000);
        final List<Map<String, Object?>> purchases = await db.db.query(
          'purchase_invoices',
        );
        expect(purchases.first['total_minor'], 7500);
        expect(purchases.first['paid_minor'], 1000);
        final List<Map<String, Object?>> transferRows =
            await db.db.query('transfers');
        expect(transferRows.first['qty_base'], 30);
        expect(transferRows.first['transport_minor'], 500);
        // المخزون من الـ VIEW: 200 − 200 + 100 = 100.
        expect(await service.stockOf(itemId, 1), 100);
        expect(await service.customerBalanceMinor(customerId), 10000);
        expect(await service.supplierBalanceMinor(supplierId), 4500);

        // الصندوق بعد الترحيل = الصيغة القديمة قبل الترحيل.
        expect(await service.cashBalanceMinor(), 4500);

        // الحساب الافتراضي موجود.
        final List<Map<String, Object?>> accounts =
            await service.listCashAccounts();
        expect(accounts.length, 1);
        expect(accounts.first['name'], 'الصندوق الرئيسي');
        expect(accounts.first['is_default'], 1);
        expect(accounts.first['currency'], 'SAR');
        expect(accounts.first['balance_base_minor'], 4500);
        final int defaultId = accounts.first['id'] as int;

        // الأدوار الأربعة مزروعة بصلاحياتها المتعاقد عليها.
        final List<Map<String, Object?>> roles =
            await db.db.query('roles');
        expect(roles.length, 4);
        final Map<String, String> byName = <String, String>{
          for (final Map<String, Object?> r in roles)
            r['name'] as String: r['permissions'] as String,
        };
        expect(byName['admin'], '*');
        expect(
          byName['accountant'],
          'sales.view,sales.create,sales.return,purchases.view,'
          'purchases.create,purchases.return,items.view,stock.view,'
          'stock.transfer,customers.view,customers.manage,'
          'customers.collect,suppliers.view,suppliers.manage,'
          'suppliers.pay,cash.view,cash.manage,cash.transfer,'
          'cheques.view,cheques.manage,collections.view,'
          'collections.collect,aging.view,reports.view,'
          'expenses.view,expenses.manage',
        );
        expect(
          byName['cashier'],
          'sales.view,sales.create,customers.view,customers.collect,'
          'cash.view,expenses.view',
        );
        expect(
          byName['viewer'],
          'sales.view,purchases.view,items.view,stock.view,'
          'customers.view,suppliers.view,cash.view,cheques.view,'
          'collections.view,aging.view,reports.view,expenses.view',
        );

        // التعبئة الخلفية: 5 حركات (بيع + شراء + دفعتان + مصروف).
        expect(await tableCount(db.db, 'cash_movements'), 5);
        Future<int> countMovements(String type) async {
          final List<Map<String, Object?>> rows = await db.db.rawQuery(
            'SELECT COUNT(*) AS c FROM cash_movements WHERE type = ?',
            <Object?>[type],
          );
          return (rows.first['c'] as num).toInt();
        }

        expect(await countMovements('sale_paid'), 1);
        expect(await countMovements('purchase_paid'), 1);
        expect(await countMovements('payment'), 2);
        expect(await countMovements('expense'), 1);
        final List<Map<String, Object?>> saleMoves = await db.db.query(
          'cash_movements',
          where: 'type = ?',
          whereArgs: <Object?>['sale_paid'],
        );
        expect(saleMoves.first['direction'], 'in');
        expect(saleMoves.first['amount_minor'], 3000);
        expect(saleMoves.first['ref_type'], 'sales_invoice');
        expect(saleMoves.first['ref_id'], saleId);
        expect(saleMoves.first['cash_account_id'], defaultId);

        // الدفعات والمصروفات القديمة مربوطة بالحساب الافتراضي.
        final List<Map<String, Object?>> payments =
            await db.db.query('payments');
        expect(
          payments.map((Map<String, Object?> p) => p['cash_account_id']),
          everyElement(defaultId),
        );
        final List<Map<String, Object?>> expenses =
            await db.db.query('expenses');
        expect(expenses.first['cash_account_id'], defaultId);
        expect(expenses.first['amount_minor'], 500);

        // الجداول والأعمدة الجديدة موجودة، وجدول الشيكات فارغ.
        expect(await tableExists(db.db, 'cash_accounts'), isTrue);
        expect(await tableExists(db.db, 'cash_movements'), isTrue);
        expect(await tableExists(db.db, 'cheques'), isTrue);
        expect(await tableCount(db.db, 'cheques'), 0);
        expect(await columnExists(db.db, 'users', 'pin_hash'), isTrue);
        expect(await columnExists(db.db, 'users', 'pin_salt'), isTrue);
        expect(
          await columnExists(db.db, 'sales_invoices', 'due_date'),
          isTrue,
        );
        expect(
          await columnExists(db.db, 'purchase_invoices', 'due_date'),
          isTrue,
        );
        expect(
          await columnExists(db.db, 'payments', 'cash_account_id'),
          isTrue,
        );
        expect(
          await columnExists(db.db, 'expenses', 'cash_account_id'),
          isTrue,
        );
      } finally {
        await db.close();
      }

      // --- 5) إعادة فتح ثانية: لا ترحيل مكرر ولا تضاعف حركات ---
      final AppDatabase db2 = AppDatabase();
      await db2.open(path: path);
      try {
        expect(await tableCount(db2.db, 'cash_movements'), 5);
        expect(await tableCount(db2.db, 'roles'), 4);
        expect(await tableCount(db2.db, 'cash_accounts'), 1);
        expect(
          await AccountingService(db2).cashBalanceMinor(),
          4500,
        );
      } finally {
        await db2.close();
      }
    } finally {
      await temp.delete(recursive: true);
    }
  });
}
