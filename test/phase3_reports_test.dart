// اختبارات القبول — المرحلة 3: التقارير المالية (Worker D).
// سيناريو معروف بأرقام محسوبة يدوياً من الصيغ الموثقة في
// lib/core/reports.dart. كل المبالغ بالوحدات الصغرى (هللات SAR).
//
// السيناريو (كلها بتاريخ اليوم، SAR، سعر صرف 1.0):
// - شراء: 10 × 80 = 800 (آجل، مدفوع 0).
// - بيع: 4 × 100 = 400، خصم 50، نقل 30، ضريبة 0 → إجمالي 380،
//   مدفوع عند الفاتورة 200.
// - مرتجع بيع: 1 × 100 = 100.
// - مصروف «إيجار»: 100.
// - تحويل 2 وحدة (مستودع 1 → 2) بتكلفة نقل 50.
// - تحصيل من العميل: 50.
//
// قائمة الدخل المتوقعة:
//   sales = 400 - 50 + 30 = 380؛ salesReturns = 100؛ netSales = 280.
//   COGS = استهلاك 4×80=320 − مسترد 1×80=80 → 240.
//   grossProfit = 280 - 240 = 40.
//   expenses = 100 (الإيجار فقط؛ نقل التحويل مستثنى)؛
//   transferTransport = 50؛ netProfit = 40 - 100 - 50 = -110.
// الميزانية المتوقعة:
//   cash = 200 - 100 - 50 + 50 = 100.
//   receivables = 380 - 100 - 200 - 50 = 30.
//   payables = 800.
//   inventory = (10 - 4 - 2) × 80 + 2 × 80 = 480 — الوحدة المرتجعة
//   (حركة بلا دفعة) تُحسب في رصيد المخزون (7 وحدات) لكنها لا تدخل
//   في تقييم المخزون حسب الدفعات، والفرق 80 يمتصه roundingDifference.
//   totalAssets = 100 + 30 + 480 = 610.
//   retainedProfit = -110 (يساوي netProfit؛ لا خصومات/ضرائب/نقل شراء).
//   roundingDifference = 610 - (800 - 110) = -80.
//   totalLiabilitiesEquity = 800 + 0 + 0 - 110 - 80 = 610.
// التدفق النقدي: salesIn 200، collectionsIn 50، expensesOut 100،
//   transferTransportOut 50، net = 100 (= رصيد الصندوق).
// ميزان المراجعة: مدين 100+30+480+110+80 = 800 = دائن 800.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

