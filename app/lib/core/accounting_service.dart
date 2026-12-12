// منطق العمل المحاسبي — Dart خالص + sqflite_common_ffi، بلا أي اعتماد
// على Flutter حتى تعمل الاختبارات على VM.
// القواعد الصارمة:
// - كل فاتورة معتمدة تؤثر في المخزون والأرصدة داخل معاملة واحدة.
// - لا حذف لفاتورة معتمدة — الإلغاء بمرتجع فقط.
// - الأرصدة والمخزون محسوبة دائماً من الفواتير والمدفوعات والحركات،
//   ولا تُحرَّر يدوياً.
// - المبالغ مخزّنة بعملتها ووحداتها الصغرى؛ سعر الصرف هو كم وحدة من
//   العملة الأساسية تشتريها وحدة واحدة من عملة القيد (SAR = ‏1.0).
//   الرصيد المُرجَع دائماً بالوحدات الصغرى للعملة الأساسية.
// - رصيد العميل = مجموع فواتير البيع − مرتجعات البيع − المدفوع عند
//   الفواتير − الدفعات. ورصيد المورّد بالمثل مع فواتير الشراء.

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'database.dart';
import 'money.dart';
import 'permissions.dart';
import 'pin.dart';

part 'cash.dart';
part 'cheques.dart';
part 'collections_aging.dart';
part 'reports.dart';
part 'users.dart';

/// سطر فاتورة كما يُدخله المستخدم (قبل التحويل إلى الوحدات الأساسية).
class InvoiceLineInput {
  const InvoiceLineInput({
    required this.itemId,
    required this.unit,
    required this.qty,
    required this.unitPriceMinor,
    this.batchId,
  });

  /// الصنف.
  final int itemId;

  /// الوحدة المكتوبة في السطر (مثال: 'كرتون').
  final String unit;

  /// الكمية بالوحدة المكتوبة.
  final double qty;

  /// سعر الوحدة الواحدة (بالوحدة المكتوبة) بالوحدات الصغرى لعملة الفاتورة.
  final int unitPriceMinor;

  /// دفعة محددة للصرف منها؛ null تعني الصرف بنظام FEFO
  /// (الأقرب انتهاءً أولاً).
  final int? batchId;
}

/// نتيجة إنشاء فاتورة.
class InvoiceResult {
  const InvoiceResult({
    required this.invoiceId,
    required this.totalMinor,
    required this.taxMinor,
    required this.creditLimitExceeded,
  });

  /// رقم الفاتورة المنشأة.
  final int invoiceId;

  /// إجمالي الفاتورة بالوحدات الصغرى لعملتها.
  final int totalMinor;

  /// ضريبة الفاتورة بالوحدات الصغرى لعملتها (0 إن لم تُحسب ضريبة).
  final int taxMinor;

  /// true إن تجاوز رصيد العميل الجديد حد الائتمان (لا يُرمى استثناء،
  /// بل يُبلَّغ فقط؛ حد 0 يعني بلا حد).
  final bool creditLimitExceeded;
}

/// خدمة المحاسبة والمخزون — كل العمليات الكتابية داخل معاملة واحدة
/// وتكتب سطراً في سجل التدقيق (audit_log).
class AccountingService {
  AccountingService(this._db);

  final AppDatabase _db;

  Database get _database => _db.db;

  /// اسم الفاعل الحالي في سجل التدقيق (يُضبط عند تسجيل الدخول).
  String actorName = 'admin';

  /// ضبط اسم الفاعل الحالي في سجل التدقيق.
  void setActor(String name) {
    actorName = name;
  }

  // ---------- أدوات داخلية ----------

  Future<void> _audit(
    DatabaseExecutor ex,
    String action,
    String entity,
    int entityId, [
    String? details,
  ]) async {
    await ex.insert('audit_log', <String, Object?>{
      'actor': actorName,
      'action': action,
      'entity': entity,
      'entity_id': entityId,
      'details': details,
      'created_at': todayIsoString(),
    });
  }

  /// رقم الحساب النقدي الافتراضي؛ يرمي [StateError] إن لم يوجد.
  Future<int> _defaultCashAccountId(DatabaseExecutor ex) async {
    final List<Map<String, Object?>> rows = await ex.query(
      'cash_accounts',
      columns: <String>['id'],
      where: 'is_default = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('No default cash account found');
    }
    return rows.first['id'] as int;
  }

  /// قيد حركة صندوق/بنك واحدة. يتحقق من الاتجاه ('in'/'out')
  /// ومن أن المبلغ موجب.
  Future<void> _postCashMovement(
    DatabaseExecutor ex, {
    required int cashAccountId,
    required String date,
    required String direction,
    required int amountMinor,
    required String currency,
    required double exchangeRate,
    required String type,
    String? refType,
    int? refId,
    String? notes,
  }) async {
    if (direction != 'in' && direction != 'out') {
      throw ArgumentError("direction must be 'in' or 'out'");
    }
    if (amountMinor <= 0) {
      throw ArgumentError('amountMinor must be positive');
    }
    await ex.insert('cash_movements', <String, Object?>{
      'cash_account_id': cashAccountId,
      'date': date,
      'direction': direction,
      'amount_minor': amountMinor,
      'currency': currency,
      'exchange_rate': exchangeRate,
      'type': type,
      'ref_type': refType,
      'ref_id': refId,
      'notes': notes,
    });
  }

  /// نمط LIKE للبحث ببداية النص مع هروب محارف البدل (%, _) وشرطة
  /// الهروب نفسها، حتى يبقى البحث مستخدماً فهرس الاسم/الباركود ولا
  /// يتحول إلى مسح كامل. البحث هنا ببداية الاسم (بادئة) عمداً:
  /// LIKE '%نص%' لا يستطيع استخدام أي فهرس.
  static String likePrefixPattern(String query) {
    final String escaped = query
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    return '$escaped%';
  }

  /// معامل تحويل وحدة إلى الوحدة الأساسية للصنف.
  /// الوحدة الأساسية معاملها 1 حتى لو لم تُسجَّل في item_units.
  Future<double> _factorFor(
    DatabaseExecutor ex,
    int itemId,
    String unit,
  ) async {
    final List<Map<String, Object?>> items = await ex.query(
      'items',
      columns: <String>['base_unit'],
      where: 'id = ?',
      whereArgs: <Object?>[itemId],
    );
    if (items.isEmpty) {
      throw ArgumentError('Item not found: $itemId');
    }
    if (unit == items.first['base_unit'] as String) {
      return 1.0;
    }
    final List<Map<String, Object?>> rows = await ex.query(
      'item_units',
      columns: <String>['factor_to_base'],
      where: 'item_id = ? AND unit = ?',
      whereArgs: <Object?>[itemId, unit],
    );
    if (rows.isEmpty) {
      throw ArgumentError('Unknown unit "$unit" for item $itemId');
    }
    return (rows.first['factor_to_base'] as num).toDouble();
  }

  /// الرصيد المتبقي في دفعة = مجموع حركاتها في stock_moves.
  Future<double> _batchRemaining(DatabaseExecutor ex, int batchId) async {
    final List<Map<String, Object?>> rows = await ex.rawQuery(
      'SELECT COALESCE(SUM(qty_base), 0) AS remaining FROM stock_moves '
      'WHERE batch_id = ?',
      <Object?>[batchId],
    );
    return (rows.first['remaining'] as num).toDouble();
  }

  /// دفعات صنف في مستودع مرتبة FEFO: الأقرب انتهاءً أولاً، ثم الدفعات
  /// بلا تاريخ انتهاء، ثم الأقدم إنشاءً.
  Future<List<Map<String, Object?>>> _batchesFefo(
    DatabaseExecutor ex,
    int itemId,
    int warehouseId,
  ) async {
    return ex.rawQuery(
      'SELECT b.id AS id, b.expiry_date AS expiry_date, '
      'b.cost_minor_per_base AS cost_minor_per_base, '
      'COALESCE(SUM(m.qty_base), 0) AS remaining '
      'FROM item_batches b '
      'LEFT JOIN stock_moves m ON m.batch_id = b.id '
      'WHERE b.item_id = ? AND b.warehouse_id = ? '
      'GROUP BY b.id HAVING remaining > 0 '
      'ORDER BY CASE WHEN b.expiry_date IS NULL THEN 1 ELSE 0 END, '
      'b.expiry_date ASC, b.created_at ASC, b.id ASC',
      <Object?>[itemId, warehouseId],
    );
  }

  /// صرف كمية (بالوحدات الأساسية) من مستودع بنظام FEFO وكتابة حركات
  /// خروج. يرمي [StateError] برسالة 'insufficient stock' عند نقص الرصيد.
  /// يُرجع قائمة (batchId, qty, costMinorPerBase) للمستهلك.
  Future<List<({int batchId, double qty, int costMinorPerBase})>>
      _consumeStock(
    DatabaseExecutor ex, {
    required int itemId,
    required int warehouseId,
    required double qtyBase,
    required String refType,
    required int refId,
    required String date,
    int? onlyBatchId,
  }) async {
    final List<({int batchId, double qty, int costMinorPerBase})> consumed =
        <({int batchId, double qty, int costMinorPerBase})>[];
    double left = qtyBase;
    if (onlyBatchId != null) {
      final List<Map<String, Object?>> batch = await ex.query(
        'item_batches',
        columns: <String>['cost_minor_per_base', 'warehouse_id'],
        where: 'id = ?',
        whereArgs: <Object?>[onlyBatchId],
      );
      if (batch.isEmpty) {
        throw ArgumentError('Batch not found: $onlyBatchId');
      }
      if (batch.first['warehouse_id'] as int != warehouseId) {
        throw ArgumentError(
          'Batch $onlyBatchId is not in warehouse $warehouseId',
        );
      }
      final double remaining = await _batchRemaining(ex, onlyBatchId);
      if (remaining + 1e-9 < qtyBase) {
        throw StateError('insufficient stock');
      }
      final int cost = batch.first['cost_minor_per_base'] as int;
      consumed.add((batchId: onlyBatchId, qty: qtyBase, costMinorPerBase: cost));
    } else {
      final List<Map<String, Object?>> batches =
          await _batchesFefo(ex, itemId, warehouseId);
      for (final Map<String, Object?> batch in batches) {
        if (left <= 1e-9) {
          break;
        }
        final double remaining = (batch['remaining'] as num).toDouble();
        final double take = remaining < left ? remaining : left;
        consumed.add((
          batchId: batch['id'] as int,
          qty: take,
          costMinorPerBase: batch['cost_minor_per_base'] as int,
        ));
        left -= take;
      }
      if (left > 1e-9) {
        throw StateError('insufficient stock');
      }
    }
    for (final chunk in consumed) {
      await ex.insert('stock_moves', <String, Object?>{
        'item_id': itemId,
        'batch_id': chunk.batchId,
        'warehouse_id': warehouseId,
        'type': 'out',
        'qty_base': -chunk.qty,
        'ref_type': refType,
        'ref_id': refId,
        'date': date,
        'cost_minor_per_base': chunk.costMinorPerBase,
      });
    }
    return consumed;
  }

