// اختبارات المرحلة 2 — الصندوق والبنوك (مخطط v2).
// كل اختبار يفتح قاعدة جديدة في الذاكرة ويغلقها في tearDown.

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

Future<int> defaultAccountId(AppDatabase db) async {
  final List<Map<String, Object?>> rows = await db.db.query(
    'cash_accounts',
    columns: <String>['id'],
    where: 'is_default = 1',
    limit: 1,
  );
  return rows.first['id'] as int;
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

  test('default cash account is seeded on a fresh DB', () async {
    final List<Map<String, Object?>> accounts =
        await service.listCashAccounts();
    expect(accounts.length, 1);
    expect(accounts.first['name'], 'الصندوق الرئيسي');
    expect(accounts.first['type'], 'cash');
    expect(accounts.first['currency'], 'SAR');
    expect(accounts.first['is_default'], 1);
    expect(accounts.first['opening_balance_minor'], 0);
    expect(accounts.first['balance_base_minor'], 0);
    expect(await service.cashBalanceMinor(), 0);
    expect(
      await service.cashAccountBalanceMinor(
        accounts.first['id'] as int,
      ),
      0,
    );
    // أدوار v2 الأربعة مزروعة.
    final List<Map<String, Object?>> roles =
        await db.db.query('roles', orderBy: 'name ASC');
    expect(roles.length, 4);
    expect(
      roles.map((Map<String, Object?> r) => r['name']).toList(),
      <String>['accountant', 'admin', 'cashier', 'viewer'],
    );
    final Map<String, Object?> admin = roles.firstWhere(
      (Map<String, Object?> r) => r['name'] == 'admin',
    );
    expect(admin['permissions'], '*');
  });

  test('create cash and bank accounts, USD opening is converted to base',
      () async {
    final int bankId = await service.createCashAccount(
      name: 'بنك الراجحي',
      type: 'bank',
      currency: 'USD',
      openingBalanceMinor: 10000, // 100 دولار × 3.75 = 37500 هللة أساس
    );
    expect(await service.cashAccountBalanceMinor(bankId), 37500);
    final int cashId = await service.createCashAccount(
      name: 'صندوق الفرع',
      type: 'cash',
      openingBalanceMinor: 5000, // SAR افتراضياً
    );
    expect(await service.cashAccountBalanceMinor(cashId), 5000);
    final List<Map<String, Object?>> accounts =
        await service.listCashAccounts();
    expect(accounts.length, 3);
    final Map<String, Object?> bank = accounts.firstWhere(
      (Map<String, Object?> a) => a['id'] == bankId,
    );
    expect(bank['currency'], 'USD');
    expect(bank['balance_base_minor'], 37500);
    // الإجمالي = افتتاحي البنك المحوَّل + افتتاحي الصندوق.
    expect(await service.cashBalanceMinor(), 42500);

    await expectLater(
      service.createCashAccount(name: '  ', type: 'cash'),
      throwsArgumentError,
    );
    await expectLater(
      service.createCashAccount(name: 'x', type: 'vault'),
      throwsArgumentError,
    );
    await expectLater(
      service.createCashAccount(
        name: 'x',
        type: 'cash',
        openingBalanceMinor: -1,
      ),
      throwsArgumentError,
    );
    await expectLater(
      service.cashAccountBalanceMinor(99999),
      throwsArgumentError,
    );
  });

  test('recordPayment posts a cash movement and per-account balances',
      () async {
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final int supplierId = await service.createSupplier(name: 'مورد اختبار');
    final int bankId = await service.createCashAccount(
      name: 'بنك',
      type: 'bank',
    );
    final int paymentId = await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    expect(await service.cashBalanceMinor(), 5000);
    expect(
      await service.cashAccountBalanceMinor(await defaultAccountId(db)),
      5000,
    );
    final List<Map<String, Object?>> movements = await db.db.query(
      'cash_movements',
      where: 'ref_type = ? AND ref_id = ?',
      whereArgs: <Object?>['payment', paymentId],
    );
    expect(movements.length, 1);
    expect(movements.first['direction'], 'in');
    expect(movements.first['type'], 'payment');
    expect(movements.first['amount_minor'], 5000);
    final List<Map<String, Object?>> paymentRows = await db.db.query(
      'payments',
      where: 'id = ?',
      whereArgs: <Object?>[paymentId],
    );
    expect(
      paymentRows.first['cash_account_id'],
      await defaultAccountId(db),
    );

    // سداد لمورّد يخرج من الصندوق.
    await service.recordPayment(
      partyType: 'supplier',
      partyId: supplierId,
      amountMinor: 2000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    expect(await service.cashBalanceMinor(), 3000);

    // دفعة بالدولار إلى حساب بنكي محدد تُحوَّل بسعر صرفها.
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 1000, // 10 دولارات × 3.75 = 3750 أساس
      currency: 'USD',
      exchangeRate: 3.75,
      cashAccountId: bankId,
    );
    expect(await service.cashAccountBalanceMinor(bankId), 3750);
    expect(await service.cashBalanceMinor(), 6750);
  });

  test('invoice paid at creation posts a cash movement, due_date stored',
      () async {
    final int itemId = await seedSugar(service);
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 300,
      costMinorPerBase: 75,
    );
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final int supplierId = await service.createSupplier(name: 'مورد اختبار');

    // بيع نقدي كامل يدخل الصندوق.
    await service.createSalesInvoice(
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
    expect(await service.cashBalanceMinor(), 100);

    // بيع آجل بمدفوع جزئي + تاريخ استحقاق.
    final InvoiceResult sale = await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      paidMinor: 3000,
      dueDate: '2026-12-31',
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1800,
        ),
      ],
    );
    expect(await service.cashBalanceMinor(), 3100);
    final List<Map<String, Object?>> saleRows = await db.db.query(
      'sales_invoices',
      where: 'id = ?',
      whereArgs: <Object?>[sale.invoiceId],
    );
    expect(saleRows.first['due_date'], '2026-12-31');
    final List<Map<String, Object?>> saleMoves = await db.db.query(
      'cash_movements',
      where: 'ref_type = ? AND ref_id = ?',
      whereArgs: <Object?>['sales_invoice', sale.invoiceId],
    );
    expect(saleMoves.length, 1);
    expect(saleMoves.first['direction'], 'in');
    expect(saleMoves.first['type'], 'sale_paid');
    expect(saleMoves.first['amount_minor'], 3000);

    // شراء بمدفوع جزئي يخرج من الصندوق + تاريخ استحقاق.
    final InvoiceResult purchase = await service.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      paidMinor: 1000,
      dueDate: '2027-01-15',
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 5,
          unitPriceMinor: 1500,
        ),
      ],
    );
    expect(await service.cashBalanceMinor(), 2100);
    final List<Map<String, Object?>> purchaseRows = await db.db.query(
      'purchase_invoices',
      where: 'id = ?',
      whereArgs: <Object?>[purchase.invoiceId],
    );
    expect(purchaseRows.first['due_date'], '2027-01-15');
    final List<Map<String, Object?>> purchaseMoves = await db.db.query(
      'cash_movements',
      where: 'ref_type = ? AND ref_id = ?',
      whereArgs: <Object?>['purchase_invoice', purchase.invoiceId],
    );
    expect(purchaseMoves.length, 1);
    expect(purchaseMoves.first['direction'], 'out');
    expect(purchaseMoves.first['type'], 'purchase_paid');
  });

  test('recordExpense posts an out cash movement', () async {
    await service.recordPayment(
      partyType: 'customer',
      partyId: await service.createCustomer(name: 'عميل'),
      amountMinor: 5000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    final int expenseId = await service.recordExpense(
      category: 'إيجار',
      amountMinor: 800,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    expect(await service.cashBalanceMinor(), 4200);
    final List<Map<String, Object?>> moves = await db.db.query(
      'cash_movements',
      where: 'ref_type = ? AND ref_id = ?',
      whereArgs: <Object?>['expense', expenseId],
    );
    expect(moves.length, 1);
    expect(moves.first['direction'], 'out');
    expect(moves.first['type'], 'expense');
    final List<Map<String, Object?>> expenseRows = await db.db.query(
      'expenses',
      where: 'id = ?',
      whereArgs: <Object?>[expenseId],
    );
    expect(
      expenseRows.first['cash_account_id'],
      await defaultAccountId(db),
    );
  });

  test('transferCash moves balances, global cash unchanged, '
      'insufficient funds throws', () async {
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 10000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    final int defaultId = await defaultAccountId(db);
    final int bankId = await service.createCashAccount(
      name: 'بنك',
      type: 'bank',
    );
    expect(await service.cashBalanceMinor(), 10000);

    final int outId = await service.transferCash(
      fromAccountId: defaultId,
      toAccountId: bankId,
      amountMinor: 4000,
    );
    expect(await service.cashAccountBalanceMinor(defaultId), 6000);
    expect(await service.cashAccountBalanceMinor(bankId), 4000);
    expect(await service.cashBalanceMinor(), 10000);
    final List<Map<String, Object?>> legs = await db.db.query(
      'cash_movements',
      where: "type = ? AND ref_type = ? AND ref_id = ?",
      whereArgs: <Object?>['transfer', 'cash_transfer', outId],
      orderBy: 'id ASC',
    );
    expect(legs.length, 2);
    expect(legs[0]['direction'], 'out');
    expect(legs[0]['cash_account_id'], defaultId);
    expect(legs[1]['direction'], 'in');
    expect(legs[1]['cash_account_id'], bankId);
    expect(legs[1]['amount_minor'], 4000);

    await expectLater(
      service.transferCash(
        fromAccountId: defaultId,
        toAccountId: bankId,
        amountMinor: 999999,
      ),
      throwsA(
        isA<StateError>().having(
          (StateError e) => e.message,
          'message',
          contains('insufficient cash'),
        ),
      ),
    );
    // التحويل الفاشل لم يغيّر شيئاً.
    expect(await service.cashAccountBalanceMinor(defaultId), 6000);
    expect(await service.cashAccountBalanceMinor(bankId), 4000);

    await expectLater(
      service.transferCash(
        fromAccountId: defaultId,
        toAccountId: defaultId,
        amountMinor: 100,
      ),
      throwsArgumentError,
    );
    await expectLater(
      service.transferCash(
        fromAccountId: defaultId,
        toAccountId: bankId,
        amountMinor: 0,
      ),
      throwsArgumentError,
    );
    await expectLater(
      service.transferCash(
        fromAccountId: defaultId,
        toAccountId: 99999,
        amountMinor: 100,
      ),
      throwsArgumentError,
    );
  });

  test('cashAccountStatement has correct running balances newest-first',
      () async {
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final int defaultId = await defaultAccountId(db);
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    await service.recordExpense(
      category: 'إيجار',
      amountMinor: 800,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 2000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    final List<Map<String, Object?>> statement =
        await service.cashAccountStatement(defaultId);
    expect(statement.length, 3);
    // الأحدث أولاً: +2000 → 6200، ثم −800 → 4200، ثم +5000 → 5000.
    expect(statement[0]['amount_minor'], 2000);
    expect(statement[0]['balance_after_base_minor'], 6200);
    expect(statement[1]['amount_minor'], 800);
    expect(statement[1]['direction'], 'out');
    expect(statement[1]['balance_after_base_minor'], 4200);
    expect(statement[2]['amount_minor'], 5000);
    expect(statement[2]['balance_after_base_minor'], 5000);
    // الترقيم يحافظ على الرصيد الجاري الصحيح.
    final List<Map<String, Object?>> firstPage =
        await service.cashAccountStatement(defaultId, limit: 1);
    expect(firstPage.length, 1);
    expect(firstPage.first['balance_after_base_minor'], 6200);
    final List<Map<String, Object?>> secondPage =
        await service.cashAccountStatement(defaultId, limit: 1, offset: 1);
    expect(secondPage.length, 1);
    expect(secondPage.first['balance_after_base_minor'], 4200);
  });

  test('cashBalanceMinor equals the old v1 formula on mixed data', () async {
    final int itemId = await seedSugar(service);
    final int customerId = await service.createCustomer(name: 'عميل اختبار');
    final int supplierId = await service.createSupplier(name: 'مورد اختبار');
    await service.createBatch(
      itemId: itemId,
      warehouseId: 1,
      expiryDate: '2027-06-01',
      qtyBase: 500,
      costMinorPerBase: 75,
    );
    // شراء 7500 مدفوع منه 2500 → −2500
    await service.createPurchaseInvoice(
      supplierId: supplierId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      paidMinor: 2500,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 5,
          unitPriceMinor: 1500,
        ),
      ],
    );
    // بيع 18000 مدفوع منه 3000 → +3000
    await service.createSalesInvoice(
      customerId: customerId,
      warehouseId: 1,
      currency: 'SAR',
      exchangeRate: 1.0,
      paidMinor: 3000,
      lines: <InvoiceLineInput>[
        InvoiceLineInput(
          itemId: itemId,
          unit: 'كرتون',
          qty: 10,
          unitPriceMinor: 1800,
        ),
      ],
    );
    // تحصيل 5000 → +5000
    await service.recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: 5000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    // سداد مورّد 2000 → −2000
    await service.recordPayment(
      partyType: 'supplier',
      partyId: supplierId,
      amountMinor: 2000,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    // مصروف 700 → −700
    await service.recordExpense(
      category: 'كهرباء',
      amountMinor: 700,
      currency: 'SAR',
      exchangeRate: 1.0,
    );
    // تحويل مخزون بتكلفة نقل 500 → مصروف نقل يخرج من الصندوق −500
    final int second = await service.createWarehouse('المستودع الثاني');
    await service.createTransfer(
      fromWarehouseId: 1,
      toWarehouseId: second,
      itemId: itemId,
      qtyBase: 30,
      transportCostMinor: 500,
    );
    // المتوقع يدوياً: −2500 +3000 +5000 −2000 −700 −500 = 2300
    const int expected = 2300;
    expect(await service.cashBalanceMinor(), expected);
    // والصيغة القديمة v1 (من الفواتير والدفعات والمصروفات مباشرة)
    // تعطي النتيجة نفسها على البيانات نفسها.
    final List<Map<String, Object?>> oldRows = await db.db.rawQuery(
      'SELECT '
      '(SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
      ' FROM sales_invoices) '
      "+ (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) "
      " FROM payments WHERE party_type = 'customer') "
      '- (SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
      ' FROM purchase_invoices) '
      "- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) "
      " FROM payments WHERE party_type = 'supplier') "
      '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
      ' FROM expenses) AS v',
    );
    expect((oldRows.first['v'] as num).round(), expected);
  });

  test('setActor changes the audit actor', () async {
    service.setActor('omar');
    final int itemId = await service.createItem(
      name: 'صنف',
      category: 'عام',
      baseUnit: 'قطعة',
    );
    final List<Map<String, Object?>> audit = await db.db.query(
      'audit_log',
      where: 'entity = ? AND entity_id = ?',
      whereArgs: <Object?>['item', itemId],
    );
    expect(audit.length, 1);
    expect(audit.first['actor'], 'omar');
  });
}
