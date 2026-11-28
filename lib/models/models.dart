// نماذج البيانات — أصناف Dart عادية بدون أي اعتماد على Flutter.
// كل المبالغ بوحدات العملة الصغرى (هللة/فلس ×100) وكل الكميات
// بالوحدات الأساسية للصنف (REAL).

/// صنف تجاري (مادة/منتج).
class Item {
  const Item({
    this.id,
    required this.name,
    this.barcode,
    required this.category,
    required this.baseUnit,
    this.minStock = 0,
    this.hasExpiry = false,
  });

  factory Item.fromMap(Map<String, Object?> map) => Item(
        id: map['id'] as int?,
        name: map['name'] as String,
        barcode: map['barcode'] as String?,
        category: map['category'] as String,
        baseUnit: map['base_unit'] as String,
        minStock: (map['min_stock'] as num?)?.toDouble() ?? 0,
        hasExpiry: (map['has_expiry'] as int? ?? 0) == 1,
      );

  final int? id;
  final String name;
  final String? barcode;
  final String category;
  final String baseUnit;
  final double minStock;
  final bool hasExpiry;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'name': name,
        'barcode': barcode,
        'category': category,
        'base_unit': baseUnit,
        'min_stock': minStock,
        'has_expiry': hasExpiry ? 1 : 0,
      };
}

/// وحدة قياس لصنف مع معامل التحويل إلى الوحدة الأساسية وأسعارها.
class ItemUnit {
  const ItemUnit({
    this.id,
    required this.itemId,
    required this.unit,
    required this.factorToBase,
    required this.buyPriceMinor,
    required this.sellPriceMinor,
  });

  factory ItemUnit.fromMap(Map<String, Object?> map) => ItemUnit(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        unit: map['unit'] as String,
        factorToBase: (map['factor_to_base'] as num).toDouble(),
        buyPriceMinor: map['buy_price_minor'] as int,
        sellPriceMinor: map['sell_price_minor'] as int,
      );

  final int? id;
  final int itemId;
  final String unit;

  /// عدد الوحدات الأساسية في وحدة واحدة من هذه الوحدة.
  final double factorToBase;
  final int buyPriceMinor;
  final int sellPriceMinor;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'item_id': itemId,
        'unit': unit,
        'factor_to_base': factorToBase,
        'buy_price_minor': buyPriceMinor,
        'sell_price_minor': sellPriceMinor,
      };
}

/// دفعة مستلمة من صنف في مستودع (الكمية هنا هي الكمية المستلمة أصلاً؛
/// الرصيد الحالي للدفعة يُشتق من جدول حركات المخزون [StockMove]).
class ItemBatch {
  const ItemBatch({
    this.id,
    required this.itemId,
    required this.warehouseId,
    this.expiryDate,
    required this.qtyBase,
    this.costMinorPerBase = 0,
    this.createdAt,
  });

  factory ItemBatch.fromMap(Map<String, Object?> map) => ItemBatch(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        warehouseId: map['warehouse_id'] as int,
        expiryDate: map['expiry_date'] as String?,
        qtyBase: (map['qty_base'] as num).toDouble(),
        costMinorPerBase: map['cost_minor_per_base'] as int? ?? 0,
        createdAt: map['created_at'] as String?,
      );

  final int? id;
  final int itemId;
  final int warehouseId;

  /// تاريخ الانتهاء بصيغة yyyy-MM-dd أو null إن لم يكن للصنف صلاحية.
  final String? expiryDate;
  final double qtyBase;
  final int costMinorPerBase;
  final String? createdAt;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'item_id': itemId,
        'warehouse_id': warehouseId,
        'expiry_date': expiryDate,
        'qty_base': qtyBase,
        'cost_minor_per_base': costMinorPerBase,
        if (createdAt != null) 'created_at': createdAt,
      };
}

/// عميل.
class Customer {
  const Customer({
    this.id,
    required this.name,
    this.phone,
    this.address,
    this.creditLimitMinor = 0,
  });

