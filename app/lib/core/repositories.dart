// طبقة مستودعات رفيعة فوق AccountingService — تفويض خالص بلا
// منطق عمل، لتفصل الواجهات عن الخدمة وتسهّل اختبارها واستبدالها.
// كل مستودع يأخذ الخدمة في مُنشئه: ClassName(this._service).

import 'accounting_service.dart';

/// مستودع الأصناف والمخزون.
class ItemsRepository {
  ItemsRepository(this._service);

  final AccountingService _service;

  Future<List<Map<String, Object?>>> listItems({
    int limit = 100,
    int offset = 0,
    String? query,
  }) =>
      _service.listItems(limit: limit, offset: offset, query: query);

  Future<List<Map<String, Object?>>> listItemsWithTotalStock({
    int limit = 50,
    int offset = 0,
    String? query,
  }) =>
      _service.listItemsWithTotalStock(
        limit: limit,
        offset: offset,
        query: query,
      );

  Future<int> createItem({
    required String name,
    String? barcode,
    required String category,
    required String baseUnit,
    double minStock = 0,
    bool hasExpiry = false,
    double reorderPoint = 0,
  }) =>
      _service.createItem(
        name: name,
        barcode: barcode,
        category: category,
        baseUnit: baseUnit,
        minStock: minStock,
        hasExpiry: hasExpiry,
        reorderPoint: reorderPoint,
      );

  Future<void> addUnit({
    required int itemId,
    required String unit,
    required double factorToBase,
    required int buyPriceMinor,
    required int sellPriceMinor,
  }) =>
      _service.addUnit(
        itemId: itemId,
        unit: unit,
        factorToBase: factorToBase,
        buyPriceMinor: buyPriceMinor,
        sellPriceMinor: sellPriceMinor,
      );

  Future<int> createBatch({
    required int itemId,
    required int warehouseId,
    String? expiryDate,
    required double qtyBase,
    required int costMinorPerBase,
  }) =>
      _service.createBatch(
        itemId: itemId,
        warehouseId: warehouseId,
        expiryDate: expiryDate,
        qtyBase: qtyBase,
        costMinorPerBase: costMinorPerBase,
      );

  Future<double> stockOf(int itemId, int warehouseId) =>
      _service.stockOf(itemId, warehouseId);

  Future<List<Map<String, Object?>>> lowStockItems({int limit = 100}) =>
      _service.lowStockItems(limit: limit);

  Future<List<Map<String, Object?>>> reorderAlerts({int limit = 100}) =>
      _service.reorderAlerts(limit: limit);

  Future<void> setReorderPoint(int itemId, double point) =>
      _service.setReorderPoint(itemId, point);
}

/// مستودع المبيعات والعملاء.
class SalesRepository {
  SalesRepository(this._service);

  final AccountingService _service;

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
  }) =>
      _service.createSalesInvoice(
        customerId: customerId,
        warehouseId: warehouseId,
        currency: currency,
        exchangeRate: exchangeRate,
        lines: lines,
        discountMinor: discountMinor,
        paidMinor: paidMinor,
        transportCostMinor: transportCostMinor,
        notes: notes,
        cashAccountId: cashAccountId,
        dueDate: dueDate,
      );

  Future<List<Map<String, Object?>>> listSalesInvoices({
    int limit = 50,
    int offset = 0,
    String? from,
    String? to,
  }) =>
      _service.listSalesInvoices(
        limit: limit,
        offset: offset,
        from: from,
        to: to,
      );

  Future<List<Map<String, Object?>>> listSalesInvoiceLines(
    int invoiceId,
  ) =>
      _service.listSalesInvoiceLines(invoiceId);

  Future<int> salesReturn({
    required int invoiceId,
    required List<InvoiceLineInput> lines,
  }) =>
      _service.salesReturn(invoiceId: invoiceId, lines: lines);

  Future<int> customerBalanceMinor(int customerId) =>
      _service.customerBalanceMinor(customerId);

  Future<List<Map<String, Object?>>> customerStatement(
    int customerId,
  ) =>
      _service.customerStatement(customerId);
}

/// مستودع المشتريات والموردين.
class PurchasesRepository {
  PurchasesRepository(this._service);

