// اختبارات التحصيلات وأعمار الديون (المرحلة 2) — على قاعدة في
// الذاكرة بمخطط v2.
// ملاحظة: فواتير الاختبار تُدرج بـ SQL مباشر بتواريخ/استحقاقات
// صريحة، لأن createSalesInvoice/createPurchaseInvoice في v1 يضعان
// تاريخ اليوم فقط؛ وسيضيف عامل النواة معامل dueDate في v2 —
// والإدراج المباشر يستخدم نفس الأعمدة التي تكتبها الخدمة.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

String daysAgo(int n) => daysFromTodayIsoString(-n);
String daysAhead(int n) => daysFromTodayIsoString(n);

Future<int> insertSalesInvoice(
  Database db, {
  required int customerId,
  required String date,
  String? dueDate,
  required int totalMinor,
  int paidMinor = 0,
}) async {
  return db.insert('sales_invoices', <String, Object?>{
    'customer_id': customerId,
    'warehouse_id': 1,
    'date': date,
    'due_date': dueDate,
    'currency': 'SAR',
    'exchange_rate': 1.0,
    'subtotal_minor': totalMinor,
    'discount_minor': 0,
    'transport_minor': 0,
    'total_minor': totalMinor,
    'paid_minor': paidMinor,
    'status': 'approved',
  });
}

Future<int> insertPurchaseInvoice(
  Database db, {
  required int supplierId,
  required String date,
  String? dueDate,
  required int totalMinor,
  int paidMinor = 0,
}) async {
  return db.insert('purchase_invoices', <String, Object?>{
    'supplier_id': supplierId,
    'warehouse_id': 1,
    'date': date,
    'due_date': dueDate,
    'currency': 'SAR',
    'exchange_rate': 1.0,
    'subtotal_minor': totalMinor,
    'discount_minor': 0,
    'transport_minor': 0,
    'total_minor': totalMinor,
    'paid_minor': paidMinor,
    'status': 'approved',
  });
}

Future<int> insertSalesReturn(
  Database db, {
  required int invoiceId,
  required int totalMinor,
}) async {
  return db.insert('sales_returns', <String, Object?>{
    'invoice_id': invoiceId,
    'warehouse_id': 1,
    'date': todayIsoString(),
    'total_minor': totalMinor,
  });
}