  factory Customer.fromMap(Map<String, Object?> map) => Customer(
        id: map['id'] as int?,
        name: map['name'] as String,
        phone: map['phone'] as String?,
        address: map['address'] as String?,
        creditLimitMinor: map['credit_limit_minor'] as int? ?? 0,
      );

  final int? id;
  final String name;
  final String? phone;
  final String? address;

  /// حد الائتمان بالوحدات الصغرى للعملة الأساسية؛ 0 تعني بلا حد.
  final int creditLimitMinor;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'name': name,
        'phone': phone,
        'address': address,
        'credit_limit_minor': creditLimitMinor,
      };
}

/// مورّد.
class Supplier {
  const Supplier({
    this.id,
    required this.name,
    this.phone,
    this.address,
  });

  factory Supplier.fromMap(Map<String, Object?> map) => Supplier(
        id: map['id'] as int?,
        name: map['name'] as String,
        phone: map['phone'] as String?,
        address: map['address'] as String?,
      );

  final int? id;
  final String name;
  final String? phone;
  final String? address;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'name': name,
        'phone': phone,
        'address': address,
      };
}

/// مستودع (الفرع واحد، والمستودعات كثيرة).
class Warehouse {
  const Warehouse({
    this.id,
    required this.branchId,
    required this.name,
  });

  factory Warehouse.fromMap(Map<String, Object?> map) => Warehouse(
        id: map['id'] as int?,
        branchId: map['branch_id'] as int,
        name: map['name'] as String,
      );

  final int? id;
  final int branchId;
  final String name;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'branch_id': branchId,
        'name': name,
      };
}

/// سطر فاتورة مخزّن (بيع أو شراء). للإدخال من الواجهة يُستخدم
/// [InvoiceLineInput] في accounting_service.dart.
class InvoiceLine {
  const InvoiceLine({
    this.id,
    required this.invoiceId,
    required this.itemId,
    this.batchId,
    required this.unit,
    required this.qty,
    required this.qtyBase,
    required this.unitPriceMinor,
    required this.lineTotalMinor,
  });

  factory InvoiceLine.fromMap(Map<String, Object?> map) => InvoiceLine(
        id: map['id'] as int?,
        invoiceId: map['invoice_id'] as int,
        itemId: map['item_id'] as int,
        batchId: map['batch_id'] as int?,
        unit: map['unit'] as String,
        qty: (map['qty'] as num).toDouble(),
        qtyBase: (map['qty_base'] as num).toDouble(),
        unitPriceMinor: map['unit_price_minor'] as int,
        lineTotalMinor: map['line_total_minor'] as int,
      );

  final int? id;
  final int invoiceId;
  final int itemId;
  final int? batchId;
  final String unit;

  /// الكمية بالوحدة المكتوبة في السطر.
  final double qty;

  /// الكمية بالوحدات الأساسية (= qty × معامل الوحدة).
  final double qtyBase;

  /// سعر الوحدة الواحدة (بالوحدة المكتوبة) بالوحدات الصغرى لعملة الفاتورة.
  final int unitPriceMinor;
  final int lineTotalMinor;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'invoice_id': invoiceId,
        'item_id': itemId,
        'batch_id': batchId,
        'unit': unit,
        'qty': qty,
        'qty_base': qtyBase,
        'unit_price_minor': unitPriceMinor,
        'line_total_minor': lineTotalMinor,
      };
}

/// فاتورة بيع (المبالغ بعملة الفاتورة ووحداتها الصغرى).
class SalesInvoice {
  const SalesInvoice({
    this.id,
    this.customerId,
    required this.warehouseId,
    required this.date,
    required this.currency,
    required this.exchangeRate,
    required this.subtotalMinor,
    this.discountMinor = 0,
    this.transportMinor = 0,
    required this.totalMinor,
    this.paidMinor = 0,
    this.status = 'approved',
  });

