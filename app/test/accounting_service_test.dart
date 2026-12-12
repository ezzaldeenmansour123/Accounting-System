// اختبارات النواة (قاعدة البيانات + المنطق المحاسبي) على قاعدة في
// الذاكرة عبر sqflite_common_ffi — بلا Flutter UI وبلا بيانات وهمية.
// كل اختبار يفتح قاعدة جديدة ويغلقها في tearDown.

import 'dart:io';

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/backup.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

/// صنف "سكر": الوحدة الأساسية قطعة، والكرتون = 20 قطعة.
Future<int> seedSugar(AccountingService service) async {
  final int itemId = await service.createItem(
    name: 'سكر',
    category: 'مواد غذائية',
    baseUnit: 'قطعة',
    minStock: 10,
    hasExpiry: true,
  );
  await service.addUnit(
    itemId: itemId,
    unit: 'قطعة',
    factorToBase: 1,
    buyPriceMinor: 80,
    sellPriceMinor: 100,
  );
  await service.addUnit(
    itemId: itemId,
    unit: 'كرتون',
    factorToBase: 20,
    buyPriceMinor: 1500,
    sellPriceMinor: 1800,
  );
  return itemId;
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

  test('(a) item with two units and expiry batch has correct stock',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 200,
      costMinorPerBase: 75,
    );
    expect(await service.stockOf(itemId, 1), 200);
    final List<Map<String, Object?>> units =
        await service.listItemUnits(itemId);
    expect(units.length, 2);
    final Map<String, Object?> carton = units.firstWhere(
      (Map<String, Object?> unit) => unit['unit'] == 'كرتون',
    );
    expect((carton['factor_to_base'] as num).toDouble(), 20);
  });

  test('(b) credit sale of 10 cartons decreases stock and raises balance',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 200,
      costMinorPerBase: 75,
    );
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final InvoiceResult result = await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1800,
        ),
      ],
    );
    expect(result.totalMinor, 18000);
    expect(result.creditLimitExceeded, isFalse);
    expect(await service.stockOf(itemId, 1), 0);
    expect(await service.customerBalanceMinor(customerId), 18000);
  });

  test('(c) purchase invoice increases stock and supplier balance',
      () async {
    final int itemId = await seedSugar(service);
    final int supplierId = await service.createSupplier(name: 'مورد اختبار');
    final InvoiceResult result = await service.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 5,
          unitPriceMinor: 1500,
        ),
      ],
    );
    expect(result.totalMinor, 7500);
    expect(await service.stockOf(itemId, 1), 100);
    expect(await service.supplierBalanceMinor(supplierId), 7500);
  });

  test('(d) sales return restores stock and decreases customer balance',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 200,
      costMinorPerBase: 75,
    );
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final InvoiceResult sale = await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1800,
        ),
      ],
    );
    await service.salesReturn(
      invoiceId: sale.invoiceId,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 2,
          unitPriceMinor: 1800,
        ),
      ],
    );
    expect(await service.stockOf(itemId, 1), 40);
    expect(await service.customerBalanceMinor(customerId), 14400);
  });

  test('(e) collection payment decreases balance and increases cash',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 200,
      costMinorPerBase: 75,
    );
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1800,
        ),
      ],
    );
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    expect(await service.customerBalanceMinor(customerId), 13000);
    expect(await service.cashBalanceMinor(), 5000);
    final Map<String, int> totals = await service.todayTotals();
    expect(totals['sales'], 18000);
    expect(totals['payments'], 5000);
  });

  test('(f) backup round-trip restores identical balances and stock',
      () async {
    final int itemId = await seedSugar(service);
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final int supplierId = await service.createSupplier(name: 'مورد اختبار');
    await service.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1500,
        ),
      ],
    );
    await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 4,
          unitPriceMinor: 1800,
        ),
      ],
    );
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 2000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    final double stockBefore = await service.stockOf(itemId, 1);
    final int customerBefore =
        await service.customerBalanceMinor(customerId);
    final int supplierBefore =
        await service.supplierBalanceMinor(supplierId);
    final int cashBefore = await service.cashBalanceMinor();

    final Directory temp =
        await Directory.systemTemp.createTemp('accounting-backup-test');
    try {
      final File backupFile =
          await BackupService(db).exportToDirectory(temp);
      expect(await backupFile.exists(), isTrue);

      final AppDatabase freshDb = AppDatabase();
      await freshDb.open(path: ':memory:');
      final AccountingService fresh = AccountingService(freshDb);
      try {
        await BackupService(freshDb).importFrom(backupFile);
        expect(await fresh.stockOf(itemId, 1), stockBefore);
        expect(
          await fresh.customerBalanceMinor(customerId),
          customerBefore,
        );
        expect(
          await fresh.supplierBalanceMinor(supplierId),
          supplierBefore,
        );
        expect(await fresh.cashBalanceMinor(), cashBefore);
        expect((await fresh.listItems()).length, 1);
      } finally {
        await freshDb.close();
      }
    } finally {
      await temp.delete(recursive: true);
    }
  });

  test('(g) transfer moves stock between warehouses with same cost',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 100,
      costMinorPerBase: 60,
    );
    final int second = await service.createWarehouse('المستودع الثاني');
    await service.createTransfer(
      fromWarehouseId: 1,
      toWarehouseId: second,
      itemId: itemId,
      qtyBase: 30,
      transportCostMinor: 500,
    );
    expect(await service.stockOf(itemId, 1), 70);
    expect(await service.stockOf(itemId, second), 30);
    final List<Map<String, Object?>> destBatches =
        await db.db.query(
      'item_batches',
      where: 'item_id = ? AND warehouse_id = ?',
      whereArgs: <Object?>[itemId, second],
    );
    expect(destBatches.length, 1);
    expect(destBatches.first['cost_minor_per_base'], 60);
    expect(destBatches.first['expiry_date'], '2027-06-01');
    // transport cost was recorded as a 'نقل' expense in base currency.
    final List<Map<String, Object?>> expenses =
        await db.db.query('expenses', where: 'category = ?',
            whereArgs: <Object?>['نقل']);
    expect(expenses.length, 1);
    expect(expenses.first['amount_minor'], 500);
  });

  test('(h) FEFO consumes the earliest-expiry batch first', () async {
    final int itemId = await seedSugar(service);
    final int laterBatch = await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 50,
      costMinorPerBase: 75,
    );
    final int earlierBatch = await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2026-12-15',
      qtyBase: 50,
      costMinorPerBase: 70,
    );
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'قطعة',
          qty: 60,
          unitPriceMinor: 100,
        ),
      ],
    );
    Future<double> batchRemaining(int batchId) async {
      final List<Map<String, Object?>> rows = await db.db.rawQuery(
        'SELECT COALESCE(SUM(qty_base), 0) AS v FROM stock_moves '
        'WHERE batch_id = ?',
        <Object?>[batchId],
      );
      return (rows.first['v'] as num).toDouble();
    }

    expect(await batchRemaining(earlierBatch), 0);
    expect(await batchRemaining(laterBatch), 40);
    expect(await service.stockOf(itemId, 1), 40);
  });

  test('(i) insufficient stock throws; credit limit exceeded is flagged',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 200,
      costMinorPerBase: 75,
    );
    final int customerId = await service.createCustomer(
      name: 'عميل اختبار',
      creditLimitMinor: 10000,
    );
    // 11 cartons = 220 base units, but only 200 in stock.
    await expectLater(
      service.createSalesInvoice(
        customerId: customerId,
        warehouseId: 1,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: itemId,
            unit: 'كرتون',
            qty: 11,
            unitPriceMinor: 1800,
          ),
        ],
      ),
      throwsA(
        isA<StateError>().having(
          (StateError e) => e.message,
          'message',
          contains('insufficient stock'),
        ),
      ),
    );
    // The failed invoice must not have left any trace.
    expect(await service.listSalesInvoices(), isEmpty);
    expect(await service.stockOf(itemId, 1), 200);
    // 10 cartons = 18000 minor, over the 10000 limit: flagged, not thrown.
    final InvoiceResult result = await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1800,
        ),
      ],
    );
    expect(result.creditLimitExceeded, isTrue);
  });

  test('(j) purchase return reduces stock and supplier balance', () async {
    final int itemId = await seedSugar(service);
    final int supplierId = await service.createSupplier(name: 'مورد اختبار');
    final InvoiceResult purchase = await service.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 5,
          unitPriceMinor: 1500,
        ),
      ],
    );
    await service.purchaseReturn(
      invoiceId: purchase.invoiceId,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 1,
          unitPriceMinor: 1500,
        ),
      ],
    );
    expect(await service.stockOf(itemId, 1), 80);
    expect(await service.supplierBalanceMinor(supplierId), 6000);
  });

  test('cash customer must pay the full total', () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 20,
      costMinorPerBase: 75,
    );
    await expectLater(
      service.createSalesInvoice(
        warehouseId: 1,
        currency: 'SAR',
        exchangeRate: 1.0,
        paidMinor: 0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: itemId,
            unit: 'قطعة',
            qty: 1,
            unitPriceMinor: 100,
          ),
        ],
      ),
      throwsArgumentError,
    );
    final InvoiceResult paid = await service.createSalesInvoice(
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      paidMinor: 100,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'قطعة',
          qty: 1,
          unitPriceMinor: 100,
        ),
      ],
    );
    expect(paid.totalMinor, 100);
    expect(await service.cashBalanceMinor(), 100);
  });

  test('sales return beyond sold quantity throws', () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 200,
      costMinorPerBase: 75,
    );
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final InvoiceResult sale = await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 2,
          unitPriceMinor: 1800,
        ),
      ],
    );
    await expectLater(
      service.salesReturn(
        invoiceId: sale.invoiceId,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: itemId,
            unit: 'كرتون',
            qty: 3,
            unitPriceMinor: 1800,
          ),
        ],
      ),
      throwsArgumentError,
    );
  });

  test('low stock and expiring batches are reported', () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2026-12-10',
      qtyBase: 5,
      costMinorPerBase: 75,
    );
    final List<Map<String, Object?>> low = await service.lowStockItems();
    expect(low.length, 1);
    expect(low.first['item_id'], itemId);
    expect((low.first['total_qty'] as num).toDouble(), 5);
    final List<Map<String, Object?>> expiring =
        await service.expiringBatches(withinDays: 30);
    expect(expiring.length, 1);
    expect(expiring.first['batch_id'], isNotNull);
    expect(expiring.first['expiry_date'], '2026-12-10');
  });

  test('seeded data: main branch, main warehouse, SAR base', () async {
    expect(await service.getBaseCurrency(), 'SAR');
    expect(await service.getExchangeRate('USD'), 3.75);
    expect(await service.getSetting('rates_verified'), '0');
    final List<Map<String, Object?>> warehouses =
        await service.listWarehouses();
    expect(warehouses.length, 1);
    expect(warehouses.first['name'], 'المستودع الرئيسي');
  });
}
