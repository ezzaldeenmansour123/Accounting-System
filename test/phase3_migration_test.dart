// اختبار الترحيل v2 → v3.
// لقطة مخطط v2: مخطط v1 كما في migration_test.dart + إضافات v2
// (جداول الصندوق والشيكات، وأعمدة pin/due_date/cash_account_id،
// وفهارس v2، وبذرة أدوار v2 بسلاسلها القديمة). تُفتح بها قاعدة v2
// حقيقية، تُملأ ببيانات المرحلتين 1 و2، ثم تُعاد فتحها بـ
// AppDatabase (مخطط v3) فيعمل onUpgrade.

import 'dart:io';

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// --- لقطة مخطط v1 (منسوخة حرفياً من migration_test.dart) ---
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

// --- إضافات مخطط v2 (الحالة النهائية بعد _migrateV1ToV2) ---
const List<String> v2ExtraDdl = <String>[
  'CREATE TABLE cash_accounts('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT UNIQUE NOT NULL, '
      "type TEXT NOT NULL CHECK(type IN ('cash','bank')), "
      'currency TEXT NOT NULL, '
      'opening_balance_minor INTEGER NOT NULL DEFAULT 0, '
      'is_default INTEGER NOT NULL DEFAULT 0, '
      'created_at TEXT NOT NULL)',
  'CREATE TABLE cash_movements('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'cash_account_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, '
      "direction TEXT NOT NULL CHECK(direction IN ('in','out')), "
      'amount_minor INTEGER NOT NULL, '
      'currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, '
      'type TEXT NOT NULL, '
      'ref_type TEXT, '
      'ref_id INTEGER, '
      'notes TEXT)',
  'CREATE TABLE cheques('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      "direction TEXT NOT NULL CHECK(direction IN ('received','issued')), "
      "party_type TEXT NOT NULL CHECK(party_type IN ('customer','supplier')), "
      'party_id INTEGER NOT NULL, '
      'amount_minor INTEGER NOT NULL, '
      'currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, '
      'cheque_no TEXT, '
      'bank_name TEXT, '
      'issue_date TEXT NOT NULL, '
      'due_date TEXT NOT NULL, '
      "status TEXT NOT NULL DEFAULT 'pending' "
      "CHECK(status IN ('pending','cleared','bounced','returned')), "
      'ref_invoice_id INTEGER, '
      'cleared_payment_id INTEGER, '
      'cash_account_id INTEGER, '
      'notes TEXT, '
      'created_at TEXT NOT NULL)',
  'ALTER TABLE users ADD COLUMN pin_hash TEXT',
  'ALTER TABLE users ADD COLUMN pin_salt TEXT',
  'ALTER TABLE sales_invoices ADD COLUMN due_date TEXT',
  'ALTER TABLE purchase_invoices ADD COLUMN due_date TEXT',
  'ALTER TABLE payments ADD COLUMN cash_account_id INTEGER',
  'ALTER TABLE expenses ADD COLUMN cash_account_id INTEGER',
  'CREATE INDEX idx_cash_movements_account_date '
      'ON cash_movements(cash_account_id, date DESC, id DESC)',
  'CREATE INDEX idx_cash_movements_ref '
      'ON cash_movements(ref_type, ref_id)',
  'CREATE INDEX idx_cheques_status_due ON cheques(status, due_date)',
  'CREATE INDEX idx_cheques_party ON cheques(party_type, party_id)',
  'CREATE INDEX idx_cheques_due ON cheques(due_date)',
];

// سلاسل صلاحيات الأدوار كما يبذرها _migrateV1ToV2 (قبل v3).
const Map<String, String> v2RolePermissions = <String, String>{
  'admin': '*',
  'accountant': 'sales.view,sales.create,sales.return,purchases.view,'
      'purchases.create,purchases.return,items.view,stock.view,'
      'stock.transfer,customers.view,customers.manage,'
      'customers.collect,suppliers.view,suppliers.manage,'
      'suppliers.pay,cash.view,cash.manage,cash.transfer,'
      'cheques.view,cheques.manage,collections.view,'
      'collections.collect,aging.view,reports.view',
  'cashier': 'sales.view,sales.create,customers.view,customers.collect,'
      'cash.view',
  'viewer': 'sales.view,purchases.view,items.view,stock.view,'
      'customers.view,suppliers.view,cash.view,cheques.view,'
      'collections.view,aging.view,reports.view',
};