  /// إدخال كمية إلى مستودع بدفعة جديدة تحمل نفس تاريخ الانتهاء والتكلفة.
  Future<int> _receiveIntoBatch(
    DatabaseExecutor ex, {
    required int itemId,
    required int warehouseId,
    String? expiryDate,
    required double qtyBase,
    required int costMinorPerBase,
    required String refType,
    required int refId,
    required String date,
  }) async {
    final int batchId = await ex.insert('item_batches', <String, Object?>{
      'item_id': itemId,
      'warehouse_id': warehouseId,
      'expiry_date': expiryDate,
      'qty_base': qtyBase,
      'cost_minor_per_base': costMinorPerBase,
      'created_at': date,
    });
    await ex.insert('stock_moves', <String, Object?>{
      'item_id': itemId,
      'batch_id': batchId,
      'warehouse_id': warehouseId,
      'type': 'in',
      'qty_base': qtyBase,
      'ref_type': refType,
      'ref_id': refId,
      'date': date,
      'cost_minor_per_base': costMinorPerBase,
    });
    return batchId;
  }

  Future<int> _customerBalanceTx(DatabaseExecutor ex, int customerId) async {
    final List<Map<String, Object?>> sales = await ex.rawQuery(
      'SELECT COALESCE(SUM(total_minor * exchange_rate), 0) AS v '
      'FROM sales_invoices WHERE customer_id = ?',
      <Object?>[customerId],
    );
    final List<Map<String, Object?>> salesPaid = await ex.rawQuery(
      'SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) AS v '
      'FROM sales_invoices WHERE customer_id = ?',
      <Object?>[customerId],
    );
    final List<Map<String, Object?>> returns = await ex.rawQuery(
      'SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) AS v '
      'FROM sales_returns r '
      'JOIN sales_invoices i ON i.id = r.invoice_id '
      'WHERE i.customer_id = ?',
      <Object?>[customerId],
    );
    final List<Map<String, Object?>> payments = await ex.rawQuery(
      'SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) AS v '
      'FROM payments WHERE party_type = ? AND party_id = ?',
      <Object?>['customer', customerId],
    );
    final double total = (sales.first['v'] as num).toDouble();
    final double paid = (salesPaid.first['v'] as num).toDouble();
    final double returned = (returns.first['v'] as num).toDouble();
    final double payed = (payments.first['v'] as num).toDouble();
    return (total - returned - paid - payed).round();
  }

  Future<int> _supplierBalanceTx(DatabaseExecutor ex, int supplierId) async {
    final List<Map<String, Object?>> purchases = await ex.rawQuery(
      'SELECT COALESCE(SUM(total_minor * exchange_rate), 0) AS v '
      'FROM purchase_invoices WHERE supplier_id = ?',
      <Object?>[supplierId],
    );
    final List<Map<String, Object?>> purchasesPaid = await ex.rawQuery(
      'SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) AS v '
      'FROM purchase_invoices WHERE supplier_id = ?',
      <Object?>[supplierId],
    );
    final List<Map<String, Object?>> returns = await ex.rawQuery(
      'SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) AS v '
      'FROM purchase_returns r '
      'JOIN purchase_invoices i ON i.id = r.invoice_id '
      'WHERE i.supplier_id = ?',
      <Object?>[supplierId],
    );
    final List<Map<String, Object?>> payments = await ex.rawQuery(
      'SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) AS v '
      'FROM payments WHERE party_type = ? AND party_id = ?',
      <Object?>['supplier', supplierId],
    );
    final double total = (purchases.first['v'] as num).toDouble();
    final double paid = (purchasesPaid.first['v'] as num).toDouble();
    final double returned = (returns.first['v'] as num).toDouble();
    final double payed = (payments.first['v'] as num).toDouble();
    return (total - returned - paid - payed).round();
  }

  // ---------- الأصناف والوحدات والدفعات ----------

  /// إنشاء صنف جديد، ويُرجع رقمه.
  Future<int> createItem({
    required String name,
    String? barcode,
    required String category,
    required String baseUnit,
    double minStock = 0,
    bool hasExpiry = false,
    double reorderPoint = 0,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Item name must not be empty');
    }
    if (category.trim().isEmpty) {
      throw ArgumentError('Item category must not be empty');
    }
    if (baseUnit.trim().isEmpty) {
      throw ArgumentError('Item base unit must not be empty');
    }
    if (minStock < 0) {
      throw ArgumentError('minStock must not be negative');
    }
    if (reorderPoint < 0) {
      throw ArgumentError('reorderPoint must not be negative');
    }
    final int id = await _database.transaction((Transaction txn) async {
      final int itemId = await txn.insert('items', <String, Object?>{
        'name': name.trim(),
        'barcode': barcode,
        'category': category.trim(),
        'base_unit': baseUnit.trim(),
        'min_stock': minStock,
        'has_expiry': hasExpiry ? 1 : 0,
        'reorder_point': reorderPoint,
      });
      await _audit(txn, 'create', 'item', itemId, name.trim());
      return itemId;
    });
    return id;
  }

  /// ضبط نقطة إعادة الطلب لصنف. يرمي [ArgumentError] إن كانت النقطة
  /// سالبة أو لم يوجد الصنف.
  Future<void> setReorderPoint(int itemId, double point) async {
    if (point < 0) {
      throw ArgumentError('reorderPoint must not be negative');
    }
    final int changed = await _database.update(
      'items',
      <String, Object?>{'reorder_point': point},
      where: 'id = ?',
      whereArgs: <Object?>[itemId],
    );
    if (changed == 0) {
      throw ArgumentError('Item not found: $itemId');
    }
  }

  /// الأصناف التي رصيدها الإجمالي أقل من نقطة إعادة طلبها (والنقطة
  /// موجبة). كل عنصر: {item_id, name, total_qty, reorder_point,
  /// min_stock}. التجميع على stock_moves بفهرس (item_id).
  Future<List<Map<String, Object?>>> reorderAlerts({
    int limit = 100,
  }) async {
    return _database.rawQuery(
      'SELECT i.id AS item_id, i.name AS name, '
      'COALESCE(SUM(s.qty_base), 0) AS total_qty, '
      'i.reorder_point AS reorder_point, i.min_stock AS min_stock '
      'FROM items i LEFT JOIN stock_moves s ON s.item_id = i.id '
      'GROUP BY i.id '
      'HAVING total_qty <= i.reorder_point AND i.reorder_point > 0 '
      'ORDER BY i.name ASC LIMIT ?',
      <Object?>[limit],
    );
  }

  /// إضافة وحدة قياس لصنف مع معامل التحويل وأسعار الشراء والبيع.
  Future<void> addUnit({
    required int itemId,
    required String unit,
    required double factorToBase,
    required int buyPriceMinor,
    required int sellPriceMinor,
  }) async {
    if (unit.trim().isEmpty) {
      throw ArgumentError('Unit must not be empty');
    }
    if (factorToBase <= 0) {
      throw ArgumentError('factorToBase must be positive');
    }
    if (buyPriceMinor < 0 || sellPriceMinor < 0) {
      throw ArgumentError('Prices must not be negative');
    }
    await _database.transaction((Transaction txn) async {
      final int id = await txn.insert('item_units', <String, Object?>{
        'item_id': itemId,
        'unit': unit.trim(),
        'factor_to_base': factorToBase,
        'buy_price_minor': buyPriceMinor,
        'sell_price_minor': sellPriceMinor,
      });
      await _audit(txn, 'create', 'item_unit', id,
          'item $itemId unit ${unit.trim()}');
    });
  }

  /// إنشاء دفعة (استلام مخزون) وكتابة حركة دخول لها، ويُرجع رقم الدفعة.
  Future<int> createBatch({
    required int itemId,
    required int warehouseId,
    String? expiryDate,
    required double qtyBase,
    required int costMinorPerBase,
  }) async {
    if (qtyBase <= 0) {
      throw ArgumentError('qtyBase must be positive');
    }
    if (costMinorPerBase < 0) {
      throw ArgumentError('costMinorPerBase must not be negative');
    }
    final String date = todayIsoString();
    final int batchId =
        await _database.transaction((Transaction txn) async {
      final int id = await txn.insert('item_batches', <String, Object?>{
        'item_id': itemId,
        'warehouse_id': warehouseId,
        'expiry_date': expiryDate,
        'qty_base': qtyBase,
        'cost_minor_per_base': costMinorPerBase,
        'created_at': date,
      });
      await txn.insert('stock_moves', <String, Object?>{
        'item_id': itemId,
        'batch_id': id,
        'warehouse_id': warehouseId,
        'type': 'in',
        'qty_base': qtyBase,
        'ref_type': 'batch',
        'ref_id': id,
        'date': date,
        'cost_minor_per_base': costMinorPerBase,
      });
      await _audit(txn, 'create', 'item_batch', id, 'item $itemId');
      return id;
    });
    return batchId;
  }