  final AccountingService _service;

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
  }) =>
      _service.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        currency: currency,
        exchangeRate: exchangeRate,
        lines: lines,
        discountMinor: discountMinor,
        paidMinor: paidMinor,
        transportCostMinor: transportCostMinor,
        notes: notes,
        batchExpiryDate: batchExpiryDate,
        cashAccountId: cashAccountId,
        dueDate: dueDate,
      );

  Future<List<Map<String, Object?>>> listPurchaseInvoices({
    int limit = 50,
    int offset = 0,
    String? from,
    String? to,
  }) =>
      _service.listPurchaseInvoices(
        limit: limit,
        offset: offset,
        from: from,
        to: to,
      );

  Future<List<Map<String, Object?>>> listPurchaseInvoiceLines(
    int invoiceId,
  ) =>
      _service.listPurchaseInvoiceLines(invoiceId);

  Future<int> purchaseReturn({
    required int invoiceId,
    required List<InvoiceLineInput> lines,
  }) =>
      _service.purchaseReturn(invoiceId: invoiceId, lines: lines);

  Future<int> supplierBalanceMinor(int supplierId) =>
      _service.supplierBalanceMinor(supplierId);

  Future<List<Map<String, Object?>>> supplierStatement(
    int supplierId,
  ) =>
      _service.supplierStatement(supplierId);
}

/// مستودع الصندوق والمصروفات.
class CashRepository {
  CashRepository(this._service);

  final AccountingService _service;

  Future<int> cashBalanceMinor() => _service.cashBalanceMinor();

  Future<int> recordExpense({
    required String category,
    required int amountMinor,
    required String currency,
    required double exchangeRate,
    String? notes,
    int? cashAccountId,
  }) =>
      _service.recordExpense(
        category: category,
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: exchangeRate,
        notes: notes,
        cashAccountId: cashAccountId,
      );

  Future<List<Map<String, Object?>>> listExpenses({
    int limit = 50,
    int offset = 0,
    String? from,
    String? to,
    String? category,
  }) =>
      _service.listExpenses(
        limit: limit,
        offset: offset,
        from: from,
        to: to,
        category: category,
      );

  Future<List<String>> listExpenseCategories() =>
      _service.listExpenseCategories();

  Future<Map<String, int>> todayTotals() => _service.todayTotals();
}

/// مستودع التقارير المالية.
class ReportsRepository {
  ReportsRepository(this._service);

  final AccountingService _service;

  Future<Map<String, int>> profitLoss({
    required String from,
    required String to,
  }) =>
      _service.profitLoss(from: from, to: to);

  Future<Map<String, int>> balanceSheet({String? asOf}) =>
      _service.balanceSheet(asOf: asOf);

  Future<Map<String, int>> cashFlow({
    required String from,
    required String to,
  }) =>
      _service.cashFlow(from: from, to: to);

  Future<List<Map<String, Object?>>> trialBalance({String? asOf}) =>
      _service.trialBalance(asOf: asOf);
}

/// مستودع الإعدادات وأسعار الصرف.
class SettingsRepository {
  SettingsRepository(this._service);

  final AccountingService _service;

  Future<String?> getSetting(String key) => _service.getSetting(key);

  Future<void> setSetting(String key, String value) =>
      _service.setSetting(key, value);

  Future<double> getTaxRate() => _service.getTaxRate();

  Future<void> setTaxRate(double rate) => _service.setTaxRate(rate);

  Future<int> getDecimalPlaces() => _service.getDecimalPlaces();

  Future<void> setDecimalPlaces(int places) =>
      _service.setDecimalPlaces(places);

  Future<String> getBaseCurrency() => _service.getBaseCurrency();

  Future<double> getExchangeRate(String currency) =>
      _service.getExchangeRate(currency);

  Future<void> setExchangeRate(String currency, double rate) =>
      _service.setExchangeRate(currency, rate);

  Future<int> getOpeningCapitalMinor() =>
      _service.getOpeningCapitalMinor();

  Future<void> setOpeningCapitalMinor(int value) =>
      _service.setOpeningCapitalMinor(value);
}