  factory SalesInvoice.fromMap(Map<String, Object?> map) => SalesInvoice(
        id: map['id'] as int?,
        customerId: map['customer_id'] as int?,
        warehouseId: map['warehouse_id'] as int,
        date: map['date'] as String,
        currency: map['currency'] as String,
        exchangeRate: (map['exchange_rate'] as num).toDouble(),
        subtotalMinor: map['subtotal_minor'] as int,
        discountMinor: map['discount_minor'] as int? ?? 0,
        transportMinor: map['transport_minor'] as int? ?? 0,
        totalMinor: map['total_minor'] as int,
        paidMinor: map['paid_minor'] as int? ?? 0,
        status: map['status'] as String? ?? 'approved',
      );

  final int? id;

  /// null تعني عميل نقدي (يجب أن يكون المدفوع مساوياً للإجمالي).
  final int? customerId;
  final int warehouseId;
  final String date;
  final String currency;

  /// سعر الصرف: كم وحدة من العملة الأساسية تشتريها وحدة واحدة من هذه
  /// العملة (SAR = ‏1.0).
  final double exchangeRate;
  final int subtotalMinor;
  final int discountMinor;
  final int transportMinor;
  final int totalMinor;
  final int paidMinor;
  final String status;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'customer_id': customerId,
        'warehouse_id': warehouseId,
        'date': date,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'subtotal_minor': subtotalMinor,
        'discount_minor': discountMinor,
        'transport_minor': transportMinor,
        'total_minor': totalMinor,
        'paid_minor': paidMinor,
        'status': status,
      };
}

/// فاتورة شراء (المبالغ بعملة الفاتورة ووحداتها الصغرى).
class PurchaseInvoice {
  const PurchaseInvoice({
    this.id,
    this.supplierId,
    required this.warehouseId,
    required this.date,
    required this.currency,
    required this.exchangeRate,
    required this.subtotalMinor,
    this.discountMinor = 0,
    this.transportMinor = 0,
    required this.totalMinor,
    this.paidMinor = 0,
    this.status = 'approved',
  });

  factory PurchaseInvoice.fromMap(Map<String, Object?> map) =>
      PurchaseInvoice(
        id: map['id'] as int?,
        supplierId: map['supplier_id'] as int?,
        warehouseId: map['warehouse_id'] as int,
        date: map['date'] as String,
        currency: map['currency'] as String,
        exchangeRate: (map['exchange_rate'] as num).toDouble(),
        subtotalMinor: map['subtotal_minor'] as int,
        discountMinor: map['discount_minor'] as int? ?? 0,
        transportMinor: map['transport_minor'] as int? ?? 0,
        totalMinor: map['total_minor'] as int,
        paidMinor: map['paid_minor'] as int? ?? 0,
        status: map['status'] as String? ?? 'approved',
      );

  final int? id;

  /// null تعني مورّد نقدي (يجب أن يكون المدفوع مساوياً للإجمالي).
  final int? supplierId;
  final int warehouseId;
  final String date;
  final String currency;
  final double exchangeRate;
  final int subtotalMinor;
  final int discountMinor;
  final int transportMinor;
  final int totalMinor;
  final int paidMinor;
  final String status;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'supplier_id': supplierId,
        'warehouse_id': warehouseId,
        'date': date,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'subtotal_minor': subtotalMinor,
        'discount_minor': discountMinor,
        'transport_minor': transportMinor,
        'total_minor': totalMinor,
        'paid_minor': paidMinor,
        'status': status,
      };
}

/// دفعة (تحصيل من عميل أو سداد لمورّد).
class Payment {
  const Payment({
    this.id,
    required this.partyType,
    required this.partyId,
    required this.date,
    required this.amountMinor,
    required this.currency,
    required this.exchangeRate,
    this.method = 'نقد',
    this.refInvoiceId,
  });