  /// رصيد صنف في مستودع (بالوحدات الأساسية) من عرض stock_levels.
  Future<double> stockOf(int itemId, int warehouseId) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'stock_levels',
      columns: <String>['qty_base'],
      where: 'item_id = ? AND warehouse_id = ?',
      whereArgs: <Object?>[itemId, warehouseId],
    );
    if (rows.isEmpty) {
      return 0;
    }
    return (rows.first['qty_base'] as num).toDouble();
  }

  // ---------- العملاء والموردون والمستودعات ----------

  /// إنشاء عميل، ويُرجع رقمه.
  Future<int> createCustomer({
    required String name,
    String? phone,
    String? address,
    int creditLimitMinor = 0,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Customer name must not be empty');
    }
    if (creditLimitMinor < 0) {
      throw ArgumentError('creditLimitMinor must not be negative');
    }
    final int id = await _database.transaction((Transaction txn) async {
      final int customerId = await txn.insert('customers', <String, Object?>{
        'name': name.trim(),
        'phone': phone,
        'address': address,
        'credit_limit_minor': creditLimitMinor,
      });
      await _audit(txn, 'create', 'customer', customerId, name.trim());
      return customerId;
    });
    return id;
  }

  /// إنشاء مورّد، ويُرجع رقمه.
  Future<int> createSupplier({
    required String name,
    String? phone,
    String? address,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Supplier name must not be empty');
    }
    final int id = await _database.transaction((Transaction txn) async {
      final int supplierId = await txn.insert('suppliers', <String, Object?>{
        'name': name.trim(),
        'phone': phone,
        'address': address,
      });
      await _audit(txn, 'create', 'supplier', supplierId, name.trim());
      return supplierId;
    });
    return id;
  }

  /// إنشاء مستودع جديد (الفرع الافتراضي 1 = الفرع الرئيسي)، ويُرجع رقمه.
  Future<int> createWarehouse(String name, {int branchId = 1}) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Warehouse name must not be empty');
    }
    final int id = await _database.transaction((Transaction txn) async {
      final int warehouseId = await txn.insert('warehouses', <String, Object?>{
        'branch_id': branchId,
        'name': name.trim(),
      });
      await _audit(txn, 'create', 'warehouse', warehouseId, name.trim());
      return warehouseId;
    });
    return id;
  }

  // ---------- الأرصدة ----------

  /// رصيد عميل بالوحدات الصغرى للعملة الأساسية:
  /// فواتير البيع − مرتجعات البيع − المدفوع عند الفواتير − الدفعات.
  Future<int> customerBalanceMinor(int customerId) async {
    return _customerBalanceTx(_database, customerId);
  }

  /// رصيد مورّد بالوحدات الصغرى للعملة الأساسية:
  /// فواتير الشراء − مرتجعات الشراء − المدفوع عند الفواتير − الدفعات.
  Future<int> supplierBalanceMinor(int supplierId) async {
    return _supplierBalanceTx(_database, supplierId);
  }

  // ---------- فواتير البيع ----------

  /// إنشاء فاتورة بيع معتمدة في معاملة واحدة: إدخال الفاتورة وسطورها،
  /// وصرف المخزون بنظام FEFO، وكتابة سجل التدقيق.
  /// العميل النقدي (customerId = null) يجب أن يدفع الإجمالي كاملاً وإلا
  /// يُرمى [ArgumentError]؛ ونقص المخزون يرمي [StateError] برسالة
  /// 'insufficient stock'. تجاوز حد الائتمان يُبلَّغ في النتيجة ولا يُرمى.
  Future<InvoiceResult> createSalesInvoice({
    int? customerId,
    required int warehouseId,
    required String currency,
    required double exchangeRate,
    required List<InvoiceLineInput> lines,
    int discountMinor = 0,
    int paidMinor = 0,
    int transportCostMinor = 0,
    String? notes,
    int? cashAccountId,
    String? dueDate,
  }) async {
    if (lines.isEmpty) {
      throw ArgumentError('Invoice must have at least one line');
    }
    if (discountMinor < 0 || paidMinor < 0 || transportCostMinor < 0) {
      throw ArgumentError('discount, paid and transport must not be negative');
    }
    if (exchangeRate <= 0) {
      throw ArgumentError('exchangeRate must be positive');
    }
    final String date = todayIsoString();
    final InvoiceResult result =
        await _database.transaction((Transaction txn) async {
      int subtotal = 0;
      final List<
          ({
            InvoiceLineInput line,
            double qtyBase,
            int lineTotal,
            double factor,
          })> resolved = <({
        InvoiceLineInput line,
        double qtyBase,
        int lineTotal,
        double factor,
      })>[];
      for (final InvoiceLineInput line in lines) {
        if (line.qty <= 0) {
          throw ArgumentError('Line quantity must be positive');
        }
        if (line.unitPriceMinor < 0) {
          throw ArgumentError('Line unit price must not be negative');
        }
        final double factor =
            await _factorFor(txn, line.itemId, line.unit);
        final double qtyBase = line.qty * factor;
        final int lineTotal = (line.qty * line.unitPriceMinor).round();
        subtotal += lineTotal;
        resolved.add((
          line: line,
          qtyBase: qtyBase,
          lineTotal: lineTotal,
          factor: factor,
        ));
      }
      if (discountMinor > subtotal) {
        throw ArgumentError('Discount must not exceed the subtotal');
      }
      // الضريبة على (المجموع الفرعي − الخصم) بسعر الضريبة الحالي من
      // الإعدادات، وتُحسب داخل المعاملة نفسها حتى لا يتغير السعر
      // بين القراءة والحفظ.
      final double taxRate = await _taxRateTx(txn);
      final int taxMinor =
          ((subtotal - discountMinor) * taxRate / 100).round();
      final int total =
          subtotal - discountMinor + taxMinor + transportCostMinor;
      if (paidMinor > total) {
        throw ArgumentError('Paid amount must not exceed the total');
      }
      if (customerId == null && paidMinor != total) {
        throw ArgumentError(
          'Cash sale must be fully paid (paid == total)',
        );
      }
      final int invoiceId = await txn.insert('sales_invoices', <String, Object?>{
        'customer_id': customerId,
        'warehouse_id': warehouseId,
        'date': date,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'subtotal_minor': subtotal,
        'discount_minor': discountMinor,
        'transport_minor': transportCostMinor,
        'tax_minor': taxMinor,
        'total_minor': total,
        'paid_minor': paidMinor,
        'due_date': dueDate,
        'status': 'approved',
      });
      if (paidMinor > 0) {
        final int accountId =
            cashAccountId ?? await _defaultCashAccountId(txn);
        await _postCashMovement(
          txn,
          cashAccountId: accountId,
          date: date,
          direction: 'in',
          amountMinor: paidMinor,
          currency: currency,
          exchangeRate: exchangeRate,
          type: 'sale_paid',
          refType: 'sales_invoice',
          refId: invoiceId,
        );
      }
      for (final entry in resolved) {
        await txn.insert('sales_lines', <String, Object?>{
          'invoice_id': invoiceId,
          'item_id': entry.line.itemId,
          'batch_id': entry.line.batchId,
          'unit': entry.line.unit,
          'qty': entry.line.qty,
          'qty_base': entry.qtyBase,
          'unit_price_minor': entry.line.unitPriceMinor,
          'line_total_minor': entry.lineTotal,
        });
        await _consumeStock(
          txn,
          itemId: entry.line.itemId,
          warehouseId: warehouseId,
          qtyBase: entry.qtyBase,
          refType: 'sales_invoice',
          refId: invoiceId,
          date: date,
          onlyBatchId: entry.line.batchId,
        );
      }
      bool creditLimitExceeded = false;
      if (customerId != null) {
        final List<Map<String, Object?>> rows = await txn.query(
          'customers',
          columns: <String>['credit_limit_minor'],
          where: 'id = ?',
          whereArgs: <Object?>[customerId],
        );
        if (rows.isEmpty) {
          throw ArgumentError('Customer not found: $customerId');
        }
        final int limit = rows.first['credit_limit_minor'] as int;
        if (limit > 0) {
          final int newBalance =
              await _customerBalanceTx(txn, customerId);
          creditLimitExceeded = newBalance > limit;
        }
      }
      await _audit(txn, 'create', 'sales_invoice', invoiceId,
          notes ?? 'total $total $currency');
      return InvoiceResult(
        invoiceId: invoiceId,
        totalMinor: total,
        taxMinor: taxMinor,
        creditLimitExceeded: creditLimitExceeded,
      );
    });
    return result;
  }

  /// إنشاء فاتورة شراء معتمدة في معاملة واحدة: إدخال الفاتورة وسطورها،
  /// وإنشاء دفعة لكل سطر (بتاريخ الصلاحية [batchExpiryDate] إن أُعطي)
  /// وكتابة حركات دخول للمخزون.
  Future<InvoiceResult> createPurchaseInvoice({
    int? supplierId,
    required int warehouseId,
    required String currency,
    required double exchangeRate,
    required List<InvoiceLineInput> lines,
    int discountMinor = 0,
    int paidMinor = 0,
    int transportCostMinor = 0,
    String? notes,
    String? batchExpiryDate,
    int? cashAccountId,
    String? dueDate,
  }) async {
    if (lines.isEmpty) {
      throw ArgumentError('Invoice must have at least one line');
    }
    if (discountMinor < 0 || paidMinor < 0 || transportCostMinor < 0) {
      throw ArgumentError('discount, paid and transport must not be negative');
    }
    if (exchangeRate <= 0) {
      throw ArgumentError('exchangeRate must be positive');
    }
    final String date = todayIsoString();
    final InvoiceResult result =
        await _database.transaction((Transaction txn) async {
      int subtotal = 0;
      final List<
          ({
            InvoiceLineInput line,
            double qtyBase,
            int lineTotal,
            double factor,
          })> resolved = <({
        InvoiceLineInput line,
        double qtyBase,
        int lineTotal,
        double factor,
      })>[];
      for (final InvoiceLineInput line in lines) {
        if (line.qty <= 0) {
          throw ArgumentError('Line quantity must be positive');
        }
        if (line.unitPriceMinor < 0) {
          throw ArgumentError('Line unit price must not be negative');
        }
        final double factor =
            await _factorFor(txn, line.itemId, line.unit);
        final double qtyBase = line.qty * factor;
        final int lineTotal = (line.qty * line.unitPriceMinor).round();
        subtotal += lineTotal;
        resolved.add((
          line: line,
          qtyBase: qtyBase,
          lineTotal: lineTotal,
          factor: factor,
        ));
      }
      if (discountMinor > subtotal) {
        throw ArgumentError('Discount must not exceed the subtotal');
      }
      // الضريبة على (المجموع الفرعي − الخصم) بسعر الضريبة الحالي من
      // الإعدادات، وتُحسب داخل المعاملة نفسها حتى لا يتغير السعر
      // بين القراءة والحفظ.
      final double taxRate = await _taxRateTx(txn);
      final int taxMinor =
          ((subtotal - discountMinor) * taxRate / 100).round();
      final int total =
          subtotal - discountMinor + taxMinor + transportCostMinor;
      if (paidMinor > total) {
        throw ArgumentError('Paid amount must not exceed the total');
      }
      if (supplierId == null && paidMinor != total) {
        throw ArgumentError(
          'Cash purchase must be fully paid (paid == total)',
        );
      }
      final int invoiceId =
          await txn.insert('purchase_invoices', <String, Object?>{
        'supplier_id': supplierId,
        'warehouse_id': warehouseId,
        'date': date,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'subtotal_minor': subtotal,
        'discount_minor': discountMinor,
        'transport_minor': transportCostMinor,
        'tax_minor': taxMinor,
        'total_minor': total,
        'paid_minor': paidMinor,
        'due_date': dueDate,
        'status': 'approved',
      });
      if (paidMinor > 0) {
        final int accountId =
            cashAccountId ?? await _defaultCashAccountId(txn);
        await _postCashMovement(
          txn,
          cashAccountId: accountId,
          date: date,
          direction: 'out',
          amountMinor: paidMinor,
          currency: currency,
          exchangeRate: exchangeRate,
          type: 'purchase_paid',
          refType: 'purchase_invoice',
          refId: invoiceId,
        );
      }
      for (final entry in resolved) {
        final int costPerBase =
            (entry.line.unitPriceMinor / entry.factor).round();
        final int batchId = await _receiveIntoBatch(
          txn,
          itemId: entry.line.itemId,
          warehouseId: warehouseId,
          expiryDate: batchExpiryDate,
          qtyBase: entry.qtyBase,
          costMinorPerBase: costPerBase,
          refType: 'purchase',
          refId: invoiceId,
          date: date,
        );
        await txn.insert('purchase_lines', <String, Object?>{
          'invoice_id': invoiceId,
          'item_id': entry.line.itemId,
          'batch_id': batchId,
          'unit': entry.line.unit,
          'qty': entry.line.qty,
          'qty_base': entry.qtyBase,
          'unit_price_minor': entry.line.unitPriceMinor,
          'line_total_minor': entry.lineTotal,
        });
      }
      await _audit(txn, 'create', 'purchase_invoice', invoiceId,
          notes ?? 'total $total $currency');
      return InvoiceResult(
        invoiceId: invoiceId,
        totalMinor: total,
        taxMinor: taxMinor,
        creditLimitExceeded: false,
      );
    });
    return result;
  }

  // ---------- المرتجعات ----------

  /// مرتجع بيع: يعيد المخزون (حركة دخول) ويُخفّض رصيد العميل عبر جدول
  /// المرتجعات. الكمية المرتجعة لكل صنف يجب ألا تتجاوز المباع منه في
  /// الفاتورة الأصلية ناقص ما سبق إرجاعه. يُرجع رقم المرتجع.
  Future<int> salesReturn({
    required int invoiceId,
    required List<InvoiceLineInput> lines,
  }) async {
    if (lines.isEmpty) {
      throw ArgumentError('Return must have at least one line');
    }
    final String date = todayIsoString();
    final int returnId =
        await _database.transaction((Transaction txn) async {
      final List<Map<String, Object?>> invoices = await txn.query(
        'sales_invoices',
        where: 'id = ?',
        whereArgs: <Object?>[invoiceId],
      );
      if (invoices.isEmpty) {
        throw ArgumentError('Sales invoice not found: $invoiceId');
      }
      final int warehouseId = invoices.first['warehouse_id'] as int;
      int total = 0;
      final List<({InvoiceLineInput line, double qtyBase, int lineTotal, int? batchId})>
          resolved = <({InvoiceLineInput line, double qtyBase, int lineTotal, int? batchId})>[];
      for (final InvoiceLineInput line in lines) {
        if (line.qty <= 0) {
          throw ArgumentError('Return quantity must be positive');
        }
        if (line.unitPriceMinor < 0) {
          throw ArgumentError('Return unit price must not be negative');
        }
        final double factor =
            await _factorFor(txn, line.itemId, line.unit);
        final double qtyBase = line.qty * factor;
        final int lineTotal = (line.qty * line.unitPriceMinor).round();
        final List<Map<String, Object?>> sold = await txn.rawQuery(
          'SELECT COALESCE(SUM(qty_base), 0) AS v FROM sales_lines '
          'WHERE invoice_id = ? AND item_id = ?',
          <Object?>[invoiceId, line.itemId],
        );
        final List<Map<String, Object?>> alreadyReturned =
            await txn.rawQuery(
          'SELECT COALESCE(SUM(l.qty_base), 0) AS v '
          'FROM sales_return_lines l '
          'JOIN sales_returns r ON r.id = l.return_id '
          'WHERE r.invoice_id = ? AND l.item_id = ?',
          <Object?>[invoiceId, line.itemId],
        );
        final double soldQty = (sold.first['v'] as num).toDouble();
        final double returnedQty =
            (alreadyReturned.first['v'] as num).toDouble();
        if (qtyBase > soldQty - returnedQty + 1e-9) {
          throw ArgumentError(
            'Return quantity exceeds sold quantity for item ${line.itemId}',
          );
        }
        final List<Map<String, Object?>> originalLines = await txn.query(
          'sales_lines',
          columns: <String>['batch_id'],
          where: 'invoice_id = ? AND item_id = ?',
          whereArgs: <Object?>[invoiceId, line.itemId],
          limit: 1,
        );
        final int? batchId = originalLines.isEmpty
            ? null
            : originalLines.first['batch_id'] as int?;
        total += lineTotal;
        resolved.add((
          line: line,
          qtyBase: qtyBase,
          lineTotal: lineTotal,
          batchId: batchId,
        ));
      }
      final int id = await txn.insert('sales_returns', <String, Object?>{
        'invoice_id': invoiceId,
        'warehouse_id': warehouseId,
        'date': date,
        'total_minor': total,
      });
      for (final entry in resolved) {
        await txn.insert('sales_return_lines', <String, Object?>{
          'return_id': id,
          'item_id': entry.line.itemId,
          'batch_id': entry.batchId,
          'unit': entry.line.unit,
          'qty': entry.line.qty,
          'qty_base': entry.qtyBase,
          'unit_price_minor': entry.line.unitPriceMinor,
          'line_total_minor': entry.lineTotal,
        });
        await txn.insert('stock_moves', <String, Object?>{
          'item_id': entry.line.itemId,
          'batch_id': entry.batchId,
          'warehouse_id': warehouseId,
          'type': 'in',
          'qty_base': entry.qtyBase,
          'ref_type': 'sales_return',
          'ref_id': id,
          'date': date,
          'cost_minor_per_base': 0,
        });
      }
      await _audit(txn, 'create', 'sales_return', id,
          'invoice $invoiceId total $total');
      return id;
    });
    return returnId;
  }

  /// مرتجع شراء: يُخفّض المخزون (حركة خروج) ورصيد المورّد. الكمية
  /// المرتجعة يجب ألا تتجاوز المشترى منه ناقص ما سبق إرجاعه، ويجب توفر
  /// الرصيد في المخزون. يُرجع رقم المرتجع.
  Future<int> purchaseReturn({
    required int invoiceId,
    required List<InvoiceLineInput> lines,
  }) async {
    if (lines.isEmpty) {
      throw ArgumentError('Return must have at least one line');
    }
    final String date = todayIsoString();
    final int returnId =
        await _database.transaction((Transaction txn) async {
      final List<Map<String, Object?>> invoices = await txn.query(
        'purchase_invoices',
        where: 'id = ?',
        whereArgs: <Object?>[invoiceId],
      );
      if (invoices.isEmpty) {
        throw ArgumentError('Purchase invoice not found: $invoiceId');
      }
      final int warehouseId = invoices.first['warehouse_id'] as int;
      int total = 0;
      final List<({InvoiceLineInput line, double qtyBase, int lineTotal, int? batchId})>
          resolved = <({InvoiceLineInput line, double qtyBase, int lineTotal, int? batchId})>[];
      for (final InvoiceLineInput line in lines) {
        if (line.qty <= 0) {
          throw ArgumentError('Return quantity must be positive');
        }
        if (line.unitPriceMinor < 0) {
          throw ArgumentError('Return unit price must not be negative');
        }
        final double factor =
            await _factorFor(txn, line.itemId, line.unit);
        final double qtyBase = line.qty * factor;
        final int lineTotal = (line.qty * line.unitPriceMinor).round();
        final List<Map<String, Object?>> bought = await txn.rawQuery(
          'SELECT COALESCE(SUM(qty_base), 0) AS v FROM purchase_lines '
          'WHERE invoice_id = ? AND item_id = ?',
          <Object?>[invoiceId, line.itemId],
        );
        final List<Map<String, Object?>> alreadyReturned =
            await txn.rawQuery(
          'SELECT COALESCE(SUM(l.qty_base), 0) AS v '
          'FROM purchase_return_lines l '
          'JOIN purchase_returns r ON r.id = l.return_id '
          'WHERE r.invoice_id = ? AND l.item_id = ?',
          <Object?>[invoiceId, line.itemId],
        );
        final double boughtQty = (bought.first['v'] as num).toDouble();
        final double returnedQty =
            (alreadyReturned.first['v'] as num).toDouble();
        if (qtyBase > boughtQty - returnedQty + 1e-9) {
          throw ArgumentError(
            'Return quantity exceeds purchased quantity '
            'for item ${line.itemId}',
          );
        }
        final List<Map<String, Object?>> originalLines = await txn.query(
          'purchase_lines',
          columns: <String>['batch_id'],
          where: 'invoice_id = ? AND item_id = ?',
          whereArgs: <Object?>[invoiceId, line.itemId],
          limit: 1,
        );
        final int? batchId = originalLines.isEmpty
            ? null
            : originalLines.first['batch_id'] as int?;
        total += lineTotal;
        resolved.add((
          line: line,
          qtyBase: qtyBase,
          lineTotal: lineTotal,
          batchId: batchId,
        ));
      }
      final int id = await txn.insert('purchase_returns', <String, Object?>{
        'invoice_id': invoiceId,
        'warehouse_id': warehouseId,
        'date': date,
        'total_minor': total,
      });
      for (final entry in resolved) {
        await txn.insert('purchase_return_lines', <String, Object?>{
          'return_id': id,
          'item_id': entry.line.itemId,
          'batch_id': entry.batchId,
          'unit': entry.line.unit,
          'qty': entry.line.qty,
          'qty_base': entry.qtyBase,
          'unit_price_minor': entry.line.unitPriceMinor,
          'line_total_minor': entry.lineTotal,
        });
        await _consumeStock(
          txn,
          itemId: entry.line.itemId,
          warehouseId: warehouseId,
          qtyBase: entry.qtyBase,
          refType: 'purchase_return',
          refId: id,
          date: date,
          onlyBatchId: entry.batchId,
        );
      }
      await _audit(txn, 'create', 'purchase_return', id,
          'invoice $invoiceId total $total');
      return id;
    });
    return returnId;
  }

  // ---------- الدفعات والتحويلات والمصروفات ----------

  /// تسجيل دفعة: تحصيل من عميل (partyType = 'customer') أو سداد لمورّد
  /// (partyType = 'supplier'). يُرجع رقم الدفعة.
  Future<int> recordPayment({
    required String partyType,
    required int partyId,
    required int amountMinor,
    required String currency,
    required double exchangeRate,
    int? refInvoiceId,
    String method = 'نقد',
    int? cashAccountId,
  }) async {
    if (partyType != 'customer' && partyType != 'supplier') {
      throw ArgumentError('partyType must be customer or supplier');
    }
    if (amountMinor <= 0) {
      throw ArgumentError('amountMinor must be positive');
    }
    if (exchangeRate <= 0) {
      throw ArgumentError('exchangeRate must be positive');
    }
    final String date = todayIsoString();
    final int id = await _database.transaction((Transaction txn) async {
      final int accountId =
          cashAccountId ?? await _defaultCashAccountId(txn);
      final int paymentId = await txn.insert('payments', <String, Object?>{
        'party_type': partyType,
        'party_id': partyId,
        'date': date,
        'amount_minor': amountMinor,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'method': method,
        'ref_invoice_id': refInvoiceId,
        'cash_account_id': accountId,
      });
      await _postCashMovement(
        txn,
        cashAccountId: accountId,
        date: date,
        direction: partyType == 'customer' ? 'in' : 'out',
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: exchangeRate,
        type: 'payment',
        refType: 'payment',
        refId: paymentId,
      );
      await _audit(txn, 'create', 'payment', paymentId,
          '$partyType $partyId amount $amountMinor $currency');
      return paymentId;
    });
    return id;
  }

  /// تحويل مخزون بين مستودعين: خروج من المصدر ودخول إلى الوجهة بنفس
  /// التكلفة وتاريخ الانتهاء (دفعة جديدة في الوجهة لكل دفعة مصدر).
  /// إن كانت تكلفة النقل > 0 تُسجَّل مصروفاً بفئة 'نقل' بالعملة الأساسية.
  /// يرمي [ArgumentError] إن كان المصدر هو الوجهة، و[StateError] عند
  /// نقص الرصيد. يُرجع رقم التحويل.
  Future<int> createTransfer({
    required int fromWarehouseId,
    required int toWarehouseId,
    required int itemId,
    int? batchId,
    required double qtyBase,
    int transportCostMinor = 0,
  }) async {
    if (fromWarehouseId == toWarehouseId) {
      throw ArgumentError('Source and destination warehouses must differ');
    }
    if (qtyBase <= 0) {
      throw ArgumentError('qtyBase must be positive');
    }
    if (transportCostMinor < 0) {
      throw ArgumentError('transportCostMinor must not be negative');
    }
    final String date = todayIsoString();
    final int transferId =
        await _database.transaction((Transaction txn) async {
      final int id = await txn.insert('transfers', <String, Object?>{
        'from_warehouse_id': fromWarehouseId,
        'to_warehouse_id': toWarehouseId,
        'item_id': itemId,
        'batch_id': batchId,
        'qty_base': qtyBase,
        'date': date,
        'transport_minor': transportCostMinor,
        'notes': null,
      });
      // خروج من المصدر (مع التحقق من الرصيد) ودخول إلى الوجهة.
      String? expiryDate;
      if (batchId != null) {
        final List<Map<String, Object?>> rows = await txn.query(
          'item_batches',
          columns: <String>['expiry_date'],
          where: 'id = ?',
          whereArgs: <Object?>[batchId],
        );
        expiryDate =
            rows.isEmpty ? null : rows.first['expiry_date'] as String?;
      }
      final List<({int batchId, double qty, int costMinorPerBase})> consumed =
          await _consumeStock(
        txn,
        itemId: itemId,
        warehouseId: fromWarehouseId,
        qtyBase: qtyBase,
        refType: 'transfer',
        refId: id,
        date: date,
        onlyBatchId: batchId,
      );
      for (final chunk in consumed) {
        String? chunkExpiry = expiryDate;
        if (batchId == null) {
          final List<Map<String, Object?>> rows = await txn.query(
            'item_batches',
            columns: <String>['expiry_date'],
            where: 'id = ?',
            whereArgs: <Object?>[chunk.batchId],
          );
          chunkExpiry = rows.isEmpty
              ? null
              : rows.first['expiry_date'] as String?;
        }
        await _receiveIntoBatch(
          txn,
          itemId: itemId,
          warehouseId: toWarehouseId,
          expiryDate: chunkExpiry,
          qtyBase: chunk.qty,
          costMinorPerBase: chunk.costMinorPerBase,
          refType: 'transfer',
          refId: id,
          date: date,
        );
      }
      if (transportCostMinor > 0) {
        final List<Map<String, Object?>> settings = await txn.query(
          'settings',
          columns: <String>['value'],
          where: 'key = ?',
          whereArgs: <Object?>['base_currency'],
        );
        final String baseCurrency = settings.isEmpty
            ? 'SAR'
            : settings.first['value'] as String;
        final int defaultAccountId = await _defaultCashAccountId(txn);
        final int expenseId = await txn.insert('expenses', <String, Object?>{
          'category': 'نقل',
          'date': date,
          'amount_minor': transportCostMinor,
          'currency': baseCurrency,
          'exchange_rate': 1.0,
          'notes': 'تحويل رقم $id',
          'cash_account_id': defaultAccountId,
        });
        await _postCashMovement(
          txn,
          cashAccountId: defaultAccountId,
          date: date,
          direction: 'out',
          amountMinor: transportCostMinor,
          currency: baseCurrency,
          exchangeRate: 1.0,
          type: 'expense',
          refType: 'expense',
          refId: expenseId,
          notes: 'تحويل رقم $id',
        );
      }
      await _audit(txn, 'create', 'transfer', id,
          'item $itemId qty $qtyBase from $fromWarehouseId '
          'to $toWarehouseId');
      return id;
    });
    return transferId;
  }

  /// تسجيل مصروف بفئة (مثال: 'نقل'، 'إيجار'). يُرجع رقم المصروف.
  Future<int> recordExpense({
    required String category,
    required int amountMinor,
    required String currency,
    required double exchangeRate,
    String? notes,
    int? cashAccountId,
  }) async {
    if (category.trim().isEmpty) {
      throw ArgumentError('Expense category must not be empty');
    }
    if (amountMinor <= 0) {
      throw ArgumentError('amountMinor must be positive');
    }
    if (exchangeRate <= 0) {
      throw ArgumentError('exchangeRate must be positive');
    }
    final String date = todayIsoString();
    final int id = await _database.transaction((Transaction txn) async {
      final int accountId =
          cashAccountId ?? await _defaultCashAccountId(txn);
      final int expenseId = await txn.insert('expenses', <String, Object?>{
        'category': category.trim(),
        'date': date,
        'amount_minor': amountMinor,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'notes': notes,
        'cash_account_id': accountId,
      });
      await _postCashMovement(
        txn,
        cashAccountId: accountId,
        date: date,
        direction: 'out',
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: exchangeRate,
        type: 'expense',
        refType: 'expense',
        refId: expenseId,
        notes: notes,
      );
      await _audit(txn, 'create', 'expense', expenseId, category.trim());
      return expenseId;
    });
    return id;
  }

  /// صفحة من المصروفات (الأحدث أولاً) مع اسم الحساب النقدي من JOIN
  /// (cash_account_name)، مع فلترة اختيارية بالتاريخ والفئة.
  /// الترتيب يستخدم فهرس idx_expenses_date.
  Future<List<Map<String, Object?>>> listExpenses({
    int limit = 50,
    int offset = 0,
    String? from,
    String? to,
    String? category,
  }) async {
    final List<Object?> args = <Object?>[];
    final StringBuffer sql = StringBuffer(
      'SELECT e.*, a.name AS cash_account_name FROM expenses e '
      'LEFT JOIN cash_accounts a ON a.id = e.cash_account_id ',
    );
    final List<String> conditions = <String>[];
    if (from != null) {
      conditions.add('e.date >= ?');
      args.add(from);
    }
    if (to != null) {
      conditions.add('e.date <= ?');
      args.add(to);
    }
    if (category != null && category.trim().isNotEmpty) {
      conditions.add('e.category = ?');
      args.add(category.trim());
    }
    if (conditions.isNotEmpty) {
      sql.write('WHERE ${conditions.join(' AND ')} ');
    }
    sql.write('ORDER BY e.date DESC, e.id DESC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// فئات المصروفات المميزة غير الفارغة مرتبة أبجدياً.
  Future<List<String>> listExpenseCategories() async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT DISTINCT category FROM expenses '
      "WHERE category IS NOT NULL AND TRIM(category) <> '' "
      'ORDER BY category ASC',
    );
    return rows.map((Map<String, Object?> row) => row['category'] as String)
        .toList();
  }

  // ---------- التقارير والاستعلامات ----------

  /// رصيد الصندوق الإجمالي بالوحدات الصغرى للعملة الأساسية (v2):
  /// مجموع الأرصدة الافتتاحية للحسابات النقدية (مخزَّنة أصلاً
  /// بالعملة الأساسية) + حركات الصندوق (دخول موجبة، خروج سالبة،
  /// كل حركة محوَّلة بسعر صرف قيدها). كل مدفوعات الفواتير
  /// والتحصيلات والمصروفات تُسجَّل كحركات صندوق، فتطابق هذه
  /// الصيغة صيغة v1 القديمة على بيانات v1 المرحَّلة.
  Future<int> cashBalanceMinor() async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT '
      '(SELECT COALESCE(SUM(opening_balance_minor), 0) '
      ' FROM cash_accounts) '
      '+ (SELECT COALESCE(SUM(CASE WHEN direction = ? '
      ' THEN amount_minor * exchange_rate '
      ' ELSE -amount_minor * exchange_rate END), 0) '
      ' FROM cash_movements) AS v',
      <Object?>['in'],
    );
    return (rows.first['v'] as num).round();
  }

  /// إجماليات اليوم بالوحدات الصغرى للعملة الأساسية:
  /// {'sales': مبيعات اليوم، 'payments': تحصيلات اليوم}.
  Future<Map<String, int>> todayTotals() async {
    final String today = todayIsoString();
    final List<Map<String, Object?>> sales = await _database.rawQuery(
      'SELECT COALESCE(SUM(total_minor * exchange_rate), 0) AS v '
      'FROM sales_invoices WHERE date = ?',
      <Object?>[today],
    );
    final List<Map<String, Object?>> payments = await _database.rawQuery(
      'SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) AS v '
      'FROM payments WHERE party_type = ? AND date = ?',
      <Object?>['customer', today],
    );
    return <String, int>{
      'sales': (sales.first['v'] as num).round(),
      'payments': (payments.first['v'] as num).round(),
    };
  }

  /// الأصناف التي رصيدها الإجمالي أقل من حدها الأدنى.
  /// كل عنصر: {item_id, name, total_qty, min_stock}.
  /// النتيجة محدودة بـ [limit] لأنها تُعرض كملخص في الرئيسية؛
  /// الرصيد الإجمالي يأتي من تجميع stock_moves بفهرس (item_id).
  Future<List<Map<String, Object?>>> lowStockItems({
    int limit = 100,
  }) async {
    return _database.rawQuery(
      'SELECT i.id AS item_id, i.name AS name, '
      'COALESCE(SUM(s.qty_base), 0) AS total_qty, '
      'i.min_stock AS min_stock '
      'FROM items i LEFT JOIN stock_moves s ON s.item_id = i.id '
      'GROUP BY i.id HAVING total_qty < i.min_stock '
      'ORDER BY i.name LIMIT ?',
      <Object?>[limit],
    );
  }

  /// الدفعات التي تنتهي خلال [withinDays] يوماً (بما فيها المنتهية)
  /// وما زال فيها رصيد. كل عنصر: {batch_id, item_id, item_name,
  /// warehouse_id, expiry_date, qty_base}.
  /// النتيجة محدودة بـ [limit] لأنها تُعرض كملخص في الرئيسية؛
  /// الربط مع الحركات يستخدم فهرس stock_moves(batch_id).
  Future<List<Map<String, Object?>>> expiringBatches({
    int withinDays = 30,
    int limit = 100,
  }) async {
    final String cutoff = daysFromTodayIsoString(withinDays);
    return _database.rawQuery(
      'SELECT b.id AS batch_id, b.item_id AS item_id, '
      'i.name AS item_name, b.warehouse_id AS warehouse_id, '
      'b.expiry_date AS expiry_date, '
      'COALESCE(SUM(m.qty_base), 0) AS qty_base '
      'FROM item_batches b '
      'JOIN items i ON i.id = b.item_id '
      'LEFT JOIN stock_moves m ON m.batch_id = b.id '
      'WHERE b.expiry_date IS NOT NULL AND b.expiry_date <= ? '
      'GROUP BY b.id HAVING COALESCE(SUM(m.qty_base), 0) > 0 '
      'ORDER BY b.expiry_date ASC LIMIT ?',
      <Object?>[cutoff, limit],
    );
  }

  /// صفحة من الأصناف مرتبة بالاسم. [query] بحث ببداية الاسم أو
  /// الباركود (يستخدم فهرسي idx_items_name وidx_items_barcode).
  /// حد افتراضي 100 حتى لا تحمل أي واجهة كل الأصناف دفعة واحدة.
  Future<List<Map<String, Object?>>> listItems({
    int limit = 100,
    int offset = 0,
    String? query,
  }) async {
    final String? q = query?.trim();
    if (q == null || q.isEmpty) {
      return _database.query(
        'items',
        orderBy: 'name ASC',
        limit: limit,
        offset: offset,
      );
    }
    final String pattern = likePrefixPattern(q);
    return _database.rawQuery(
      "SELECT * FROM items WHERE name LIKE ? ESCAPE '\\' "
      "OR barcode LIKE ? ESCAPE '\\' "
      'ORDER BY name ASC LIMIT ? OFFSET ?',
      <Object?>[pattern, pattern, limit, offset],
    );
  }

  /// صفحة من الأصناف مع رصيدها الإجمالي (total_qty) في استعلام
  /// واحد — بديل N+1 الذي كان يستدعي itemStockByWarehouse لكل صنف.
  /// التجميع يتم على stock_moves بفهرس (item_id, warehouse_id).
  Future<List<Map<String, Object?>>> listItemsWithTotalStock({
    int limit = 50,
    int offset = 0,
    String? query,
  }) async {
    final String? q = query?.trim();
    final List<Object?> args = <Object?>[];
    final StringBuffer sql = StringBuffer(
      'SELECT i.*, COALESCE(t.total_qty, 0) AS total_qty FROM items i '
      'LEFT JOIN (SELECT item_id, SUM(qty_base) AS total_qty '
      'FROM stock_moves GROUP BY item_id) t ON t.item_id = i.id ',
    );
    if (q != null && q.isNotEmpty) {
      final String pattern = likePrefixPattern(q);
      sql.write(
        "WHERE (i.name LIKE ? ESCAPE '\\' OR i.barcode LIKE ? ESCAPE '\\') ",
      );
      args.addAll(<Object?>[pattern, pattern]);
    }
    sql.write('ORDER BY i.name ASC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// صفحة من الأصناف مع كميتها في مستودع واحد (qty_base) في استعلام
  /// واحد — بديل N+1 الذي كان يستدعي stockOf لكل صنف.
  Future<List<Map<String, Object?>>> stockByWarehouse(
    int warehouseId, {
    int limit = 50,
    int offset = 0,
    String? query,
  }) async {
    final String? q = query?.trim();
    final List<Object?> args = <Object?>[warehouseId];
    final StringBuffer sql = StringBuffer(
      'SELECT i.*, COALESCE(SUM(m.qty_base), 0) AS qty_base '
      'FROM items i LEFT JOIN stock_moves m '
      'ON m.item_id = i.id AND m.warehouse_id = ? ',
    );
    if (q != null && q.isNotEmpty) {
      final String pattern = likePrefixPattern(q);
      sql.write(
        "WHERE (i.name LIKE ? ESCAPE '\\' OR i.barcode LIKE ? ESCAPE '\\') ",
      );
      args.addAll(<Object?>[pattern, pattern]);
    }
    sql.write('GROUP BY i.id ORDER BY i.name ASC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// صفحة من العملاء مرتبة بالاسم، مع بحث اختياري ببداية الاسم.
  Future<List<Map<String, Object?>>> listCustomers({
    int limit = 100,
    int offset = 0,
    String? query,
  }) async {
    final String? q = query?.trim();
    if (q == null || q.isEmpty) {
      return _database.query(
        'customers',
        orderBy: 'name ASC',
        limit: limit,
        offset: offset,
      );
    }
    return _database.rawQuery(
      "SELECT * FROM customers WHERE name LIKE ? ESCAPE '\\' "
      'ORDER BY name ASC LIMIT ? OFFSET ?',
      <Object?>[likePrefixPattern(q), limit, offset],
    );
  }

  /// صفحة من العملاء مع أرصدتهم (balance_minor) في استعلام واحد —
  /// بديل N+1 الذي كان يستدعي customerBalanceMinor (4 استعلامات)
  /// لكل عميل. كل تجميع فرعي يستخدم فهرس عمود الربط.
  Future<List<Map<String, Object?>>> listCustomersWithBalances({
    int limit = 50,
    int offset = 0,
    String? query,
  }) async {
    const String balanceSql =
        '(SELECT COALESCE(SUM(total_minor * exchange_rate), 0) '
        'FROM sales_invoices WHERE customer_id = c.id) '
        '- (SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
        'FROM sales_invoices WHERE customer_id = c.id) '
        '- (SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) '
        'FROM sales_returns r '
        'JOIN sales_invoices i ON i.id = r.invoice_id '
        'WHERE i.customer_id = c.id) '
        '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
        "FROM payments WHERE party_type = 'customer' "
        'AND party_id = c.id) AS balance_minor';
    final String? q = query?.trim();
    if (q == null || q.isEmpty) {
      return _database.rawQuery(
        'SELECT c.*, $balanceSql FROM customers c '
        'ORDER BY c.name ASC LIMIT ? OFFSET ?',
        <Object?>[limit, offset],
      );
    }
    return _database.rawQuery(
      'SELECT c.*, $balanceSql FROM customers c '
      "WHERE c.name LIKE ? ESCAPE '\\' "
      'ORDER BY c.name ASC LIMIT ? OFFSET ?',
      <Object?>[likePrefixPattern(q), limit, offset],
    );
  }

  /// صفحة من الموردين مرتبة بالاسم، مع بحث اختياري ببداية الاسم.
  Future<List<Map<String, Object?>>> listSuppliers({
    int limit = 100,
    int offset = 0,
    String? query,
  }) async {
    final String? q = query?.trim();
    if (q == null || q.isEmpty) {
      return _database.query(
        'suppliers',
        orderBy: 'name ASC',
        limit: limit,
        offset: offset,
      );
    }
    return _database.rawQuery(
      "SELECT * FROM suppliers WHERE name LIKE ? ESCAPE '\\' "
      'ORDER BY name ASC LIMIT ? OFFSET ?',
      <Object?>[likePrefixPattern(q), limit, offset],
    );
  }

  /// صفحة من الموردين مع أرصدتهم (balance_minor) في استعلام واحد —
  /// بديل N+1 الذي كان يستدعي supplierBalanceMinor لكل مورّد.
  Future<List<Map<String, Object?>>> listSuppliersWithBalances({
    int limit = 50,
    int offset = 0,
    String? query,
  }) async {
    const String balanceSql =
        '(SELECT COALESCE(SUM(total_minor * exchange_rate), 0) '
        'FROM purchase_invoices WHERE supplier_id = c.id) '
        '- (SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
        'FROM purchase_invoices WHERE supplier_id = c.id) '
        '- (SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) '
        'FROM purchase_returns r '
        'JOIN purchase_invoices i ON i.id = r.invoice_id '
        'WHERE i.supplier_id = c.id) '
        '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
        "FROM payments WHERE party_type = 'supplier' "
        'AND party_id = c.id) AS balance_minor';
    final String? q = query?.trim();
    if (q == null || q.isEmpty) {
      return _database.rawQuery(
        'SELECT c.*, $balanceSql FROM suppliers c '
        'ORDER BY c.name ASC LIMIT ? OFFSET ?',
        <Object?>[limit, offset],
      );
    }
    return _database.rawQuery(
      'SELECT c.*, $balanceSql FROM suppliers c '
      "WHERE c.name LIKE ? ESCAPE '\\' "
      'ORDER BY c.name ASC LIMIT ? OFFSET ?',
      <Object?>[likePrefixPattern(q), limit, offset],
    );
  }

  /// كل المستودعات.
  Future<List<Map<String, Object?>>> listWarehouses() async {
    return _database.query('warehouses', orderBy: 'id ASC');
  }

  /// صفحة من فواتير البيع (الأحدث أولاً) مع اسم العميل من JOIN
  /// (customer_name) — فلا تعود القائمة تعرض «عميل #id» بلا اسم.
  /// الترتيب يستخدم فهرس idx_sales_invoices_date. [from]/[to]
  /// فلترة اختيارية شاملة بالتاريخ ('yyyy-MM-dd').
  Future<List<Map<String, Object?>>> listSalesInvoices({
    int limit = 50,
    int offset = 0,
    String? from,
    String? to,
  }) async {
    final List<Object?> args = <Object?>[];
    final StringBuffer sql = StringBuffer(
      'SELECT s.*, c.name AS customer_name FROM sales_invoices s '
      'LEFT JOIN customers c ON c.id = s.customer_id ',
    );
    final List<String> conditions = <String>[];
    if (from != null) {
      conditions.add('s.date >= ?');
      args.add(from);
    }
    if (to != null) {
      conditions.add('s.date <= ?');
      args.add(to);
    }
    if (conditions.isNotEmpty) {
      sql.write('WHERE ${conditions.join(' AND ')} ');
    }
    sql.write('ORDER BY s.date DESC, s.id DESC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// صفحة من فواتير الشراء (الأحدث أولاً) مع اسم المورّد من JOIN
  /// (supplier_name). [from]/[to] فلترة اختيارية شاملة بالتاريخ.
  Future<List<Map<String, Object?>>> listPurchaseInvoices({
    int limit = 50,
    int offset = 0,
    String? from,
    String? to,
  }) async {
    final List<Object?> args = <Object?>[];
    final StringBuffer sql = StringBuffer(
      'SELECT p.*, s.name AS supplier_name FROM purchase_invoices p '
      'LEFT JOIN suppliers s ON s.id = p.supplier_id ',
    );
    final List<String> conditions = <String>[];
    if (from != null) {
      conditions.add('p.date >= ?');
      args.add(from);
    }
    if (to != null) {
      conditions.add('p.date <= ?');
      args.add(to);
    }
    if (conditions.isNotEmpty) {
      sql.write('WHERE ${conditions.join(' AND ')} ');
    }
    sql.write('ORDER BY p.date DESC, p.id DESC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// صفحة من الدفعات (الأحدث أولاً)، مع فلترة اختيارية شاملة
  /// بالتاريخ ('yyyy-MM-dd'). الترتيب يستخدم فهرس
  /// idx_payments_party_date.
  Future<List<Map<String, Object?>>> listPayments({
    int limit = 100,
    int offset = 0,
    String? from,
    String? to,
  }) async {
    final List<Object?> args = <Object?>[];
    final StringBuffer sql =
        StringBuffer('SELECT * FROM payments ');
    final List<String> conditions = <String>[];
    if (from != null) {
      conditions.add('date >= ?');
      args.add(from);
    }
    if (to != null) {
      conditions.add('date <= ?');
      args.add(to);
    }
    if (conditions.isNotEmpty) {
      sql.write('WHERE ${conditions.join(' AND ')} ');
    }
    sql.write('ORDER BY date DESC, id DESC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// صفحة من التحويلات بين المستودعات (الأحدث أولاً) مع اسم الصنف
  /// من JOIN (item_name) — فلا حاجة لتحميل كل الأصناف لمعرفة الاسم.
  Future<List<Map<String, Object?>>> listTransfers({
    int limit = 50,
    int offset = 0,
  }) async {
    return _database.rawQuery(
      'SELECT t.*, i.name AS item_name FROM transfers t '
      'LEFT JOIN items i ON i.id = t.item_id '
      'ORDER BY t.date DESC, t.id DESC LIMIT ? OFFSET ?',
      <Object?>[limit, offset],
    );
  }

  /// وحدات صنف.
  Future<List<Map<String, Object?>>> listItemUnits(int itemId) async {
    return _database.query(
      'item_units',
      where: 'item_id = ?',
      whereArgs: <Object?>[itemId],
      orderBy: 'factor_to_base ASC',
    );
  }

  /// دفعات صنف مع رصيدها المتبقي (remaining_qty) المشتق من الحركات.
  Future<List<Map<String, Object?>>> listItemBatches(int itemId) async {
    return _database.rawQuery(
      'SELECT b.*, COALESCE(SUM(m.qty_base), 0) AS remaining_qty '
      'FROM item_batches b '
      'LEFT JOIN stock_moves m ON m.batch_id = b.id '
      'WHERE b.item_id = ? GROUP BY b.id ORDER BY b.created_at ASC, b.id ASC',
      <Object?>[itemId],
    );
  }

  /// رصيد صنف في كل مستودع: [{warehouse_id, qty_base}].
  Future<List<Map<String, Object?>>> itemStockByWarehouse(
    int itemId,
  ) async {
    return _database.query(
      'stock_levels',
      columns: <String>['warehouse_id', 'qty_base'],
      where: 'item_id = ?',
      whereArgs: <Object?>[itemId],
      orderBy: 'warehouse_id ASC',
    );
  }

  /// سطور فاتورة بيع (مع اسم الصنف) — لتعبئة المرتجع مسبقاً من الفاتورة
  /// الأصلية بدل الإدخال اليدوي.
  Future<List<Map<String, Object?>>> listSalesInvoiceLines(
    int invoiceId,
  ) async {
    return _database.rawQuery(
      'SELECT l.*, i.name AS item_name FROM sales_lines l '
      'JOIN items i ON i.id = l.item_id '
      'WHERE l.invoice_id = ? ORDER BY l.id ASC',
      <Object?>[invoiceId],
    );
  }

  /// سطور فاتورة شراء (مع اسم الصنف) — لتعبئة المرتجع مسبقاً.
  Future<List<Map<String, Object?>>> listPurchaseInvoiceLines(
    int invoiceId,
  ) async {
    return _database.rawQuery(
      'SELECT l.*, i.name AS item_name FROM purchase_lines l '
      'JOIN items i ON i.id = l.item_id '
      'WHERE l.invoice_id = ? ORDER BY l.id ASC',
      <Object?>[invoiceId],
    );
  }

  /// كشف حساب عميل مرتب زمنياً. كل سطر: {date, type, ref_id,
  /// amount_base_minor (موجب للفاتورة، سالب للمرتجع/الدفعة),
  /// balance_base_minor (الرصيد الجاري بعد السطر)}.
  Future<List<Map<String, Object?>>> customerStatement(
    int customerId,
  ) async {
    final List<Map<String, Object?>> entries =
        <Map<String, Object?>>[];
    final List<Map<String, Object?>> invoices = await _database.query(
      'sales_invoices',
      where: 'customer_id = ?',
      whereArgs: <Object?>[customerId],
      orderBy: 'date ASC, id ASC',
    );
    for (final Map<String, Object?> invoice in invoices) {
      final int total = Money.toBaseMinor(
        invoice['total_minor'] as int,
        (invoice['exchange_rate'] as num).toDouble(),
      );
      entries.add(<String, Object?>{
        'date': invoice['date'] as String,
        'type': 'فاتورة بيع',
        'ref_id': invoice['id'] as int,
        'amount_base_minor': total,
      });
      final int paid = Money.toBaseMinor(
        invoice['paid_minor'] as int,
        (invoice['exchange_rate'] as num).toDouble(),
      );
      if (paid != 0) {
        entries.add(<String, Object?>{
          'date': invoice['date'] as String,
          'type': 'دفعة عند البيع',
          'ref_id': invoice['id'] as int,
          'amount_base_minor': -paid,
        });
      }
    }
    final List<Map<String, Object?>> returns = await _database.rawQuery(
      'SELECT r.id AS id, r.date AS date, '
      'r.total_minor * i.exchange_rate AS amount '
      'FROM sales_returns r JOIN sales_invoices i ON i.id = r.invoice_id '
      'WHERE i.customer_id = ? ORDER BY r.date ASC, r.id ASC',
      <Object?>[customerId],
    );
    for (final Map<String, Object?> ret in returns) {
      entries.add(<String, Object?>{
        'date': ret['date'] as String,
        'type': 'مرتجع بيع',
        'ref_id': ret['id'] as int,
        'amount_base_minor': -(ret['amount'] as num).round(),
      });
    }
    final List<Map<String, Object?>> payments = await _database.query(
      'payments',
      where: 'party_type = ? AND party_id = ?',
      whereArgs: <Object?>['customer', customerId],
      orderBy: 'date ASC, id ASC',
    );
    for (final Map<String, Object?> payment in payments) {
      entries.add(<String, Object?>{
        'date': payment['date'] as String,
        'type': 'دفعة تحصيل',
        'ref_id': payment['id'] as int,
        'amount_base_minor': -Money.toBaseMinor(
          payment['amount_minor'] as int,
          (payment['exchange_rate'] as num).toDouble(),
        ),
      });
    }
    entries.sort((Map<String, Object?> a, Map<String, Object?> b) {
      final int byDate =
          (a['date'] as String).compareTo(b['date'] as String);
      if (byDate != 0) {
        return byDate;
      }
      return (a['ref_id'] as int).compareTo(b['ref_id'] as int);
    });
    int running = 0;
    final List<Map<String, Object?>> statement =
        <Map<String, Object?>>[];
    for (final Map<String, Object?> entry in entries) {
      running += entry['amount_base_minor'] as int;
      statement.add(<String, Object?>{
        ...entry,
        'balance_base_minor': running,
      });
    }
    return statement;
  }

  /// كشف حساب مورّد مرتب زمنياً (نفس بنية كشف العميل).
  Future<List<Map<String, Object?>>> supplierStatement(
    int supplierId,
  ) async {
    final List<Map<String, Object?>> entries =
        <Map<String, Object?>>[];
    final List<Map<String, Object?>> invoices = await _database.query(
      'purchase_invoices',
      where: 'supplier_id = ?',
      whereArgs: <Object?>[supplierId],
      orderBy: 'date ASC, id ASC',
    );
    for (final Map<String, Object?> invoice in invoices) {
      final int total = Money.toBaseMinor(
        invoice['total_minor'] as int,
        (invoice['exchange_rate'] as num).toDouble(),
      );
      entries.add(<String, Object?>{
        'date': invoice['date'] as String,
        'type': 'فاتورة شراء',
        'ref_id': invoice['id'] as int,
        'amount_base_minor': total,
      });
      final int paid = Money.toBaseMinor(
        invoice['paid_minor'] as int,
        (invoice['exchange_rate'] as num).toDouble(),
      );
      if (paid != 0) {
        entries.add(<String, Object?>{
          'date': invoice['date'] as String,
          'type': 'دفعة عند الشراء',
          'ref_id': invoice['id'] as int,
          'amount_base_minor': -paid,
        });
      }
    }
    final List<Map<String, Object?>> returns = await _database.rawQuery(
      'SELECT r.id AS id, r.date AS date, '
      'r.total_minor * i.exchange_rate AS amount '
      'FROM purchase_returns r '
      'JOIN purchase_invoices i ON i.id = r.invoice_id '
      'WHERE i.supplier_id = ? ORDER BY r.date ASC, r.id ASC',
      <Object?>[supplierId],
    );
    for (final Map<String, Object?> ret in returns) {
      entries.add(<String, Object?>{
        'date': ret['date'] as String,
        'type': 'مرتجع شراء',
        'ref_id': ret['id'] as int,
        'amount_base_minor': -(ret['amount'] as num).round(),
      });
    }
    final List<Map<String, Object?>> payments = await _database.query(
      'payments',
      where: 'party_type = ? AND party_id = ?',
      whereArgs: <Object?>['supplier', supplierId],
      orderBy: 'date ASC, id ASC',
    );
    for (final Map<String, Object?> payment in payments) {
      entries.add(<String, Object?>{
        'date': payment['date'] as String,
        'type': 'دفعة سداد',
        'ref_id': payment['id'] as int,
        'amount_base_minor': -Money.toBaseMinor(
          payment['amount_minor'] as int,
          (payment['exchange_rate'] as num).toDouble(),
        ),
      });
    }
    entries.sort((Map<String, Object?> a, Map<String, Object?> b) {
      final int byDate =
          (a['date'] as String).compareTo(b['date'] as String);
      if (byDate != 0) {
        return byDate;
      }
      return (a['ref_id'] as int).compareTo(b['ref_id'] as int);
    });
    int running = 0;
    final List<Map<String, Object?>> statement =
        <Map<String, Object?>>[];
    for (final Map<String, Object?> entry in entries) {
      running += entry['amount_base_minor'] as int;
      statement.add(<String, Object?>{
        ...entry,
        'balance_base_minor': running,
      });
    }
    return statement;
  }

  // ---------- الإعدادات وأسعار الصرف ----------

  /// قراءة إعداد (null إن لم يوجد).
  Future<String?> getSetting(String key) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'settings',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
    );
    if (rows.isEmpty) {
      return null;
    }
    return rows.first['value'] as String?;
  }

  /// حفظ إعداد.
  Future<void> setSetting(String key, String value) async {
    await _database.transaction((Transaction txn) async {
      await txn.insert(
        'settings',
        <String, Object?>{'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await _audit(txn, 'update', 'setting', 0, '$key=$value');
    });
  }

  /// أحدث سعر صرف لعملة (كم وحدة من العملة الأساسية تشتريها وحدة واحدة
  /// منها). يرمي [StateError] إن لم يوجد سعر وكانت العملة غير الأساسية.
  Future<double> getExchangeRate(String currency) async {
    final List<Map<String, Object?>> rows = await _database.query(
      'exchange_rates',
      columns: <String>['rate_to_base'],
      where: 'currency = ?',
      whereArgs: <Object?>[currency],
      orderBy: 'date DESC, id DESC',
      limit: 1,
    );
    if (rows.isEmpty) {
      final String base = await getBaseCurrency();
      if (currency == base) {
        return 1.0;
      }
      throw StateError('No exchange rate for currency $currency');
    }
    return (rows.first['rate_to_base'] as num).toDouble();
  }

  /// حفظ سعر صرف جديد لعملة (بتاريخ اليوم).
  Future<void> setExchangeRate(String currency, double rate) async {
    if (rate <= 0) {
      throw ArgumentError('Exchange rate must be positive');
    }
    await _database.transaction((Transaction txn) async {
      final int id = await txn.insert('exchange_rates', <String, Object?>{
        'currency': currency,
        'rate_to_base': rate,
        'date': todayIsoString(),
      });
      await _audit(txn, 'create', 'exchange_rate', id, '$currency=$rate');
    });
  }

  /// العملة الأساسية الحالية من الإعدادات (الافتراضية SAR).
  Future<String> getBaseCurrency() async {
    final String? base = await getSetting('base_currency');
    return base ?? 'SAR';
  }

  // ---------- إعدادات المرحلة 3: الضريبة والكسور ورأس المال ----------

  /// قراءة إعداد نصي داخل معاملة/منفّذ (للاستخدام داخل المعاملات،
  /// حيث لا يجوز القراءة عبر _database مباشرة).
  Future<String?> _getSettingTx(DatabaseExecutor ex, String key) async {
    final List<Map<String, Object?>> rows = await ex.query(
      'settings',
      columns: <String>['value'],
      where: 'key = ?',
      whereArgs: <Object?>[key],
      limit: 1,
    );
    if (rows.isEmpty) {
      return null;
    }
    return rows.first['value'] as String?;
  }

  /// سعر الضريبة الحالي (٪) داخل معاملة/منفّذ، مقيَّد 0..100.
  Future<double> _taxRateTx(DatabaseExecutor ex) async {
    final String? raw = await _getSettingTx(ex, 'tax_rate');
    final double rate = double.tryParse(raw ?? '') ?? 0.0;
    return rate.clamp(0.0, 100.0);
  }

  /// سعر الضريبة (٪) من الإعدادات؛ الافتراضي 0.0، مقيَّد 0..100.
  Future<double> getTaxRate() async {
    return _taxRateTx(_database);
  }

  /// حفظ سعر الضريبة (٪). يرمي [ArgumentError] خارج 0..100.
  Future<void> setTaxRate(double rate) async {
    if (rate < 0 || rate > 100) {
      throw ArgumentError('taxRate must be between 0 and 100');
    }
    await setSetting('tax_rate', rate.toString());
  }

  /// عدد المنازل العشرية لعرض المبالغ من الإعدادات؛ الافتراضي 2.
  Future<int> getDecimalPlaces() async {
    final String? raw = await getSetting('decimal_places');
    final int places = int.tryParse(raw ?? '') ?? 2;
    return places.clamp(0, 4);
  }

  /// حفظ عدد المنازل العشرية. يرمي [ArgumentError] خارج 0..4.
  Future<void> setDecimalPlaces(int places) async {
    if (places < 0 || places > 4) {
      throw ArgumentError('decimalPlaces must be between 0 and 4');
    }
    await setSetting('decimal_places', places.toString());
  }

  /// رأس المال الافتتاحي بالوحدات الصغرى للعملة الأساسية؛ الافتراضي 0.
  Future<int> getOpeningCapitalMinor() async {
    final String? raw = await getSetting('opening_capital_minor');
    final int value = int.tryParse(raw ?? '') ?? 0;
    return value < 0 ? 0 : value;
  }

  /// حفظ رأس المال الافتتاحي. يرمي [ArgumentError] إن كان سالباً.
  Future<void> setOpeningCapitalMinor(int value) async {
    if (value < 0) {
      throw ArgumentError('openingCapitalMinor must not be negative');
    }
    await setSetting('opening_capital_minor', value.toString());
  }
}