Future<int> insertPurchaseReturn(
  Database db, {
  required int invoiceId,
  required int totalMinor,
}) async {
  return db.insert('purchase_returns', <String, Object?>{
    'invoice_id': invoiceId,
    'warehouse_id': 1,
    'date': todayIsoString(),
    'total_minor': totalMinor,
  });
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

  test('outstanding math: paid + return + linked + unlinked FIFO',
      () async {
    final int customerId = await service.createCustomer(name: 'عميل أ');
    // فاتورة 1 (الأقدم): 10000 − مدفوع عندها 2000 − مرتجع 1000
    // − دفعة مرتبطة 2000 = 5000 قبل غير المرتبطة.
    final int inv1 = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(60),
      dueDate: daysAgo(60),
      totalMinor: 10000,
      paidMinor: 2000,
    );
    await insertSalesReturn(db.db, invoiceId: inv1, totalMinor: 1000);
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 2000,
      currency: 'SAR',
      exchangeRate: 1.0,
      refInvoiceId: inv1,
    );
    // فاتورة 2 (الأحدث): 6000 كاملة.
    final int inv2 = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(10),
      dueDate: daysAgo(10),
      totalMinor: 6000,
    );
    // دفعة غير مرتبطة 4000 → FIFO إلى الأقدم (فاتورة 1).
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 4000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );

    final List<Map<String, Object?>> rows =
        await service.outstandingInvoices(partyType: 'customer');
    expect(rows.length, 2);
    // الترتيب بتاريخ الاستحقاق: الأقدم أولاً.
    expect(rows[0]['invoice_id'], inv1);
    expect(rows[0]['outstanding_base_minor'], 1000);
    expect(rows[0]['total_base_minor'], 10000);
    expect(rows[0]['overdue_days'], 60);
    expect(rows[0]['party_name'], 'عميل أ');
    expect(rows[1]['invoice_id'], inv2);
    expect(rows[1]['outstanding_base_minor'], 6000);
    expect(rows[1]['overdue_days'], 10);

    // فاتورة مسددة بالكامل لا تظهر.
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 1000,
      currency: 'SAR',
      exchangeRate: 1.0,
      refInvoiceId: inv1,
    );
    final List<Map<String, Object?>> after =
        await service.outstandingInvoices(partyType: 'customer');
    expect(after.length, 1);
    expect(after.first['invoice_id'], inv2);

    // نوع طرف غير صالح.
    await expectLater(
      service.outstandingInvoices(partyType: 'bank'),
      throwsArgumentError,
    );
    // ترقيم الصفحات بعد حساب FIFO.
    final List<Map<String, Object?>> page =
        await service.outstandingInvoices(
      partyType: 'customer',
      limit: 1,
      offset: 0,
    );
    expect(page.length, 1);
    expect(page.first['invoice_id'], inv2);
  });

  test('collectionsDue returns only due/overdue with due_date set',
      () async {
    final int customerId = await service.createCustomer(name: 'عميل ب');
    final int overdue = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(20),
      dueDate: daysAgo(5),
      totalMinor: 3000,
    );
    final int dueToday = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(10),
      dueDate: todayIsoString(),
      totalMinor: 2000,
    );
    final int future = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(2),
      dueDate: daysAhead(5),
      totalMinor: 4000,
    );
    final int noDue = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(3),
      totalMinor: 5000,
    );
    // فاتورة مسددة مستحقة لا تظهر.
    final int paid = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(30),
      dueDate: daysAgo(10),
      totalMinor: 1000,
      paidMinor: 1000,
    );

    final List<Map<String, Object?>> due0 =
        await service.collectionsDue();
    final Set<int> due0Ids = due0
        .map((Map<String, Object?> row) => row['invoice_id'] as int)
        .toSet();
    expect(due0Ids, <int>{overdue, dueToday});
    expect(due0Ids.contains(future), isFalse);
    expect(due0Ids.contains(noDue), isFalse);
    expect(due0Ids.contains(paid), isFalse);
    final Map<String, Object?> overdueRow = due0.firstWhere(
      (Map<String, Object?> row) => row['invoice_id'] == overdue,
    );
    expect(overdueRow['is_overdue'], isTrue);
    expect(overdueRow['overdue_days'], 5);
    final Map<String, Object?> todayRow = due0.firstWhere(
      (Map<String, Object?> row) => row['invoice_id'] == dueToday,
    );
    expect(todayRow['is_overdue'], isFalse);
    expect(todayRow['overdue_days'], 0);
    // مرتبة بالاستحقاق: الأقدم أولاً.
    expect(due0.first['invoice_id'], overdue);

    // daysAhead = 7 يشمل المستحقة بعد 5 أيام.
    final List<Map<String, Object?>> due7 =
        await service.collectionsDue(daysAhead: 7);
    final Set<int> due7Ids = due7
        .map((Map<String, Object?> row) => row['invoice_id'] as int)
        .toSet();
    expect(due7Ids, <int>{overdue, dueToday, future});
    expect(due7Ids.contains(noDue), isFalse);
  });

  test('recordCollection reduces outstanding and posts cash', () async {
    final int customerId = await service.createCustomer(name: 'عميل ج');
    final int inv = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(15),
      dueDate: daysAgo(15),
      totalMinor: 10000,
    );
    expect(await service.cashBalanceMinor(), 0);
    final int paymentId = await service.recordCollection(
      customerId: customerId,
      amountMinor: 4000,
      refInvoiceId: inv,
    );
    expect(paymentId, greaterThan(0));
    final List<Map<String, Object?>> rows =
        await service.outstandingInvoices(partyType: 'customer');
    expect(rows.length, 1);
    expect(rows.first['outstanding_base_minor'], 6000);
    expect(await service.cashBalanceMinor(), 4000);
    expect(await service.customerBalanceMinor(customerId), 6000);

    // تحصيل بعملة أجنبية: 100 دولار × 3.75 = 375 بالأساس.
    await service.recordCollection(
      customerId: customerId,
      amountMinor: 100,
      currency: 'USD',
    );
    final List<Map<String, Object?>> after =
        await service.outstandingInvoices(partyType: 'customer');
    expect(after.first['outstanding_base_minor'], 6000 - 375);
    expect(await service.cashBalanceMinor(), 4000 + 375);

    // listPartyPayments: الأحدث أولاً.
    final List<Map<String, Object?>> payments =
        await service.listPartyPayments('customer', customerId);
    expect(payments.length, 2);
    expect(payments.first['amount_minor'], 100);
    expect(payments.first['currency'], 'USD');
    expect(payments.last['ref_invoice_id'], inv);
    await expectLater(
      service.listPartyPayments('bank', customerId),
      throwsArgumentError,
    );
  });

  test('aging buckets for customers place invoices correctly', () async {
    final int customerId = await service.createCustomer(name: 'عميل د');
    // due_date = تاريخ الفاتورة في كل حالة حتى يكون العمر معلوماً.
    await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(10),
      dueDate: daysAgo(10),
      totalMinor: 1100,
    ); // 1–30
    await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(40),
      dueDate: daysAgo(40),
      totalMinor: 2200,
    ); // 31–60
    await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(70),
      dueDate: daysAgo(70),
      totalMinor: 3300,
    ); // 61–90
    await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(100),
      dueDate: daysAgo(100),
      totalMinor: 4400,
    ); // 90+
    await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(2),
      dueDate: daysAhead(5),
      totalMinor: 5500,
    ); // current (مستقبلية)
    await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: todayIsoString(),
      totalMinor: 6600,
    ); // current (بلا استحقاق، تاريخ اليوم)

    final Map<String, Object?> report =
        await service.agingReport('customer');
    final List<Map<String, Object?>> parties =
        (report['parties'] as List).cast<Map<String, Object?>>();
    expect(parties.length, 1);
    final Map<String, Object?> party = parties.first;
    expect(party['party_id'], customerId);
    expect(party['party_name'], 'عميل د');
    expect(party['current'], 5500 + 6600);
    expect(party['d1_30'], 1100);
    expect(party['d31_60'], 2200);
    expect(party['d61_90'], 3300);
    expect(party['d90plus'], 4400);
    expect(party['total'], 23100);
    final Map<String, int> totals =
        (report['totals'] as Map).cast<String, int>();
    expect(totals['current'], 12100);
    expect(totals['d1_30'], 1100);
    expect(totals['d31_60'], 2200);
    expect(totals['d61_90'], 3300);
    expect(totals['d90plus'], 4400);
    expect(totals['total'], 23100);
    await expectLater(
      service.agingReport('bank'),
      throwsArgumentError,
    );
  });

  test('aging buckets for suppliers and per-party + grand totals',
      () async {
    final int supplier1 = await service.createSupplier(name: 'مورد 1');
    final int supplier2 = await service.createSupplier(name: 'مورد 2');
    await insertPurchaseInvoice(
      db.db,
      supplierId: supplier1,
      date: daysAgo(10),
      dueDate: daysAgo(10),
      totalMinor: 1000,
    );
    await insertPurchaseInvoice(
      db.db,
      supplierId: supplier1,
      date: daysAgo(100),
      dueDate: daysAgo(100),
      totalMinor: 2000,
    );
    await insertPurchaseInvoice(
      db.db,
      supplierId: supplier2,
      date: daysAgo(5),
      dueDate: daysAhead(10),
      totalMinor: 3000,
    );
    // مرتجع يخفض مستحق المورد 2 إلى 2500.
    final int sup2Inv = await insertPurchaseInvoice(
      db.db,
      supplierId: supplier2,
      date: daysAgo(50),
      dueDate: daysAgo(50),
      totalMinor: 1000,
    );
    await insertPurchaseReturn(db.db, invoiceId: sup2Inv, totalMinor: 400);
    // دفعة مرتبطة تخفض مستحق المورد 1 (فاتورة 1000) إلى 400.
    final List<Map<String, Object?>> sup1Invoices =
        await service.outstandingInvoices(
      partyType: 'supplier',
      partyId: supplier1,
    );
    final int sup1Recent = sup1Invoices
        .firstWhere(
          (Map<String, Object?> row) =>
              row['outstanding_base_minor'] == 1000,
        )['invoice_id'] as int;
    await service.recordPayment(
      partyType: 'supplier',
      partyId: supplier1,
      amountMinor: 600,
      currency: 'SAR',
      exchangeRate: 1.0,
      refInvoiceId: sup1Recent,
    );

    final Map<String, Object?> report =
        await service.agingReport('supplier');
    final List<Map<String, Object?>> parties =
        (report['parties'] as List).cast<Map<String, Object?>>();
    expect(parties.length, 2);
    // مرتبة بـ total تنازلياً: المورد 2 (3100) قبل المورد 1 (2400).
    expect(parties[0]['party_id'], supplier2);
    expect(parties[0]['current'], 3000);
    expect(parties[0]['d31_60'], 600);
    expect(parties[0]['total'], 3600);
    expect(parties[1]['party_id'], supplier1);
    expect(parties[1]['d1_30'], 400);
    expect(parties[1]['d90plus'], 2000);
    expect(parties[1]['total'], 2400);
    final Map<String, int> totals =
        (report['totals'] as Map).cast<String, int>();
    // الإجماليات = مجموع الأطراف شريحةً شريحة.
    expect(totals['current'], 3000);
    expect(totals['d1_30'], 400);
    expect(totals['d31_60'], 600);
    expect(totals['d61_90'], 0);
    expect(totals['d90plus'], 2000);
    expect(totals['total'], 3600 + 2400);
    int sumParties = 0;
    for (final Map<String, Object?> party in parties) {
      sumParties += party['total'] as int;
    }
    expect(sumParties, totals['total']);

    // outstandingInvoices للموردين مع فلتر الطرف.
    final List<Map<String, Object?>> sup2Rows =
        await service.outstandingInvoices(
      partyType: 'supplier',
      partyId: supplier2,
    );
    expect(sup2Rows.length, 2);
    expect(
      sup2Rows.map((Map<String, Object?> r) => r['party_name']).toSet(),
      <String>{'مورد 2'},
    );
  });

  test('aging omits parties with zero outstanding', () async {
    final int customerId = await service.createCustomer(name: 'عميل هـ');
    final int otherId = await service.createCustomer(name: 'عميل و');
    final int inv = await insertSalesInvoice(
      db.db,
      customerId: customerId,
      date: daysAgo(10),
      dueDate: daysAgo(10),
      totalMinor: 2000,
    );
    await insertSalesInvoice(
      db.db,
      customerId: otherId,
      date: daysAgo(10),
      dueDate: daysAgo(10),
      totalMinor: 3000,
    );
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 2000,
      currency: 'SAR',
      exchangeRate: 1.0,
      refInvoiceId: inv,
    );
    final Map<String, Object?> report =
        await service.agingReport('customer');
    final List<Map<String, Object?>> parties =
        (report['parties'] as List).cast<Map<String, Object?>>();
    expect(parties.length, 1);
    expect(parties.first['party_id'], otherId);
    expect(parties.first['total'], 3000);
  });
}
