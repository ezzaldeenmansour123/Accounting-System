// قاعدة البيانات — SQLite عبر sqflite_common_ffi لتعمل بنفس الكود على
// أندرويد وWindows وفي اختبارات flutter test.
// لا تُحرَّر الأرصدة أو المخزون يدوياً أبداً: الرصيد يُحسب من الفواتير
// والمدفوعات، والمخزون يُحسب من حركات المخزون (stock_moves).

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// تاريخ اليوم بصيغة yyyy-MM-dd (كل التواريخ تُخزَّن بهذه الصيغة).
String todayIsoString() {
  final DateTime now = DateTime.now();
  final String month = now.month.toString().padLeft(2, '0');
  final String day = now.day.toString().padLeft(2, '0');
  return '${now.year}-$month-$day';
}

/// تاريخ بعد [days] يوماً من اليوم بصيغة yyyy-MM-dd.
String daysFromTodayIsoString(int days) {
  final DateTime date = DateTime.now().add(Duration(days: days));
  final String month = date.month.toString().padLeft(2, '0');
  final String day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// قاعدة بيانات التطبيق (مخطط الإصدار 3).
class AppDatabase {
  static const int schemaVersion = 3;

  static const String fileName = 'accounting.db';

  Database? _db;
  String? _path;
  bool _ffiInitialized = false;

  /// قاعدة البيانات المفتوحة؛ ترمي [StateError] إن لم تكن مفتوحة.
  Database get db {
    final Database? database = _db;
    if (database == null) {
      throw StateError('Database is not open. Call open() first.');
    }
    return database;
  }

  /// هل قاعدة البيانات مفتوحة حالياً.
  bool get isOpen => _db != null;

  /// مسار ملف قاعدة البيانات الحالي (':memory:' لقواعد الذاكرة).
  String? get path => _path;

  /// فتح قاعدة البيانات. إن لم يُعطَ [path] يُستخدم ملف
  /// accounting.db في مجلد مستندات التطبيق. تمرير ':memory:' يفتح
  /// قاعدة في الذاكرة (للاختبارات).
  Future<Database> open({String? path}) async {
    if (!_ffiInitialized) {
      sqfliteFfiInit();
      _ffiInitialized = true;
    }
    final String resolved;
    if (path != null) {
      resolved = path;
    } else {
      final dir = await getApplicationDocumentsDirectory();
      resolved = p.join(dir.path, fileName);
    }
    _path = resolved;
    // نسخة احتياطية قبل الترحيل: إن كان الملف موجوداً وإصداره أقدم
    // من مخطط التطبيق، يُنسخ الملف (مغلقاً) قبل فتحه وترحيله.
    // (لا يمكن النسخ داخل onUpgrade: sqflite يغلّف الترحيل بمعاملة،
    // وVACUUM ممنوع داخل معاملة.)
    await _backupBeforeUpgradeIfNeeded(resolved);
    _db = await databaseFactoryFfi.openDatabase(
      resolved,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
    return _db!;
  }

  /// إغلاق قاعدة البيانات.
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute(
      'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
    );
    await db.execute(
      'CREATE TABLE branches(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, is_main INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE warehouses(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'branch_id INTEGER NOT NULL, name TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE users(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, role TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE roles(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, permissions TEXT NOT NULL DEFAULT \'\')',
    );
    await db.execute(
      'CREATE TABLE currencies(code TEXT PRIMARY KEY, '
      'name_ar TEXT NOT NULL, is_base INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE exchange_rates(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'currency TEXT NOT NULL, rate_to_base REAL NOT NULL, '
      'date TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, barcode TEXT, category TEXT NOT NULL, '
      'base_unit TEXT NOT NULL, min_stock REAL NOT NULL DEFAULT 0, '
      'has_expiry INTEGER NOT NULL DEFAULT 0, '
      'reorder_point REAL NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE item_units(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'item_id INTEGER NOT NULL, unit TEXT NOT NULL, '
      'factor_to_base REAL NOT NULL, buy_price_minor INTEGER NOT NULL, '
      'sell_price_minor INTEGER NOT NULL, UNIQUE(item_id, unit))',
    );
    await db.execute(
      'CREATE TABLE item_batches(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'item_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, '
      'expiry_date TEXT, qty_base REAL NOT NULL, '
      'cost_minor_per_base INTEGER NOT NULL DEFAULT 0, '
      'created_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE stock_moves(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'item_id INTEGER NOT NULL, batch_id INTEGER, '
      'warehouse_id INTEGER NOT NULL, type TEXT NOT NULL, '
      'qty_base REAL NOT NULL, ref_type TEXT NOT NULL, '
      'ref_id INTEGER NOT NULL, date TEXT NOT NULL, '
      'cost_minor_per_base INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, phone TEXT, address TEXT, '
      'credit_limit_minor INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE suppliers(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, phone TEXT, address TEXT)',
    );
    await db.execute(
      'CREATE TABLE sales_invoices(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'customer_id INTEGER, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, subtotal_minor INTEGER NOT NULL, '
      'discount_minor INTEGER NOT NULL DEFAULT 0, '
      'transport_minor INTEGER NOT NULL DEFAULT 0, '
      'tax_minor INTEGER NOT NULL DEFAULT 0, '
      'total_minor INTEGER NOT NULL, paid_minor INTEGER NOT NULL DEFAULT 0, '
      'status TEXT NOT NULL DEFAULT \'approved\')',
    );
    await db.execute(
      'CREATE TABLE sales_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE sales_returns(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, total_minor INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE sales_return_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'return_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE purchase_invoices(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'supplier_id INTEGER, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, subtotal_minor INTEGER NOT NULL, '
      'discount_minor INTEGER NOT NULL DEFAULT 0, '
      'transport_minor INTEGER NOT NULL DEFAULT 0, '
      'tax_minor INTEGER NOT NULL DEFAULT 0, '
      'total_minor INTEGER NOT NULL, paid_minor INTEGER NOT NULL DEFAULT 0, '
      'status TEXT NOT NULL DEFAULT \'approved\')',
    );
    await db.execute(
      'CREATE TABLE purchase_lines(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE purchase_returns(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'invoice_id INTEGER NOT NULL, warehouse_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, total_minor INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE purchase_return_lines('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'return_id INTEGER NOT NULL, item_id INTEGER NOT NULL, '
      'batch_id INTEGER, unit TEXT NOT NULL, qty REAL NOT NULL, '
      'qty_base REAL NOT NULL, unit_price_minor INTEGER NOT NULL, '
      'line_total_minor INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'party_type TEXT NOT NULL, party_id INTEGER NOT NULL, '
      'date TEXT NOT NULL, amount_minor INTEGER NOT NULL, '
      'currency TEXT NOT NULL, exchange_rate REAL NOT NULL, '
      'method TEXT NOT NULL DEFAULT \'نقد\', ref_invoice_id INTEGER)',
    );
    await db.execute(
      'CREATE TABLE transfers(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'from_warehouse_id INTEGER NOT NULL, to_warehouse_id INTEGER NOT NULL, '
      'item_id INTEGER NOT NULL, batch_id INTEGER, '
      'qty_base REAL NOT NULL, date TEXT NOT NULL, '
      'transport_minor INTEGER NOT NULL DEFAULT 0, notes TEXT)',
    );
    await db.execute(
      'CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'category TEXT NOT NULL, date TEXT NOT NULL, '
      'amount_minor INTEGER NOT NULL, currency TEXT NOT NULL, '
      'exchange_rate REAL NOT NULL, notes TEXT)',
    );
    await db.execute(
      'CREATE TABLE audit_log(id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'actor TEXT NOT NULL DEFAULT \'admin\', action TEXT NOT NULL, '
      'entity TEXT NOT NULL, entity_id INTEGER NOT NULL, details TEXT, '
      'created_at TEXT NOT NULL)',
    );

    // عرض (VIEW) وليس جدولاً، حتى لا ينحرف أبداً عن دفتر حركات المخزون:
    // رصيد أي صنف في أي مستودع هو مجموع حركاته.
    await db.execute(
      'CREATE VIEW stock_levels AS '
      'SELECT item_id, warehouse_id, COALESCE(SUM(qty_base), 0) AS qty_base '
      'FROM stock_moves GROUP BY item_id, warehouse_id',
    );

    await db.execute(
      'CREATE INDEX idx_stock_moves_item_warehouse '
      'ON stock_moves(item_id, warehouse_id)',
    );
    await db.execute(
      'CREATE INDEX idx_sales_lines_invoice ON sales_lines(invoice_id)',
    );
    await db.execute(
      'CREATE INDEX idx_purchase_lines_invoice '
      'ON purchase_lines(invoice_id)',
    );

    // فهارس قابلية التوسع (مخطط v1، قبل أي إصدار): كل عمود يُستخدم في
    // ربط أو بحث أو ترتيب أو تجميع على بيانات كبيرة. بدونها يتحول كل
    // رصيد وكشف وقائمة إلى مسح كامل للجدول عند آلاف السجلات.
    await db.execute('CREATE INDEX idx_items_name ON items(name)');
    await db.execute('CREATE INDEX idx_items_barcode ON items(barcode)');
    await db.execute(
      'CREATE INDEX idx_customers_name ON customers(name)',
    );
    await db.execute(
      'CREATE INDEX idx_suppliers_name ON suppliers(name)',
    );
    await db.execute(
      'CREATE INDEX idx_sales_invoices_customer '
      'ON sales_invoices(customer_id)',
    );
    await db.execute(
      'CREATE INDEX idx_sales_invoices_date '
      'ON sales_invoices(date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_purchase_invoices_supplier '
      'ON purchase_invoices(supplier_id)',
    );
    await db.execute(
      'CREATE INDEX idx_purchase_invoices_date '
      'ON purchase_invoices(date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_sales_returns_invoice '
      'ON sales_returns(invoice_id)',
    );
    await db.execute(
      'CREATE INDEX idx_purchase_returns_invoice '
      'ON purchase_returns(invoice_id)',
    );
    await db.execute(
      'CREATE INDEX idx_sales_return_lines_return '
      'ON sales_return_lines(return_id)',
    );
    await db.execute(
      'CREATE INDEX idx_purchase_return_lines_return '
      'ON purchase_return_lines(return_id)',
    );
    await db.execute(
      'CREATE INDEX idx_payments_party '
      'ON payments(party_type, party_id)',
    );
    await db.execute(
      'CREATE INDEX idx_payments_party_date '
      'ON payments(party_type, date)',
    );
    await db.execute(
      'CREATE INDEX idx_stock_moves_batch ON stock_moves(batch_id)',
    );
    await db.execute(
      'CREATE INDEX idx_stock_moves_warehouse_item '
      'ON stock_moves(warehouse_id, item_id)',
    );
    await db.execute(
      'CREATE INDEX idx_item_batches_item_warehouse '
      'ON item_batches(item_id, warehouse_id)',
    );
    await db.execute(
      'CREATE INDEX idx_item_batches_expiry ON item_batches(expiry_date)',
    );
    await db.execute(
      'CREATE INDEX idx_exchange_rates_currency '
      'ON exchange_rates(currency, date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_transfers_date '
      'ON transfers(date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_expenses_date '
      'ON expenses(date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_expenses_category ON expenses(category)',
    );

    await _seed(db);

    // قاعدة جديدة تُبنى مباشرة على مخطط v3: بعد DDL وبذرة v1 تُطبَّق
    // خطوات الترحيل نفسها التي تُطبَّق على قاعدة v1/v2 موجودة،
    // فتتساوى القواعد (جديدة/مرحَّلة).
    await _migrateV1ToV2(db);
    await _migrateV2ToV3(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _migrateV1ToV2(db);
    }
    if (oldVersion < 3) {
      await _migrateV2ToV3(db);
    }
  }

  /// نسخة احتياطية من ملف قاعدة البيانات قبل ترحيله: إن كان الملف
  /// موجوداً وإصدار مخططه (PRAGMA user_version) أقدم من
  /// [schemaVersion] يُنسخ كما هو — والملف مغلق في هذه اللحظة،
  /// فالنسخ آمن — إلى ملف بجانب الأصلي بالاسم
  /// accounting.db-backup-v<old>-YYYYMMDD-HHmmss-SSS.db. قواعد
  /// الذاكرة والملفات غير الموجودة والقواعد المحدَّثة أصلاً تُتخطى.
  /// إن تعذّر فحص الإصدار (ملف تالف مثلاً) يُتخطى النسخ ويتولى
  /// openDatabase إظهار الخطأ الحقيقي؛ أما إن فشل النسخ نفسه
  /// (قرص ممتلئ مثلاً) فيُرمى الخطأ ولا يُفتح الملف — خير من ترحيل
  /// بلا نسخة احتياطية.
  Future<void> _backupBeforeUpgradeIfNeeded(String resolved) async {
    if (resolved == ':memory:') {
      return;
    }
    final File file = File(resolved);
    if (!await file.exists()) {
      return;
    }
    int version;
    try {
      final Database probe = await databaseFactoryFfi.openDatabase(
        resolved,
        options: OpenDatabaseOptions(readOnly: true),
      );
      try {
        final List<Map<String, Object?>> rows =
            await probe.rawQuery('PRAGMA user_version');
        version = (rows.first.values.first as num).toInt();
      } finally {
        await probe.close();
      }
    } catch (_) {
      return;
    }
    if (version >= schemaVersion) {
      return;
    }
    final DateTime now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    String three(int v) => v.toString().padLeft(3, '0');
    final String stamp = '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}-'
        '${three(now.millisecond)}';
    final String backupPath = '$resolved-backup-v$version-$stamp.db';
    await file.copy(backupPath);
  }

  Future<bool> _columnExists(
    DatabaseExecutor db,
    String table,
    String column,
  ) async {
    final List<Map<String, Object?>> rows =
        await db.rawQuery('PRAGMA table_info($table)');
    return rows.any((Map<String, Object?> row) => row['name'] == column);
  }

  /// الترحيل v1 → v2: إضافة فقط، بلا حذف لأي جدول أو عمود أو صف.
  /// آمن ضد التشغيل المكرر حيثما كان رخيصاً: جداول وفهارس
  /// بـ IF NOT EXISTS، وأعمدة بعد فحص PRAGMA، وبذور بعد SELECT أولاً،
  /// وتعبئة خلفية (backfill) لحركات الصندوق فقط إن كان جدول
  /// cash_movements فارغاً.
  Future<void> _migrateV1ToV2(DatabaseExecutor db) async {
    // --- جداول جديدة ---
    await db.execute(
      'CREATE TABLE IF NOT EXISTS cash_accounts('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT UNIQUE NOT NULL, '
      "type TEXT NOT NULL CHECK(type IN ('cash','bank')), "
      'currency TEXT NOT NULL, '
      'opening_balance_minor INTEGER NOT NULL DEFAULT 0, '
      'is_default INTEGER NOT NULL DEFAULT 0, '
      'created_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS cash_movements('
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
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS cheques('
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
    );

    // --- أعمدة جديدة (بعد فحص وجودها) ---
    if (!await _columnExists(db, 'users', 'pin_hash')) {
      await db.execute('ALTER TABLE users ADD COLUMN pin_hash TEXT');
    }
    if (!await _columnExists(db, 'users', 'pin_salt')) {
      await db.execute('ALTER TABLE users ADD COLUMN pin_salt TEXT');
    }
    if (!await _columnExists(db, 'sales_invoices', 'due_date')) {
      await db.execute('ALTER TABLE sales_invoices ADD COLUMN due_date TEXT');
    }
    if (!await _columnExists(db, 'purchase_invoices', 'due_date')) {
      await db
          .execute('ALTER TABLE purchase_invoices ADD COLUMN due_date TEXT');
    }
    if (!await _columnExists(db, 'payments', 'cash_account_id')) {
      await db
          .execute('ALTER TABLE payments ADD COLUMN cash_account_id INTEGER');
    }
    if (!await _columnExists(db, 'expenses', 'cash_account_id')) {
      await db
          .execute('ALTER TABLE expenses ADD COLUMN cash_account_id INTEGER');
    }

    // --- فهارس جديدة ---
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cash_movements_account_date '
      'ON cash_movements(cash_account_id, date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cash_movements_ref '
      'ON cash_movements(ref_type, ref_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cheques_status_due '
      'ON cheques(status, due_date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cheques_party '
      'ON cheques(party_type, party_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_cheques_due ON cheques(due_date)',
    );

    // --- بذرة الأدوار (فقط إن لم تكن موجودة؛ جدول roles بلا UNIQUE
    // على name، لذا يُفحص بـ SELECT أولاً) ---
    const Map<String, String> roles = <String, String>{
      'admin': '*',
      'accountant':
          'sales.view,sales.create,sales.return,purchases.view,'
          'purchases.create,purchases.return,items.view,stock.view,'
          'stock.transfer,customers.view,customers.manage,'
          'customers.collect,suppliers.view,suppliers.manage,'
          'suppliers.pay,cash.view,cash.manage,cash.transfer,'
          'cheques.view,cheques.manage,collections.view,'
          'collections.collect,aging.view,reports.view',
      'cashier': 'sales.view,sales.create,customers.view,'
          'customers.collect,cash.view',
      'viewer': 'sales.view,purchases.view,items.view,stock.view,'
          'customers.view,suppliers.view,cash.view,cheques.view,'
          'collections.view,aging.view,reports.view',
    };
    for (final MapEntry<String, String> role in roles.entries) {
      final List<Map<String, Object?>> existing = await db.query(
        'roles',
        columns: <String>['id'],
        where: 'name = ?',
        whereArgs: <Object?>[role.key],
        limit: 1,
      );
      if (existing.isEmpty) {
        await db.insert('roles', <String, Object?>{
          'name': role.key,
          'permissions': role.value,
        });
      }
    }

    // --- الحساب النقدي الافتراضي ---
    final List<Map<String, Object?>> existingDefault = await db.query(
      'cash_accounts',
      columns: <String>['id'],
      where: 'is_default = 1',
      limit: 1,
    );
    late final int defaultAccountId;
    if (existingDefault.isEmpty) {
      final List<Map<String, Object?>> settings = await db.query(
        'settings',
        columns: <String>['value'],
        where: 'key = ?',
        whereArgs: <Object?>['base_currency'],
        limit: 1,
      );
      final String baseCurrency =
          settings.isEmpty ? 'SAR' : settings.first['value'] as String;
      defaultAccountId = await db.insert('cash_accounts', <String, Object?>{
        'name': 'الصندوق الرئيسي',
        'type': 'cash',
        'currency': baseCurrency,
        'opening_balance_minor': 0,
        'is_default': 1,
        'created_at': todayIsoString(),
      });
    } else {
      defaultAccountId = existingDefault.first['id'] as int;
    }

    // --- تعبئة خلفية لحركات الصندوق عن أموال ما قبل v2 ---
    // تُنفَّذ فقط إن كان الجدول فارغاً، حتى لا تتكرر عند تشغيل
    // مكرر للترحيل.
    final List<Map<String, Object?>> movementCount = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM cash_movements',
    );
    if ((movementCount.first['c'] as num).toInt() == 0) {
      await db.execute(
        'INSERT INTO cash_movements(cash_account_id, date, direction, '
        'amount_minor, currency, exchange_rate, type, ref_type, ref_id, '
        'notes) SELECT ?, date, ?, paid_minor, currency, exchange_rate, '
        "?, 'sales_invoice', id, NULL FROM sales_invoices "
        'WHERE paid_minor > 0',
        <Object?>[defaultAccountId, 'in', 'sale_paid'],
      );
      await db.execute(
        'INSERT INTO cash_movements(cash_account_id, date, direction, '
        'amount_minor, currency, exchange_rate, type, ref_type, ref_id, '
        'notes) SELECT ?, date, ?, paid_minor, currency, exchange_rate, '
        "?, 'purchase_invoice', id, NULL FROM purchase_invoices "
        'WHERE paid_minor > 0',
        <Object?>[defaultAccountId, 'out', 'purchase_paid'],
      );
      await db.execute(
        'INSERT INTO cash_movements(cash_account_id, date, direction, '
        'amount_minor, currency, exchange_rate, type, ref_type, ref_id, '
        'notes) SELECT ?, date, CASE WHEN party_type = ? THEN ? ELSE ? '
        'END, amount_minor, currency, exchange_rate, ?, ?, id, NULL '
        'FROM payments',
        <Object?>[
          defaultAccountId,
          'customer',
          'in',
          'out',
          'payment',
          'payment',
        ],
      );
      await db.execute(
        'INSERT INTO cash_movements(cash_account_id, date, direction, '
        'amount_minor, currency, exchange_rate, type, ref_type, ref_id, '
        'notes) SELECT ?, date, ?, amount_minor, currency, exchange_rate, '
        "?, 'expense', id, NULL FROM expenses",
        <Object?>[defaultAccountId, 'out', 'expense'],
      );
    }
    // ربط الدفعات والمصروفات السابقة بالحساب الافتراضي (فقط الفارغة).
    await db.rawUpdate(
      'UPDATE payments SET cash_account_id = ? '
      'WHERE cash_account_id IS NULL',
      <Object?>[defaultAccountId],
    );
    await db.rawUpdate(
      'UPDATE expenses SET cash_account_id = ? '
      'WHERE cash_account_id IS NULL',
      <Object?>[defaultAccountId],
    );
  }

  /// إضافة صلاحية (أو أكثر) إلى دور بالاسم، فقط إن كان الرمز غائباً
  /// عن سلسلة صلاحياته. لا يُنشئ الدور إن لم يكن موجوداً، ولا يمسّ
  /// دور admin ('*' تعني كل الصلاحيات أصلاً).
  Future<void> _addRolePermissions(
    DatabaseExecutor db,
    String roleName,
    List<String> tokens,
  ) async {
    final List<Map<String, Object?>> rows = await db.query(
      'roles',
      columns: <String>['id', 'permissions'],
      where: 'name = ?',
      whereArgs: <Object?>[roleName],
      limit: 1,
    );
    if (rows.isEmpty) {
      return;
    }
    final String current = rows.first['permissions'] as String;
    final List<String> parts = current.isEmpty
        ? <String>[]
        : current.split(',');
    bool changed = false;
    for (final String token in tokens) {
      if (!parts.contains(token)) {
        parts.add(token);
        changed = true;
      }
    }
    if (changed) {
      await db.update(
        'roles',
        <String, Object?>{'permissions': parts.join(',')},
        where: 'id = ?',
        whereArgs: <Object?>[rows.first['id'] as int],
      );
    }
  }

  /// الترحيل v2 → v3: إضافة فقط، بلا حذف لأي جدول أو عمود أو صف.
  /// آمن ضد التشغيل المكرر: أعمدة بعد فحص PRAGMA، وبذور بعد SELECT
  /// أولاً، وفهارس بـ IF NOT EXISTS، وصلاحيات الأدوار تُضاف فقط إن
  /// كان الرمز غائباً.
  /// ملاحظة: سلاسل بذرة الأدوار داخل _migrateV1ToV2 لم تُغيَّر عمداً،
  /// لأن test/migration_test.dart يثبتها حرفياً؛ الترحيل هنا هو الذي
  /// يضيف صلاحيات المرحلة 3، ويعمل أيضاً في _onCreate بعد
  /// _migrateV1ToV2، فتنتهي القاعدة الجديدة والمرحَّلة إلى الحالة
  /// نفسها.
  Future<void> _migrateV2ToV3(DatabaseExecutor db) async {
    // --- أعمدة جديدة (بعد فحص وجودها) ---
    if (!await _columnExists(db, 'sales_invoices', 'tax_minor')) {
      await db.execute(
        'ALTER TABLE sales_invoices '
        'ADD COLUMN tax_minor INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!await _columnExists(db, 'purchase_invoices', 'tax_minor')) {
      await db.execute(
        'ALTER TABLE purchase_invoices '
        'ADD COLUMN tax_minor INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (!await _columnExists(db, 'items', 'reorder_point')) {
      await db.execute(
        'ALTER TABLE items '
        'ADD COLUMN reorder_point REAL NOT NULL DEFAULT 0',
      );
    }

    // --- بذرة إعدادات المرحلة 3 (فقط إن كانت غائبة) ---
    const Map<String, String> newSettings = <String, String>{
      'tax_rate': '0',
      'decimal_places': '2',
      'opening_capital_minor': '0',
    };
    for (final MapEntry<String, String> setting in newSettings.entries) {
      final List<Map<String, Object?>> existing = await db.query(
        'settings',
        columns: <String>['key'],
        where: 'key = ?',
        whereArgs: <Object?>[setting.key],
        limit: 1,
      );
      if (existing.isEmpty) {
        await db.insert('settings', <String, Object?>{
          'key': setting.key,
          'value': setting.value,
        });
      }
    }

    // --- فهارس جديدة ---
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_expenses_date '
      'ON expenses(date DESC, id DESC)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_expenses_category '
      'ON expenses(category)',
    );

    // --- صلاحيات الأدوار: المصروفات (والتقارير حيث غائبة) ---
    await _addRolePermissions(db, 'accountant', <String>[
      'expenses.view',
      'expenses.manage',
      'reports.view',
    ]);
    await _addRolePermissions(db, 'cashier', <String>['expenses.view']);
    await _addRolePermissions(db, 'viewer', <String>[
      'expenses.view',
      'reports.view',
    ]);
  }

  Future<void> _seed(Database db) async {
    final String today = todayIsoString();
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
    // أسعار صرف أولية افتراضية — يجب على المستخدم التحقق منها في
    // الإعدادات (rates_verified = '0' حتى يفعل).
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
    await db.insert('settings', <String, Object?>{
      'key': 'tax_rate',
      'value': '0',
    });
    await db.insert('settings', <String, Object?>{
      'key': 'decimal_places',
      'value': '2',
    });
    await db.insert('settings', <String, Object?>{
      'key': 'opening_capital_minor',
      'value': '0',
    });
  }
}
