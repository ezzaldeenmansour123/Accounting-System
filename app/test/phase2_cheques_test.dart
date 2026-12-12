// اختبارات الشيكات (المرحلة 2) — على قاعدة في الذاكرة بمخطط v2.
// كل اختبار يفتح قاعدة جديدة ويغلقها في tearDown.

import 'package:accounting/core/accounting_service.dart';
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

/// فاتورة بيع آجلة لعميل بإجمالي [totalMinor] (كرتون سكر بسعر 1800).
Future<InvoiceResult> seedSale(
  AccountingService service,
  int customerId,
  int totalMinor,
) async {
  final int itemId = await seedSugar(service);
  await service.createBatch(
    itemId: itemId,
    warehouseId: 1,
    expiryDate: '2027-06-01',
    qtyBase: 1000,
    costMinorPerBase: 75,
  );
  return service.createSalesInvoice(
    customerId: customerId,
    warehouseId: 1,
    currency: 'SAR',
    exchangeRate: 1.0,
    lines: <InvoiceLineInput>[
      InvoiceLineInput(
        itemId: itemId,
        unit: 'كرتون',
        qty: totalMinor / 1800,
        unitPriceMinor: 1800,
      ),
    ],
  );
}

/// فاتورة شراء آجلة لمورّد بإجمالي [totalMinor] (كرتون سكر بسعر 1500).
Future<InvoiceResult> seedPurchase(
  AccountingService service,
  int supplierId,
  int totalMinor,
) async {
  final int itemId = await seedSugar(service);
  return service.createPurchaseInvoice(
    supplierId: supplierId,
    warehouseId: 1,
    currency: 'SAR',
    exchangeRate: 1.0,
    lines: <InvoiceLineInput>[
      InvoiceLineInput(
        itemId: itemId,
        unit: 'كرتون',
        qty: totalMinor / 1500,
        unitPriceMinor: 1500,
      ),
    ],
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

  test('create received and issued cheques starts pending', () async {
    final int customerId = await service.createCustomer(name: 'عميل شيكات');
    final int supplierId = await service.createSupplier(name: 'مورد شيكات');
    final String today = todayIsoString();
    final int receivedId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      chequeNo: 'CH-100',
      bankName: 'بنك الراجحي',
      issueDate: today,
      dueDate: daysFromTodayIsoString(10),
    );
    expect(receivedId, greaterThan(0));
    final int issuedId = await service.createCheque(
      direction: 'issued',
      partyType: 'supplier',
      partyId: supplierId,
      amountMinor: 8000,
      chequeNo: 'CH-200',
      bankName: 'بنك الأهلي',
      issueDate: today,
      dueDate: daysFromTodayIsoString(5),
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    expect(issuedId, greaterThan(0));
    final List<Map<String, Object?>> rows =
        await service.listCheques(limit: 10);
    expect(rows.length, 2);
    final Map<String, Object?> received = rows.firstWhere(
      (Map<String, Object?> row) => row['id'] == receivedId,
    );
    expect(received['status'], 'pending');
    expect(received['direction'], 'received');
    expect(received['cheque_no'], 'CH-100');
    expect(received['party_name'], 'عميل شيكات');
    expect(received['cleared_payment_id'], isNull);
    final Map<String, Object?> issued = rows.firstWhere(
      (Map<String, Object?> row) => row['id'] == issuedId,
    );
    expect(issued['party_name'], 'مورد شيكات');
  });

  test('createCheque validation errors', () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    final String today = todayIsoString();
    // اتجاه غير صالح.
    await expectLater(
      service.createCheque(
        direction: 'other',
        partyType: 'customer',
        partyId: customerId,
        amountMinor: 1000,
        issueDate: today,
        dueDate: today,
      ),
      throwsArgumentError,
    );
    // نوع طرف غير صالح.
    await expectLater(
      service.createCheque(
        direction: 'received',
        partyType: 'bank',
        partyId: customerId,
        amountMinor: 1000,
        issueDate: today,
        dueDate: today,
      ),
      throwsArgumentError,
    );
    // طرف غير موجود.
    await expectLater(
      service.createCheque(
        direction: 'received',
        partyType: 'customer',
        partyId: 9999,
        amountMinor: 1000,
        issueDate: today,
        dueDate: today,
      ),
      throwsArgumentError,
    );
    await expectLater(
      service.createCheque(
        direction: 'issued',
        partyType: 'supplier',
        partyId: 9999,
        amountMinor: 1000,
        issueDate: today,
        dueDate: today,
      ),
      throwsArgumentError,
    );
    // مبلغ غير موجب.
    await expectLater(
      service.createCheque(
        direction: 'received',
        partyType: 'customer',
        partyId: customerId,
        amountMinor: 0,
        issueDate: today,
        dueDate: today,
      ),
      throwsArgumentError,
    );
    // الاستحقاق قبل الإصدار.
    await expectLater(
      service.createCheque(
        direction: 'received',
        partyType: 'customer',
        partyId: customerId,
        amountMinor: 1000,
        issueDate: today,
        dueDate: daysFromTodayIsoString(-1),
      ),
      throwsArgumentError,
    );
  });

  test('clear received cheque drops customer balance and raises cash',
      () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    await seedSale(service, customerId, 18000);
    expect(await service.customerBalanceMinor(customerId), 18000);
    expect(await service.cashBalanceMinor(), 0);
    final int chequeId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      chequeNo: 'CH-1',
      issueDate: todayIsoString(),
      dueDate: daysFromTodayIsoString(3),
    );
    final int paymentId = await service.clearCheque(chequeId);
    expect(paymentId, greaterThan(0));
    expect(await service.customerBalanceMinor(customerId), 13000);
    expect(await service.cashBalanceMinor(), 5000);
    final List<Map<String, Object?>> rows =
        await service.listCheques(status: 'cleared');
    expect(rows.length, 1);
    expect(rows.first['id'], chequeId);
    expect(rows.first['cleared_payment_id'], paymentId);
    expect(rows.first['cash_account_id'], isNotNull);
    // الدفعة نفسها مسجلة بطريقة 'شيك'.
    final List<Map<String, Object?>> payments =
        await service.listPartyPayments('customer', customerId);
    expect(payments.length, 1);
    expect(payments.first['id'], paymentId);
    expect(payments.first['method'], 'شيك');
    expect(payments.first['amount_minor'], 5000);
  });

  test('clear issued cheque drops supplier balance and cash', () async {
    final int supplierId = await service.createSupplier(name: 'مورد');
    await seedPurchase(service, supplierId, 15000);
    expect(await service.supplierBalanceMinor(supplierId), 15000);
    final int cashBefore = await service.cashBalanceMinor();
    final int chequeId = await service.createCheque(
      direction: 'issued',
      partyType: 'supplier',
      partyId: supplierId,
      amountMinor: 8000,
      chequeNo: 'CH-9',
      issueDate: todayIsoString(),
      dueDate: daysFromTodayIsoString(3),
    );
    await service.clearCheque(chequeId);
    expect(await service.supplierBalanceMinor(supplierId), 7000);
    expect(await service.cashBalanceMinor(), cashBefore - 8000);
    final List<Map<String, Object?>> payments =
        await service.listPartyPayments('supplier', supplierId);
    expect(payments.length, 1);
    expect(payments.first['method'], 'شيك');
  });

  test('clear twice throws StateError', () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    final int chequeId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 1000,
      issueDate: todayIsoString(),
      dueDate: todayIsoString(),
    );
    await service.clearCheque(chequeId);
    await expectLater(
      service.clearCheque(chequeId),
      throwsStateError,
    );
  });

  test('bounce pending cheque changes status only', () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    await seedSale(service, customerId, 18000);
    final int balanceBefore =
        await service.customerBalanceMinor(customerId);
    final int cashBefore = await service.cashBalanceMinor();
    final int chequeId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      issueDate: todayIsoString(),
      dueDate: todayIsoString(),
    );
    await service.bounceCheque(chequeId);
    expect(await service.customerBalanceMinor(customerId), balanceBefore);
    expect(await service.cashBalanceMinor(), cashBefore);
    final List<Map<String, Object?>> rows =
        await service.listCheques(status: 'bounced');
    expect(rows.length, 1);
    expect(rows.first['id'], chequeId);
    expect(rows.first['cleared_payment_id'], isNull);
    // ارتجاع المرتجع مرفوض.
    await expectLater(
      service.bounceCheque(chequeId),
      throwsStateError,
    );
    await expectLater(
      service.returnCheque(chequeId),
      throwsStateError,
    );
  });

  test('bounce cleared cheque restores pre-clear balances', () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    await seedSale(service, customerId, 18000);
    final int chequeId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      issueDate: todayIsoString(),
      dueDate: todayIsoString(),
    );
    final int balanceBeforeClear =
        await service.customerBalanceMinor(customerId);
    final int cashBeforeClear = await service.cashBalanceMinor();
    await service.clearCheque(chequeId);
    expect(await service.customerBalanceMinor(customerId), 13000);
    expect(await service.cashBalanceMinor(), 5000);
    await service.bounceCheque(chequeId);
    expect(await service.customerBalanceMinor(customerId), balanceBeforeClear);
    expect(await service.cashBalanceMinor(), cashBeforeClear);
    final List<Map<String, Object?>> rows =
        await service.listCheques(status: 'bounced');
    expect(rows.first['id'], chequeId);
    // القيد العكسي السالب موجود بطريقة 'شيك مرتجع'.
    final List<Map<String, Object?>> payments =
        await service.listPartyPayments('customer', customerId);
    expect(payments.length, 2);
    final Map<String, Object?> reversal = payments.firstWhere(
      (Map<String, Object?> row) => row['method'] == 'شيك مرتجع',
    );
    expect(reversal['amount_minor'], -5000);
    // حركة صندوق معاكسة (خروج) مسجلة.
    final List<Map<String, Object?>> movements = await db.db.query(
      'cash_movements',
      where: 'type = ? AND ref_type = ? AND ref_id = ?',
      whereArgs: <Object?>['cheque_bounce', 'cheque', chequeId],
    );
    expect(movements.length, 1);
    expect(movements.first['direction'], 'out');
    expect(movements.first['amount_minor'], 5000);
  });

  test('bounce cleared issued cheque restores supplier balance and cash',
      () async {
    final int supplierId = await service.createSupplier(name: 'مورد');
    await seedPurchase(service, supplierId, 15000);
    final int chequeId = await service.createCheque(
      direction: 'issued',
      partyType: 'supplier',
      partyId: supplierId,
      amountMinor: 8000,
      issueDate: todayIsoString(),
      dueDate: todayIsoString(),
    );
    final int balanceBefore =
        await service.supplierBalanceMinor(supplierId);
    final int cashBefore = await service.cashBalanceMinor();
    await service.clearCheque(chequeId);
    expect(await service.supplierBalanceMinor(supplierId), 7000);
    await service.bounceCheque(chequeId);
    expect(await service.supplierBalanceMinor(supplierId), balanceBefore);
    expect(await service.cashBalanceMinor(), cashBefore);
    // العكس هنا حركة دخول (استرداد ما صُرف).
    final List<Map<String, Object?>> movements = await db.db.query(
      'cash_movements',
      where: 'type = ? AND ref_type = ? AND ref_id = ?',
      whereArgs: <Object?>['cheque_bounce', 'cheque', chequeId],
    );
    expect(movements.length, 1);
    expect(movements.first['direction'], 'in');
  });

  test('return cleared cheque reverses money with status returned',
      () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    await seedSale(service, customerId, 18000);
    final int chequeId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      issueDate: todayIsoString(),
      dueDate: todayIsoString(),
    );
    final int balanceBefore =
        await service.customerBalanceMinor(customerId);
    final int cashBefore = await service.cashBalanceMinor();
    await service.clearCheque(chequeId);
    await service.returnCheque(chequeId);
    expect(await service.customerBalanceMinor(customerId), balanceBefore);
    expect(await service.cashBalanceMinor(), cashBefore);
    final List<Map<String, Object?>> rows =
        await service.listCheques(status: 'returned');
    expect(rows.length, 1);
    expect(rows.first['id'], chequeId);
    await expectLater(
      service.returnCheque(chequeId),
      throwsStateError,
    );
  });

  test('return pending cheque changes status only', () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    final int chequeId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 1000,
      issueDate: todayIsoString(),
      dueDate: todayIsoString(),
    );
    final int cashBefore = await service.cashBalanceMinor();
    await service.returnCheque(chequeId);
    expect(await service.cashBalanceMinor(), cashBefore);
    expect(
      (await service.listPartyPayments('customer', customerId)).length,
      0,
    );
    final List<Map<String, Object?>> rows =
        await service.listCheques(status: 'returned');
    expect(rows.first['id'], chequeId);
  });

  test('dueCheques finds due and overdue pending only', () async {
    final int customerId = await service.createCustomer(name: 'عميل');
    Future<int> addCheque(String due, {String status = 'pending'}) async {
      final int id = await service.createCheque(
        direction: 'received',
        partyType: 'customer',
        partyId: customerId,
        amountMinor: 1000,
        issueDate: daysFromTodayIsoString(-10),
        dueDate: due,
      );
      if (status == 'cleared') {
        await service.clearCheque(id);
      } else if (status == 'bounced') {
        await service.bounceCheque(id);
      }
      return id;
    }

    final int overdueId =
        await addCheque(daysFromTodayIsoString(-5));
    final int dueSoonId = await addCheque(daysFromTodayIsoString(3));
    final int laterId = await addCheque(daysFromTodayIsoString(10));
    final int clearedSoonId =
        await addCheque(daysFromTodayIsoString(2), status: 'cleared');
    final int bouncedOverdueId =
        await addCheque(daysFromTodayIsoString(-2), status: 'bounced');

    final List<Map<String, Object?>> due = await service.dueCheques();
    final Set<int> dueIds =
        due.map((Map<String, Object?> row) => row['id'] as int).toSet();
    expect(dueIds, containsAll(<int>[overdueId, dueSoonId]));
    expect(dueIds.contains(laterId), isFalse);
    expect(dueIds.contains(clearedSoonId), isFalse);
    expect(dueIds.contains(bouncedOverdueId), isFalse);
    // مرتبة بتاريخ الاستحقاق: المتأخر أولاً.
    expect(due.first['id'], overdueId);
    expect(due.first['party_name'], 'عميل');

    // withinDays = 0: المتأخر فقط.
    final List<Map<String, Object?>> dueNow =
        await service.dueCheques(withinDays: 0);
    final Set<int> dueNowIds =
        dueNow.map((Map<String, Object?> row) => row['id'] as int).toSet();
    expect(dueNowIds, <int>{overdueId});
  });

  test('listCheques filters by direction, status and query', () async {
    final int customerId = await service.createCustomer(name: 'أحمد العميل');
    final int supplierId = await service.createSupplier(name: 'خالد المورد');
    final String today = todayIsoString();
    final int receivedId = await service.createCheque(
      direction: 'received',
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 1000,
      chequeNo: 'RC-555',
      bankName: 'بنك الراجحي',
      issueDate: today,
      dueDate: daysFromTodayIsoString(4),
    );
    final int issuedId = await service.createCheque(
      direction: 'issued',
      partyType: 'supplier',
      partyId: supplierId,
      amountMinor: 2000,
      chequeNo: 'IS-777',
      bankName: 'بنك الأهلي',
      issueDate: today,
      dueDate: daysFromTodayIsoString(4),
    );
    await service.clearCheque(issuedId);

    expect(
      (await service.listCheques(direction: 'received')).length,
      1,
    );
    expect(
      (await service.listCheques(direction: 'issued')).first['id'],
      issuedId,
    );
    expect(
      (await service.listCheques(status: 'cleared')).length,
      1,
    );
    expect(
      (await service.listCheques(status: 'pending')).first['id'],
      receivedId,
    );
    // بحث ببداية رقم الشيك.
    final List<Map<String, Object?>> byNo =
        await service.listCheques(query: 'RC-5');
    expect(byNo.length, 1);
    expect(byNo.first['id'], receivedId);
    // بحث ببداية اسم البنك.
    expect(
      (await service.listCheques(query: 'بنك الأهلي')).length,
      1,
    );
    // بحث ببداية اسم الطرف.
    final List<Map<String, Object?>> byName =
        await service.listCheques(query: 'أحمد');
    expect(byName.length, 1);
    expect(byName.first['party_name'], 'أحمد العميل');
    // ترقيم الصفحات.
    final List<Map<String, Object?>> page1 =
        await service.listCheques(limit: 1, offset: 0);
    final List<Map<String, Object?>> page2 =
        await service.listCheques(limit: 1, offset: 1);
    expect(page1.length, 1);
    expect(page2.length, 1);
    expect(page1.first['id'], isNot(page2.first['id']));
  });
}