Future<void> seedV2(Database db) async {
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
  // مستخدم مرحلة 2 برمز PIN مخزَّن (هاش + ملح).
  await db.insert('users', <String, Object?>{
    'name': 'أمين الصندوق',
    'role': 'cashier',
    'pin_hash': 'deadbeef',
    'pin_salt': 'salt42',
  });
  for (final MapEntry<String, String> role in v2RolePermissions.entries) {
    await db.insert('roles', <String, Object?>{
      'name': role.key,
      'permissions': role.value,
    });
  }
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
  await db.insert('cash_accounts', <String, Object?>{
    'name': 'الصندوق الرئيسي',
    'type': 'cash',
    'currency': 'SAR',
    'opening_balance_minor': 0,
    'is_default': 1,
    'created_at': today,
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

Future<bool> indexExists(Database db, String name) async {
  final List<Map<String, Object?>> rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'index' AND name = ?",
    <Object?>[name],
  );
  return rows.isNotEmpty;
}

/// تفريغ جدول كقائمة صفوف مرتبة بالعمود الأول، مع حذف أعمدة
/// مستثناة (الأعمدة الجديدة التي يضيفها الترحيل).
Future<List<Map<String, Object?>>> dumpTable(
  Database db,
  String table, {
  Set<String> exclude = const <String>{},
}) async {
  final List<Map<String, Object?>> rows =
      await db.rawQuery('SELECT * FROM $table ORDER BY 1');
  return rows
      .map(
        (Map<String, Object?> row) => <String, Object?>{
          for (final MapEntry<String, Object?> e in row.entries)
            if (!exclude.contains(e.key)) e.key: e.value,
        },
      )
      .toList();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('v2 database migrates to v3 without losing Phase 1+2 data',
      () async {
    final Directory temp =
        await Directory.systemTemp.createTemp('accounting-migration-v3-test');
    final String path = '${temp.path}/accounting-v2.db';
    try {
      // --- 1) بناء قاعدة v2 حقيقية من اللقطة ---
      final Database v2db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (Database db, int version) async {
            for (final String stmt in v1Ddl) {
              await db.execute(stmt);
            }
            for (final String stmt in v2ExtraDdl) {
              await db.execute(stmt);
            }
            await seedV2(db);
          },
        ),
      );

      // --- 2) بيانات المرحلتين 1 و2 ---
      const String date = '2026-11-28';
      final int itemId = await v2db.insert('items', <String, Object?>{
        'name': 'سكر',
        'category': 'مواد غذائية',
        'base_unit': 'قطعة',
        'min_stock': 10,
        'has_expiry': 1,
      });
      await v2db.insert('item_units', <String, Object?>{
        'item_id': itemId,
        'unit': 'قطعة',
        'factor_to_base': 1,
        'buy_price_minor': 80,
        'sell_price_minor': 100,
      });
      await v2db.insert('item_units', <String, Object?>{
        'item_id': itemId,
        'unit': 'كرتون',
        'factor_to_base': 20,
        'buy_price_minor': 1500,
        'sell_price_minor': 1800,
      });
      final int batchId = await v2db.insert('item_batches', <String, Object?>{
        'item_id': itemId,
        'warehouse_id': 1,
        'expiry_date': '2027-06-01',
        'qty_base': 200,
        'cost_minor_per_base': 75,
        'created_at': date,
      });
      await v2db.insert('stock_moves', <String, Object?>{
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
      final int customerId = await v2db.insert('customers', <String, Object?>{
        'name': 'عميل اختبار',
        'credit_limit_minor': 0,
      });
      final int supplierId = await v2db.insert('suppliers', <String, Object?>{
        'name': 'مورد اختبار',
      });
      // فاتورة بيع آجلة 18000 مدفوع منها 3000.
      final int saleId = await v2db.insert('sales_invoices', <String, Object?>{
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
      await v2db.insert('sales_lines', <String, Object?>{
        'invoice_id': saleId,
        'item_id': itemId,
        'batch_id': batchId,
        'unit': 'كرتون',
        'qty': 10,
        'qty_base': 200,
        'unit_price_minor': 1800,
        'line_total_minor': 18000,
      });
      await v2db.insert('stock_moves', <String, Object?>{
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
          await v2db.insert('purchase_invoices', <String, Object?>{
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
          await v2db.insert('item_batches', <String, Object?>{
        'item_id': itemId,
        'warehouse_id': 1,
        'expiry_date': null,
        'qty_base': 100,
        'cost_minor_per_base': 75,
        'created_at': date,
      });
      await v2db.insert('purchase_lines', <String, Object?>{
        'invoice_id': purchaseId,
        'item_id': itemId,
        'batch_id': purchaseBatchId,
        'unit': 'كرتون',
        'qty': 5,
        'qty_base': 100,
        'unit_price_minor': 1500,
        'line_total_minor': 7500,
      });
      await v2db.insert('stock_moves', <String, Object?>{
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
      await v2db.insert('payments', <String, Object?>{
        'party_type': 'customer',
        'party_id': customerId,
        'date': date,
        'amount_minor': 5000,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'method': 'نقد',
        'cash_account_id': 1,
      });
      await v2db.insert('payments', <String, Object?>{
        'party_type': 'supplier',
        'party_id': supplierId,
        'date': date,
        'amount_minor': 2000,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'method': 'نقد',
        'cash_account_id': 1,
      });
      // مصروف 500.
      await v2db.insert('expenses', <String, Object?>{
        'category': 'كهرباء',
        'date': date,
        'amount_minor': 500,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'cash_account_id': 1,
      });
      // حركات الصندوق الخمس (كما تعبئة v2 الخلفية).
      Future<void> addMovement(
        String direction,
        int amount,
        String type,
        String refType,
        int refId,
      ) async {
        await v2db.insert('cash_movements', <String, Object?>{
          'cash_account_id': 1,
          'date': date,
          'direction': direction,
          'amount_minor': amount,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'type': type,
          'ref_type': refType,
          'ref_id': refId,
        });
      }

      await addMovement('in', 3000, 'sale_paid', 'sales_invoice', saleId);
      await addMovement(
        'out',
        1000,
        'purchase_paid',
        'purchase_invoice',
        purchaseId,
      );
      await addMovement('in', 5000, 'payment', 'payment', 1);
      await addMovement('out', 2000, 'payment', 'payment', 2);
      await addMovement('out', 500, 'expense', 'expense', 1);
      // شيك مستلم معلّق 2000.
      await v2db.insert('cheques', <String, Object?>{
        'direction': 'received',
        'party_type': 'customer',
        'party_id': customerId,
        'amount_minor': 2000,
        'currency': 'SAR',
        'exchange_rate': 1.0,
        'cheque_no': '123',
        'bank_name': 'بنك',
        'issue_date': date,
        'due_date': '2026-12-28',
        'status': 'pending',
        'created_at': date,
      });
      // تحويل مستودع: مستودع ثانٍ + سند تحويل 30 وحدة بتكلفة نقل 500.
      final int secondWarehouse =
          await v2db.insert('warehouses', <String, Object?>{
        'branch_id': 1,
        'name': 'المستودع الثاني',
      });
      await v2db.insert('transfers', <String, Object?>{
        'from_warehouse_id': 1,
        'to_warehouse_id': secondWarehouse,
        'item_id': itemId,
        'batch_id': batchId,
        'qty_base': 30,
        'date': date,
        'transport_minor': 500,
      });

      // --- 3) لقطة كل الجداول قبل الترحيل ---
      const List<String> tables = <String>[
        'branches',
        'warehouses',
        'users',
        'currencies',
        'exchange_rates',
        'item_units',
        'item_batches',
        'stock_moves',
        'customers',
        'suppliers',
        'sales_lines',
        'sales_returns',
        'sales_return_lines',
        'purchase_lines',
        'purchase_returns',
        'purchase_return_lines',
        'payments',
        'transfers',
        'expenses',
        'audit_log',
        'cash_accounts',
        'cash_movements',
        'cheques',
      ];
      final Map<String, List<Map<String, Object?>>> before =
          <String, List<Map<String, Object?>>>{};
      for (final String table in tables) {
        before[table] = await dumpTable(v2db, table);
      }
      final List<Map<String, Object?>> itemsBefore =
          await dumpTable(v2db, 'items');
      final List<Map<String, Object?>> salesBefore =
          await dumpTable(v2db, 'sales_invoices');
      final List<Map<String, Object?>> purchasesBefore =
          await dumpTable(v2db, 'purchase_invoices');
      final List<Map<String, Object?>> settingsBefore =
          await dumpTable(v2db, 'settings');
      await v2db.close();

      // --- 4) إعادة الفتح بـ AppDatabase (مخطط v3 → onUpgrade) ---
      final AppDatabase db = AppDatabase();
      await db.open(path: path);
      final AccountingService service = AccountingService(db);
      try {
        expect(AppDatabase.schemaVersion, 3);

        // كل صفوف المرحلتين 1 و2 باقية بايتاً بايتاً (عدا الأعمدة
        // الجديدة والإعدادات الجديدة وصلاحيات الأدوار — تُفحص أدناه).
        for (final MapEntry<String, List<Map<String, Object?>>> entry
            in before.entries) {
          expect(
            await dumpTable(db.db, entry.key),
            entry.value,
            reason: 'rows of ${entry.key} changed by migration',
          );
        }
        expect(
          await dumpTable(
            db.db,
            'items',
            exclude: <String>{'reorder_point'},
          ),
          itemsBefore,
        );
        expect(
          await dumpTable(
            db.db,
            'sales_invoices',
            exclude: <String>{'tax_minor'},
          ),
          salesBefore,
        );
        expect(
          await dumpTable(
            db.db,
            'purchase_invoices',
            exclude: <String>{'tax_minor'},
          ),
          purchasesBefore,
        );
        // الإعدادات القديمة باقية كما هي.
        final List<Map<String, Object?>> settingsAfter =
            await dumpTable(db.db, 'settings');
        final Map<String, String> settingsMap = <String, String>{
          for (final Map<String, Object?> row in settingsAfter)
            row['key'] as String: row['value'] as String,
        };
        for (final Map<String, Object?> row in settingsBefore) {
          expect(
            settingsMap[row['key'] as String],
            row['value'] as String,
            reason: 'setting ${row['key']} changed by migration',
          );
        }
        expect(await tableCount(db.db, 'settings'), 6);

        // الفواتير القديمة بإجمالياتها نفسها، والضريبة الجديدة 0.
        final List<Map<String, Object?>> sales =
            await db.db.query('sales_invoices');
        expect(sales.first['total_minor'], 18000);
        expect(sales.first['paid_minor'], 3000);
        expect(sales.first['tax_minor'], 0);
        final List<Map<String, Object?>> purchases =
            await db.db.query('purchase_invoices');
        expect(purchases.first['total_minor'], 7500);
        expect(purchases.first['paid_minor'], 1000);
        expect(purchases.first['tax_minor'], 0);
        final List<Map<String, Object?>> items =
            await db.db.query('items');
        expect(items.first['name'], 'سكر');
        expect(items.first['reorder_point'], 0);

        // المخزون والأرصدة والصندوق لم تتغير.
        expect(await service.stockOf(itemId, 1), 100);
        expect(await service.customerBalanceMinor(customerId), 10000);
        expect(await service.supplierBalanceMinor(supplierId), 4500);
        expect(await service.cashBalanceMinor(), 4500);

        // الأعمدة والفهارس الجديدة موجودة.
        expect(
          await columnExists(db.db, 'sales_invoices', 'tax_minor'),
          isTrue,
        );
        expect(
          await columnExists(db.db, 'purchase_invoices', 'tax_minor'),
          isTrue,
        );
        expect(await columnExists(db.db, 'items', 'reorder_point'), isTrue);
        expect(await indexExists(db.db, 'idx_expenses_date'), isTrue);
        expect(await indexExists(db.db, 'idx_expenses_category'), isTrue);

        // الإعدادات الثلاثة الجديدة مبذورة بقيمها الافتراضية.
        expect(await service.getTaxRate(), 0.0);
        expect(await service.getDecimalPlaces(), 2);
        expect(await service.getOpeningCapitalMinor(), 0);
        final List<Map<String, Object?>> taxSetting = await db.db.query(
          'settings',
          where: 'key = ?',
          whereArgs: <Object?>['tax_rate'],
        );
        expect(taxSetting.length, 1);
        expect(taxSetting.first['value'], '0');
        final List<Map<String, Object?>> decimalSetting =
            await db.db.query(
          'settings',
          where: 'key = ?',
          whereArgs: <Object?>['decimal_places'],
        );
        expect(decimalSetting.first['value'], '2');
        final List<Map<String, Object?>> capitalSetting =
            await db.db.query(
          'settings',
          where: 'key = ?',
          whereArgs: <Object?>['opening_capital_minor'],
        );
        expect(capitalSetting.first['value'], '0');

        // الأدوار الأربعة باقية، بصلاحيات المصروفات الجديدة مضافة
        // (والقديمة كلها محفوظة بلا تكرار).
        expect(await tableCount(db.db, 'roles'), 4);
        final List<Map<String, Object?>> roles =
            await db.db.query('roles');
        final Map<String, String> byName = <String, String>{
          for (final Map<String, Object?> r in roles)
            r['name'] as String: r['permissions'] as String,
        };
        expect(byName['admin'], '*');
        expect(
          byName['accountant'],
          '${v2RolePermissions['accountant']},'
          'expenses.view,expenses.manage',
        );
        expect(
          byName['cashier'],
          "${v2RolePermissions['cashier']},expenses.view",
        );
        expect(
          byName['viewer'],
          "${v2RolePermissions['viewer']},expenses.view",
        );

        // بيانات المرحلة 2 باقية: الحساب الافتراضي، الحركات الخمس،
        // الشيك، والمستخدم برمز PIN.
        expect(await tableCount(db.db, 'cash_movements'), 5);
        expect(await tableCount(db.db, 'cheques'), 1);
        final List<Map<String, Object?>> cheques =
            await db.db.query('cheques');
        expect(cheques.first['cheque_no'], '123');
        expect(cheques.first['status'], 'pending');
        expect(cheques.first['amount_minor'], 2000);
        final List<Map<String, Object?>> pinUsers = await db.db.query(
          'users',
          where: 'name = ?',
          whereArgs: <Object?>['أمين الصندوق'],
        );
        expect(pinUsers.length, 1);
        expect(pinUsers.first['pin_hash'], 'deadbeef');
        expect(pinUsers.first['pin_salt'], 'salt42');
        final List<Map<String, Object?>> accounts =
            await service.listCashAccounts();
        expect(accounts.length, 1);
        expect(accounts.first['balance_base_minor'], 4500);
      } finally {
        await db.close();
      }

      // --- 5) إعادة فتح ثانية: لا ترحيل مكرر ولا تضاعف ---
      final AppDatabase db2 = AppDatabase();
      await db2.open(path: path);
      try {
        expect(await tableCount(db2.db, 'cash_movements'), 5);
        expect(await tableCount(db2.db, 'roles'), 4);
        expect(await tableCount(db2.db, 'cash_accounts'), 1);
        expect(await tableCount(db2.db, 'settings'), 6);
        expect(await tableCount(db2.db, 'cheques'), 1);
        final List<Map<String, Object?>> roles =
            await db2.db.query('roles');
        final Map<String, String> byName = <String, String>{
          for (final Map<String, Object?> r in roles)
            r['name'] as String: r['permissions'] as String,
        };
        expect(
          byName['accountant'],
          '${v2RolePermissions['accountant']},'
          'expenses.view,expenses.manage',
        );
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

  test('migration writes a pre-migration backup file (v2 snapshot)',
      () async {
    final Directory temp = await Directory.systemTemp
        .createTemp('accounting-migration-backup-test');
    final String path = '${temp.path}/accounting-v2.db';
    try {
      final Database v2db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (Database db, int version) async {
            for (final String stmt in v1Ddl) {
              await db.execute(stmt);
            }
            for (final String stmt in v2ExtraDdl) {
              await db.execute(stmt);
            }
            await seedV2(db);
          },
        ),
      );
      await v2db.insert('items', <String, Object?>{
        'name': 'سكر',
        'category': 'مواد غذائية',
        'base_unit': 'قطعة',
        'min_stock': 0,
        'has_expiry': 0,
      });
      await v2db.close();

      // إعادة الفتح بـ AppDatabase → onUpgrade (نسخة احتياطية أولاً).
      final AppDatabase db = AppDatabase();
      await db.open(path: path);
      try {
        expect(AppDatabase.schemaVersion, 3);
      } finally {
        await db.close();
      }

      // ملف نسخة واحد بجانب الأصلي، بالاسم المتعاقد عليه.
      final List<FileSystemEntity> files = await temp.list().toList();
      final List<File> backups = files
          .whereType<File>()
          .where((File f) =>
              f.path.contains('accounting-v2.db-backup-v2-') &&
              f.path.endsWith('.db'))
          .toList();
      expect(backups.length, 1);
      final File backup = backups.first;
      expect(await backup.exists(), isTrue);
      expect(await backup.length(), greaterThan(0));

      // النسخة قاعدة v2 صالحة: إصدارها 2، وفيها الصف، وبلا عمود الضريبة.
      final Database backupDb = await databaseFactoryFfi.openDatabase(
        backup.path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      try {
        final List<Map<String, Object?>> versionRows =
            await backupDb.rawQuery('PRAGMA user_version');
        expect((versionRows.first.values.first as num).toInt(), 2);
        final List<Map<String, Object?>> items =
            await backupDb.query('items');
        expect(items.length, 1);
        expect(items.first['name'], 'سكر');
        expect(await columnExists(backupDb, 'sales_invoices', 'tax_minor'),
            isFalse);
      } finally {
        await backupDb.close();
      }
    } finally {
      await temp.delete(recursive: true);
    }
  });

  test('fresh database is created directly on schema v3', () async {
    final AppDatabase db = AppDatabase();
    await db.open(path: ':memory:');
    final AccountingService service = AccountingService(db);
    try {
      expect(AppDatabase.schemaVersion, 3);
      expect(await columnExists(db.db, 'sales_invoices', 'tax_minor'),
          isTrue);
      expect(await columnExists(db.db, 'purchase_invoices', 'tax_minor'),
          isTrue);
      expect(await columnExists(db.db, 'items', 'reorder_point'), isTrue);
      expect(await indexExists(db.db, 'idx_expenses_date'), isTrue);
      expect(await indexExists(db.db, 'idx_expenses_category'), isTrue);
      expect(await service.getTaxRate(), 0.0);
      expect(await service.getDecimalPlaces(), 2);
      expect(await service.getOpeningCapitalMinor(), 0);
      expect(await tableCount(db.db, 'roles'), 4);
      final List<Map<String, Object?>> roles =
          await db.db.query('roles');
      final Map<String, String> byName = <String, String>{
        for (final Map<String, Object?> r in roles)
          r['name'] as String: r['permissions'] as String,
      };
      expect(byName['accountant']!.contains('expenses.view'), isTrue);
      expect(byName['accountant']!.contains('expenses.manage'), isTrue);
      expect(byName['cashier']!.contains('expenses.view'), isTrue);
      expect(byName['viewer']!.contains('expenses.view'), isTrue);
    } finally {
      await db.close();
    }
  });
}
