// اختبارات المال والعملات: تنسيق المبالغ والكميات، وتحويل العملات
// بسعر الصرف إلى العملة الأساسية.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:accounting/core/money.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('Money', () {
    test('toMinor/fromMinor round-trip', () {
      expect(Money.toMinor(12.5), 1250);
      expect(Money.toMinor(0.07), 7);
      expect(Money.toMinor(100), 10000);
      expect(Money.fromMinor(1250), 12.5);
      expect(Money.fromMinor(7), 0.07);
    });

    test('format SAR with thousands separator', () {
      expect(Money.format(125050, 'SAR'), '1,250.50 ر.س');
      expect(Money.format(100, 'SAR'), '1.00 ر.س');
      expect(Money.format(0, 'SAR'), '0.00 ر.س');
      expect(Money.format(-5250, 'SAR'), '-52.50 ر.س');
      expect(Money.format(123456789, 'SAR'), '1,234,567.89 ر.س');
    });

    test('format YER and USD symbols', () {
      expect(Money.format(50000, 'YER'), '500.00 ر.ي');
      expect(Money.format(2500, 'USD'), r'25.00 $');
    });

    test('formatQty trims trailing zeros', () {
      expect(Money.formatQty(2.0), '2');
      expect(Money.formatQty(2.5), '2.5');
      expect(Money.formatQty(1.25), '1.25');
      expect(Money.formatQty(0.125), '0.125');
    });

    test('toBaseMinor converts with the exchange rate', () {
      expect(Money.toBaseMinor(10000, 3.75), 37500);
      expect(Money.toBaseMinor(10000, 1.0), 10000);
      expect(Money.toBaseMinor(10000, 0.0099), 99);
    });
  });

  group('exchange rates in the service', () {
    setUpAll(() {
      sqfliteFfiInit();
    });

    late AppDatabase db;
    late AccountingService service;

    setUp(() async {
      db = AppDatabase();
      await db.open(path: ':memory:');
      service = AccountingService(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('USD sale converts the customer balance to SAR at the rate',
        () async {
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
        sellPriceMinor: 1000,
      );
      await service.createBatch(
        itemId: itemId,
        warehouseId: 1,
        qtyBase: 100,
        costMinorPerBase: 800,
      );
      final int customerId =
          await service.createCustomer(name: 'عميل دولار');
      // 10 pieces × 1000 minor USD = 10000 minor USD = $100.00.
      final InvoiceResult result = await service.createSalesInvoice(
        customerId: customerId,
        warehouseId: 1,
        currency: 'USD',
        exchangeRate: 3.75,
        lines: <InvoiceLineInput>[
          InvoiceLineInput(
            itemId: itemId,
            unit: 'قطعة',
            qty: 10,
            unitPriceMinor: 1000,
          ),
        ],
      );
      expect(result.totalMinor, 10000);
      // Balance is returned in base minor units: 10000 × 3.75 = 37500.
      expect(await service.customerBalanceMinor(customerId), 37500);
      // A USD payment of $40.00 reduces the SAR balance by 15000.
      await service.recordPayment(
        partyType: 'customer',
        partyId: customerId,
        amountMinor: 4000,
        currency: 'USD',
        exchangeRate: 3.75,
      );
      expect(await service.customerBalanceMinor(customerId), 22500);
    });

    test('exchange rate get/set round-trips; base currency is SAR',
        () async {
      expect(await service.getBaseCurrency(), 'SAR');
      expect(await service.getExchangeRate('SAR'), 1.0);
      expect(await service.getExchangeRate('USD'), 3.75);
      expect(await service.getExchangeRate('YER'), 0.0099);
      await service.setExchangeRate('USD', 3.76);
      expect(await service.getExchangeRate('USD'), 3.76);
      await service.setSetting('base_currency', 'YER');
      expect(await service.getBaseCurrency(), 'YER');
    });
  });
}
