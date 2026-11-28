// اختبارات القبول — المرحلة 3: الضريبة والكسور ورأس المال (Worker D).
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

/// مستودع + صنف بمخزون + عميل + مورّد.
Future<({int warehouseId, int itemId, int customerId, int supplierId})>
    seedStock(
  AccountingService service, {
  double qty = 100,
}) async {
  final int warehouseId = await service.createWarehouse('المستودع الرئيسي');
  final int itemId = await service.createItem(
    name: 'سكر',
    category: 'مواد غذائية',
    baseUnit: 'قطعة',
  );
  await service.addUnit(
    itemId: itemId,
    unit: 'قطعة',
    factorToBase: 1,
    buyPriceMinor: 80,
    sellPriceMinor: 100,
  );
  await service.createBatch(
    itemId: itemId,
    warehouseId: warehouseId,
    qtyBase: qty,
    costMinorPerBase: 80,
  );
  final int customerId = await service.createCustomer(name: 'عميل اختبار');
  final int supplierId = await service.createSupplier(name: 'مورّد اختبار');
  return (
    warehouseId: warehouseId,
    itemId: itemId,
    customerId: customerId,
    supplierId: supplierId,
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

  group('tax rate setting', () {
    test('default tax rate is 0', () async {
      expect(await service.getTaxRate(), 0.0);
    });

    test('set and get tax rate, including 0 and 100 boundaries', () async {
      await service.setTaxRate(10);
      expect(await service.getTaxRate(), 10.0);
      await service.setTaxRate(15.5);
      expect(await service.getTaxRate(), 15.5);
      await service.setTaxRate(0);
      expect(await service.getTaxRate(), 0.0);
      await service.setTaxRate(100);
      expect(await service.getTaxRate(), 100.0);
    });

    test('setTaxRate rejects out of range values', () async {
      expect(() => service.setTaxRate(-1), throwsArgumentError);
      expect(() => service.setTaxRate(-0.5), throwsArgumentError);
      expect(() => service.setTaxRate(100.01), throwsArgumentError);
      expect(() => service.setTaxRate(101), throwsArgumentError);
      // الرفض لا يغيّر القيمة المحفوظة (ما زالت الافتراضية 0).
      expect(await service.getTaxRate(), 0.0);
    });
  });

  group('tax on invoices', () {
    test('sale invoice at 10%: 4000 - 50 discount, tax 395, +30 transport = 4375',
        () async {
      final seeded = await seedStock(service);
      await service.setTaxRate(10);
      final InvoiceResult result = await service.createSalesInvoice(
        customerId: seeded.customerId,
        warehouseId: seeded.warehouseId,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: seeded.itemId,
            unit: 'قطعة',
            qty: 40,
            unitPriceMinor: 100,
          ),
        ],
        discountMinor: 50,
        transportCostMinor: 30,
      );
      // (4000 - 50) × 10% = 395؛ الإجمالي 4000 - 50 + 395 + 30 = 4375.
      expect(result.taxMinor, 395);
      expect(result.totalMinor, 4375);
      final List<Map<String, Object?>> rows =
          await service.listSalesInvoices();
      expect(rows.length, 1);
      expect(rows.first['subtotal_minor'], 4000);
      expect(rows.first['discount_minor'], 50);
      expect(rows.first['tax_minor'], 395);
      expect(rows.first['transport_minor'], 30);
      expect(rows.first['total_minor'], 4375);
    });

    test('purchase invoice at 10%: subtotal 2000, tax 200, total 2200',
        () async {
      final seeded = await seedStock(service);
      await service.setTaxRate(10);
      final InvoiceResult result = await service.createPurchaseInvoice(
        supplierId: seeded.supplierId,
        warehouseId: seeded.warehouseId,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: seeded.itemId,
            unit: 'قطعة',
            qty: 10,
            unitPriceMinor: 200,
          ),
        ],
      );
      expect(result.taxMinor, 200);
      expect(result.totalMinor, 2200);
      final List<Map<String, Object?>> rows =
          await service.listPurchaseInvoices();
      expect(rows.length, 1);
      expect(rows.first['subtotal_minor'], 2000);
      expect(rows.first['tax_minor'], 200);
      expect(rows.first['total_minor'], 2200);
    });

    test('sale at default rate 0 has zero tax', () async {
      final seeded = await seedStock(service);
      final InvoiceResult result = await service.createSalesInvoice(
        customerId: seeded.customerId,
        warehouseId: seeded.warehouseId,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: seeded.itemId,
            unit: 'قطعة',
            qty: 10,
            unitPriceMinor: 100,
          ),
        ],
      );
      expect(result.taxMinor, 0);
      expect(result.totalMinor, 1000);
    });

    test('old invoice keeps tax 0 and its total after the rate changes',
        () async {
      final seeded = await seedStock(service);
      // الفاتورة الأولى بسعر 0: 10 × 100 = 1000، ضريبة 0.
      final InvoiceResult first = await service.createSalesInvoice(
        customerId: seeded.customerId,
        warehouseId: seeded.warehouseId,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: seeded.itemId,
            unit: 'قطعة',
            qty: 10,
            unitPriceMinor: 100,
          ),
        ],
      );
      expect(first.taxMinor, 0);
      expect(first.totalMinor, 1000);

      // تغيير السعر ثم فاتورة ثانية: ضريبتها 100 وإجماليها 1100.
      await service.setTaxRate(10);
      final InvoiceResult second = await service.createSalesInvoice(
        customerId: seeded.customerId,
        warehouseId: seeded.warehouseId,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: seeded.itemId,
            unit: 'قطعة',
            qty: 10,
            unitPriceMinor: 100,
          ),
        ],
      );
      expect(second.taxMinor, 100);
      expect(second.totalMinor, 1100);

      // الأولى لم تُعَد كتابتها: ضريبتها 0 وإجماليها 1000 كما هو.
      final List<Map<String, Object?>> rows =
          await service.listSalesInvoices();
      expect(rows.length, 2);
      final Map<String, Object?> oldRow = rows.firstWhere(
        (Map<String, Object?> r) => r['id'] == first.invoiceId,
      );
      expect(oldRow['tax_minor'], 0);
      expect(oldRow['total_minor'], 1000);
      expect(oldRow['subtotal_minor'], 1000);
      final Map<String, Object?> newRow = rows.firstWhere(
        (Map<String, Object?> r) => r['id'] == second.invoiceId,
      );
      expect(newRow['tax_minor'], 100);
      expect(newRow['total_minor'], 1100);
    });

    test('purchase tax is computed on subtotal minus discount', () async {
      final seeded = await seedStock(service);
      await service.setTaxRate(10);
      // (2000 - 200) × 10% = 180؛ الإجمالي 2000 - 200 + 180 = 1980.
      final InvoiceResult result = await service.createPurchaseInvoice(
        supplierId: seeded.supplierId,
        warehouseId: seeded.warehouseId,
        currency: 'SAR',
        exchangeRate: 1.0,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: seeded.itemId,
            unit: 'قطعة',
            qty: 10,
            unitPriceMinor: 200,
          ),
        ],
        discountMinor: 200,
      );
      expect(result.taxMinor, 180);
      expect(result.totalMinor, 1980);
    });
  });

  group('decimal places', () {
    test('default is 2; set and get 0..4', () async {
      expect(await service.getDecimalPlaces(), 2);
      await service.setDecimalPlaces(0);
      expect(await service.getDecimalPlaces(), 0);
      await service.setDecimalPlaces(4);
      expect(await service.getDecimalPlaces(), 4);
      await service.setDecimalPlaces(3);
      expect(await service.getDecimalPlaces(), 3);
    });

    test('setDecimalPlaces rejects out of range values', () async {
      expect(() => service.setDecimalPlaces(-1), throwsArgumentError);
      expect(() => service.setDecimalPlaces(5), throwsArgumentError);
      expect(await service.getDecimalPlaces(), 2);
    });
  });

  group('opening capital', () {
    test('default is 0; set and get round-trips', () async {
      expect(await service.getOpeningCapitalMinor(), 0);
      await service.setOpeningCapitalMinor(500000);
      expect(await service.getOpeningCapitalMinor(), 500000);
      await service.setOpeningCapitalMinor(0);
      expect(await service.getOpeningCapitalMinor(), 0);
    });

    test('setOpeningCapitalMinor rejects negative values', () async {
      expect(
        () => service.setOpeningCapitalMinor(-1),
        throwsArgumentError,
      );
      expect(await service.getOpeningCapitalMinor(), 0);
    });
  });
}