  factory Payment.fromMap(Map<String, Object?> map) => Payment(
        id: map['id'] as int?,
        partyType: map['party_type'] as String,
        partyId: map['party_id'] as int,
        date: map['date'] as String,
        amountMinor: map['amount_minor'] as int,
        currency: map['currency'] as String,
        exchangeRate: (map['exchange_rate'] as num).toDouble(),
        method: map['method'] as String? ?? 'نقد',
        refInvoiceId: map['ref_invoice_id'] as int?,
      );

  final int? id;

  /// 'customer' أو 'supplier'.
  final String partyType;
  final int partyId;
  final String date;
  final int amountMinor;
  final String currency;
  final double exchangeRate;
  final String method;
  final int? refInvoiceId;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'party_type': partyType,
        'party_id': partyId,
        'date': date,
        'amount_minor': amountMinor,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'method': method,
        'ref_invoice_id': refInvoiceId,
      };
}

/// تحويل مخزون بين مستودعين.
class Transfer {
  const Transfer({
    this.id,
    required this.fromWarehouseId,
    required this.toWarehouseId,
    required this.itemId,
    this.batchId,
    required this.qtyBase,
    required this.date,
    this.transportMinor = 0,
    this.notes,
  });

  factory Transfer.fromMap(Map<String, Object?> map) => Transfer(
        id: map['id'] as int?,
        fromWarehouseId: map['from_warehouse_id'] as int,
        toWarehouseId: map['to_warehouse_id'] as int,
        itemId: map['item_id'] as int,
        batchId: map['batch_id'] as int?,
        qtyBase: (map['qty_base'] as num).toDouble(),
        date: map['date'] as String,
        transportMinor: map['transport_minor'] as int? ?? 0,
        notes: map['notes'] as String?,
      );

  final int? id;
  final int fromWarehouseId;
  final int toWarehouseId;
  final int itemId;
  final int? batchId;
  final double qtyBase;
  final String date;
  final int transportMinor;
  final String? notes;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'from_warehouse_id': fromWarehouseId,
        'to_warehouse_id': toWarehouseId,
        'item_id': itemId,
        'batch_id': batchId,
        'qty_base': qtyBase,
        'date': date,
        'transport_minor': transportMinor,
        'notes': notes,
      };
}

/// حركة مخزون واحدة — دفتر الأستاذ الوحيد للمخزون؛ رصيد أي صنف في أي
/// مستودع هو مجموع هذه الحركات، ولا يُحرَّر يدوياً أبداً.
class StockMove {
  const StockMove({
    this.id,
    required this.itemId,
    this.batchId,
    required this.warehouseId,
    required this.type,
    required this.qtyBase,
    required this.refType,
    required this.refId,
    required this.date,
    this.costMinorPerBase = 0,
  });

  factory StockMove.fromMap(Map<String, Object?> map) => StockMove(
        id: map['id'] as int?,
        itemId: map['item_id'] as int,
        batchId: map['batch_id'] as int?,
        warehouseId: map['warehouse_id'] as int,
        type: map['type'] as String,
        qtyBase: (map['qty_base'] as num).toDouble(),
        refType: map['ref_type'] as String,
        refId: map['ref_id'] as int,
        date: map['date'] as String,
        costMinorPerBase: map['cost_minor_per_base'] as int? ?? 0,
      );

  final int? id;
  final int itemId;
  final int? batchId;
  final int warehouseId;

  /// 'in' (دخول) أو 'out' (خروج)؛ qtyBase موجبة دائماً والاتجاه من type.
  final String type;
  final double qtyBase;

  /// نوع المستند المرجعي ('sales_invoice'، 'purchase'، 'sales_return'،
  /// 'purchase_return'، 'transfer'، 'batch') ورقمه.
  final String refType;
  final int refId;
  final String date;
  final int costMinorPerBase;

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'item_id': itemId,
        'batch_id': batchId,
        'warehouse_id': warehouseId,
        'type': type,
        'qty_base': qtyBase,
        'ref_type': refType,
        'ref_id': refId,
        'date': date,
        'cost_minor_per_base': costMinorPerBase,
      };
}