/// بذرة السيناريو المعروف أعلاه.
Future<
    ({
      int warehouse1,
      int warehouse2,
      int itemId,
      int customerId,
      int supplierId,
      int saleId,
      int purchaseId,
    })>
    seedScenario(AccountingService service) async {
  final int w1 = await service.createWarehouse('المستودع الرئيسي');
  final int w2 = await service.createWarehouse('المستودع الثاني');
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
  final int customerId = await service.createCustomer(name: 'عميل اختبار');
  final int supplierId = await service.createSupplier(name: 'مورّد اختبار');

  final InvoiceResult purchase = await service.createPurchaseInvoice(
    supplierId: supplierId,
    warehouseId: w1,
    currency: 'SAR',
    exchangeRate: 1.0,
    lines: <InvoiceLineInput>[
      InvoiceLineInput(
        itemId: itemId,
        unit: 'قطعة',
        qty: 10,
        unitPriceMinor: 80,
      ),
    ],
  );
  final InvoiceResult sale = await service.createSalesInvoice(
    customerId: customerId,
    warehouseId: w1,
    currency: 'SAR',
    exchangeRate: 1.0,
    lines: <InvoiceLineInput>[
      InvoiceLineInput(
        itemId: itemId,
        unit: 'قطعة',
        qty: 4,
        unitPriceMinor: 100,
      ),
    ],
    discountMinor: 50,
    transportCostMinor: 30,
    paidMinor: 200,
  );
  await service.salesReturn(
    invoiceId: sale.invoiceId,
    lines: <InvoiceLineInput>[
      InvoiceLineInput(
        itemId: itemId,
        unit: 'قطعة',
        qty: 1,
        unitPriceMinor: 100,
      ),
    ],
  );
  await service.recordExpense(
    category: 'إيجار',
    amountMinor: 100,
    currency: 'SAR',
    exchangeRate: 1.0,
  );
  await service.createTransfer(
    fromWarehouseId: w1,
    toWarehouseId: w2,
    itemId: itemId,
    qtyBase: 2,
    transportCostMinor: 50,
  );
  await service.recordPayment(
    partyType: 'customer',
    partyId: customerId,
    amountMinor: 50,
    currency: 'SAR',
    exchangeRate: 1.0,
  );
  return (
    warehouse1: w1,
    warehouse2: w2,
    itemId: itemId,
    customerId: customerId,
    supplierId: supplierId,
    saleId: sale.invoiceId,
    purchaseId: purchase.invoiceId,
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

  group('profitLoss', () {
    test('keys and hand-computed values for the known scenario', () async {
      await seedScenario(service);
      final String today = todayIsoString();
      final Map<String, int> pl =
          await service.profitLoss(from: today, to: today);
      expect(
        pl.keys.toSet(),
        <String>{
          'sales',
          'salesReturns',
          'netSales',
          'cogs',
          'grossProfit',
          'expenses',
          'transferTransport',
          'netProfit',
        },
      );
      expect(pl['sales'], 380);
      expect(pl['salesReturns'], 100);
      expect(pl['netSales'], 280);
      expect(pl['cogs'], 240);
      expect(pl['grossProfit'], 40);
      expect(pl['expenses'], 100);
      expect(pl['transferTransport'], 50);
      expect(pl['netProfit'], -110);
    });

    test('transfer transport is not double-counted', () async {
      await seedScenario(service);
      final String today = todayIsoString();
      final Map<String, int> pl =
          await service.profitLoss(from: today, to: today);
      // المصروفات تستثني نقل التحويل (100 إيجار فقط)، والنقل يُطرح
      // مستقلاً مرة واحدة: netProfit = gross - expenses - transfer.
      expect(pl['expenses'], 100);
      expect(pl['transferTransport'], 50);
      expect(
        pl['netProfit'],
        pl['grossProfit']! - pl['expenses']! - pl['transferTransport']!,
      );
      // تحقق مستقل: مجموع مصروفات «نقل» التحويل في الجدول = 50
      // لكنه ليس ضمن expenses.
      final List<Map<String, Object?>> transferExpenses =
          await service.listExpenses(category: 'نقل');
      expect(transferExpenses.length, 1);
      expect(transferExpenses.first['amount_minor'], 50);
    });

    test('retained profit equals net profit with no purchase adjustments',
        () async {
      final seeded = await seedScenario(service);
      final String today = todayIsoString();
      final Map<String, int> pl =
          await service.profitLoss(from: today, to: today);
      final Map<String, int> bs =
          await service.balanceSheet(asOf: today);
      expect(bs['retainedProfit'], pl['netProfit']);
      expect(bs['retainedProfit'], -110);
      expect(await service.stockOf(seeded.itemId, seeded.warehouse1), 5);
      expect(await service.stockOf(seeded.itemId, seeded.warehouse2), 2);
    });
  });

  group('balanceSheet', () {
    test('components match independently computed values and it balances',
        () async {
      final seeded = await seedScenario(service);
      final String today = todayIsoString();
      final Map<String, int> bs =
          await service.balanceSheet(asOf: today);
      expect(
        bs.keys.toSet(),
        <String>{
          'cash',
          'receivables',
          'inventory',
          'taxReceivable',
          'totalAssets',
          'payables',
          'taxPayable',
          'openingCapital',
          'retainedProfit',
          'roundingDifference',
          'totalLiabilitiesEquity',
        },
      );
      // قيم مستقلة: الصندوق من حركاته، والذمم من أرصدة الطرفين.
      expect(bs['cash'], await service.cashBalanceMinor());
      expect(bs['cash'], 100);
      expect(
        bs['receivables'],
        await service.customerBalanceMinor(seeded.customerId),
      );
      expect(bs['receivables'], 30);
      expect(
        bs['payables'],
        await service.supplierBalanceMinor(seeded.supplierId),
      );
      expect(bs['payables'], 800);
      expect(bs['inventory'], 480);
      expect(bs['taxReceivable'], 0);
      expect(bs['taxPayable'], 0);
      expect(bs['openingCapital'], 0);
      expect(bs['retainedProfit'], -110);
      expect(
        bs['totalAssets'],
        bs['cash']! + bs['receivables']! + bs['inventory']! +
            bs['taxReceivable']!,
      );
      expect(bs['totalAssets'], 610);
      expect(bs['roundingDifference'], -80);
      expect(bs['totalLiabilitiesEquity'], bs['totalAssets']);
      expect(bs['totalLiabilitiesEquity'], 610);
    });

    test('asOf filters retained profit only; cash/stock stay current',
        () async {
      await seedScenario(service);
      final Map<String, int> bs =
          await service.balanceSheet(asOf: '2000-01-01');
      // لا معاملات قبل 2000: الأرباح المحتجزة 0، لكن النقدية
      // والمخزون والذمم قيم حالية حسب العقد.
      expect(bs['retainedProfit'], 0);
      expect(bs['cash'], 100);
      expect(bs['inventory'], 480);
      expect(bs['totalAssets'], bs['totalLiabilitiesEquity']);
    });
  });

  group('cashFlow', () {
    test('components and net match cash movements in range', () async {
      await seedScenario(service);
      final String today = todayIsoString();
      final Map<String, int> cf =
          await service.cashFlow(from: today, to: today);
      expect(
        cf.keys.toSet(),
        <String>{
          'salesIn',
          'collectionsIn',
          'purchasesOut',
          'supplierPaymentsOut',
          'expensesOut',
          'transferTransportOut',
          'net',
        },
      );
      expect(cf['salesIn'], 200);
      expect(cf['collectionsIn'], 50);
      expect(cf['purchasesOut'], 0);
      expect(cf['supplierPaymentsOut'], 0);
      expect(cf['expensesOut'], 100);
      expect(cf['transferTransportOut'], 50);
      expect(cf['net'], 100);
      expect(
        cf['net'],
        cf['salesIn']! +
            cf['collectionsIn']! -
            cf['purchasesOut']! -
            cf['supplierPaymentsOut']! -
            cf['expensesOut']! -
            cf['transferTransportOut']!,
      );
      // تحقق مستقل من جدول cash_movements نفسه.
      final List<Map<String, Object?>> rows = await db.db.rawQuery(
        'SELECT COALESCE(SUM(CASE WHEN direction = ? '
        'THEN amount_minor * exchange_rate '
        'ELSE -amount_minor * exchange_rate END), 0) AS v '
        'FROM cash_movements WHERE date BETWEEN ? AND ?',
        <Object?>['in', today, today],
      );
      expect((rows.first['v'] as num).round(), cf['net']);
      expect((rows.first['v'] as num).round(), 100);
      // صافي التدفق يساوي رصيد الصندوق (رصيد افتتاحي 0).
      expect(cf['net'], await service.cashBalanceMinor());
    });
  });

  group('trialBalance', () {
    test('debits equal credits with exact totals', () async {
      await seedScenario(service);
      final String today = todayIsoString();
      final List<Map<String, Object?>> tb =
          await service.trialBalance(asOf: today);
      int debits = 0;
      int credits = 0;
      for (final Map<String, Object?> row in tb) {
        debits += (row['debit_minor'] as num).toInt();
        credits += (row['credit_minor'] as num).toInt();
      }
      // مدين: نقد 100 + ذمم مدينة 30 + مخزون 480 + أرباح محتجزة
      // سالبة 110 + فرق تقريب سالب 80 = 800؛ دائن: ذمم دائنة 800.
      expect(debits, 800);
      expect(credits, 800);
      expect(debits, credits);
      expect(tb.length, 9);
    });
  });

  group('date filtering and empty ranges', () {
    test('transactions outside the range are excluded', () async {
      await seedScenario(service);
      final Map<String, int> pl = await service.profitLoss(
        from: '2000-01-01',
        to: '2000-01-31',
      );
      expect(pl.values.every((int v) => v == 0), isTrue);
      final Map<String, int> cf = await service.cashFlow(
        from: '2000-01-01',
        to: '2000-01-31',
      );
      expect(cf.values.every((int v) => v == 0), isTrue);
      // نطاق جزئي بعد اليوم يستثني كل شيء أيضاً.
      final Map<String, int> future = await service.profitLoss(
        from: '2999-01-01',
        to: '2999-12-31',
      );
      expect(future.values.every((int v) => v == 0), isTrue);
    });

    test('empty database returns zeros everywhere', () async {
      final String today = todayIsoString();
      final Map<String, int> pl =
          await service.profitLoss(from: today, to: today);
      expect(pl.values.every((int v) => v == 0), isTrue);
      final Map<String, int> cf =
          await service.cashFlow(from: today, to: today);
      expect(cf.values.every((int v) => v == 0), isTrue);
      final Map<String, int> bs = await service.balanceSheet(asOf: today);
      expect(bs.values.every((int v) => v == 0), isTrue);
      final List<Map<String, Object?>> tb =
          await service.trialBalance(asOf: today);
      int debits = 0;
      int credits = 0;
      for (final Map<String, Object?> row in tb) {
        debits += (row['debit_minor'] as num).toInt();
        credits += (row['credit_minor'] as num).toInt();
      }
      expect(debits, 0);
      expect(credits, 0);
    });
  });
}
