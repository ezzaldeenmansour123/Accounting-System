// اختبارات المرحلة 3 — التصدير والطباعة (Worker C).
// بلا جهاز وبلا شبكة: Excel يُقرأ مرة أخرى بحزمة excel، وPDF يُتحقق
// من بايتاته فقط (الفحص البصري للعربية يحتاج جهازاً حقيقياً).
// دوال الطباعة printInvoicePdf / printReportPdf لا تُستدعى هنا أبداً
// لأنها تحتاج نافذة طباعة النظام.

import 'dart:io';
import 'dart:typed_data';

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:accounting/core/export.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

/// قراءة قيمة خلية من صف مُعاد فك ترميزه (CellValue → قيمة Dart).
Object? cellValue(List<Data?> row, int index) {
  if (index >= row.length) {
    return null;
  }
  final CellValue? value = row[index]?.value;
  return switch (value) {
    IntCellValue(value: final int v) => v,
    DoubleCellValue(value: final double v) => v,
    // TextCellValue يخزّن النص كـ TextSpan خاص بحزمة excel
    // (toString يعيد النص كاملاً).
    TextCellValue(value: final Object v) => v.toString(),
    _ => null,
  };
}

/// بذرة صغيرة: صنف واحد، فاتورة شراء، فاتورة بيع، دفعة، مصروف.
// ملاحظة: الضريبة موجودة في المخطط (tax_minor) وتُحسب من سعر
// الضريبة في الإعدادات؛ الفواتير المزروعة هنا بلا ضريبة لأن السعر
// الافتراضي 0.
Future<({int itemId, int salesId, int purchaseId, int paymentId})>
    seedData(AccountingService service) async {
  final int warehouseId = await service.createWarehouse('المستودع الرئيسي');
  final int itemId = await service.createItem(
    name: 'سكر',
    category: 'مواد غذائية',
    baseUnit: 'قطعة',
    minStock: 0,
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
    warehouseId: warehouseId,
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
    warehouseId: warehouseId,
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
    paidMinor: 100,
  );
  final int paymentId = await service.recordPayment(
    partyType: 'customer',
    partyId: customerId,
    amountMinor: 50,
    currency: 'SAR',
    exchangeRate: 1.0,
    method: 'نقد',
  );
  await service.recordExpense(
    category: 'نقل',
    amountMinor: 20,
    currency: 'SAR',
    exchangeRate: 1.0,
  );
  return (
    itemId: itemId,
    salesId: sale.invoiceId,
    purchaseId: purchase.invoiceId,
    paymentId: paymentId,
  );
}

void main() {
  // rootBundle (تحميل خط PDF) يحتاج ربط الاختبار قبل أي استدعاء.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  late AppDatabase db;
  late AccountingService service;
  late ExportService exportService;
  late Directory outDir;

  setUp(() async {
    final opened = await openService();
    db = opened.db;
    service = opened.service;
    exportService = ExportService(service);
    outDir = await Directory.systemTemp.createTemp('export_test_');
  });

  tearDown(() async {
    await db.close();
    if (await outDir.exists()) {
      await outDir.delete(recursive: true);
    }
  });

  group('exportInvoicesExcel', () {
    test('sales: three sheets, headers, rows and totals', () async {
      final seeded = await seedData(service);
      final String today = todayIsoString();
      final File file = await exportService.exportInvoicesExcel(
        type: 'sales',
        from: today,
        to: today,
        directory: outDir,
      );
      expect(file.path, endsWith('invoices_sales_${today}_to_$today.xlsx'));
      expect(await file.exists(), isTrue);

      final Excel excel =
          Excel.decodeBytes(await file.readAsBytes());
      expect(
        excel.tables.keys.toSet(),
        <String>{'الفواتير', 'البنود', 'الدفعات'},
      );

      // --- الفواتير: رأس + سطر واحد + إجمالي ---
      final List<List<Data?>> invoices = excel.tables['الفواتير']!.rows;
      expect(invoices.length, 3);
      final List<Object?> header0 = <Object?>[
        for (int i = 0; i < 10; i++) cellValue(invoices[0], i),
      ];
      expect(
        header0,
        <Object?>[
          'رقم الفاتورة',
          'التاريخ',
          'الطرف',
          'المجموع الفرعي',
          'الخصم',
          'الضريبة',
          'النقل',
          'الإجمالي',
          'المدفوع',
          'المتبقي',
        ],
      );
      // المجموع الفرعي 4×100=400، الخصم 50، الضريبة 0 (لا حقل بعد)،
      // النقل 30، الإجمالي 380، المدفوع 100، المتبقي 280.
      expect(cellValue(invoices[1], 0), seeded.salesId);
      expect(cellValue(invoices[1], 1), today);
      expect(cellValue(invoices[1], 2), 'عميل اختبار');
      expect(cellValue(invoices[1], 3), 400);
      expect(cellValue(invoices[1], 4), 50);
      expect(cellValue(invoices[1], 5), 0);
      expect(cellValue(invoices[1], 6), 30);
      expect(cellValue(invoices[1], 7), 380);
      expect(cellValue(invoices[1], 8), 100);
      expect(cellValue(invoices[1], 9), 280);
      expect(cellValue(invoices[2], 0), 'الإجمالي');
      expect(cellValue(invoices[2], 3), 400);
      expect(cellValue(invoices[2], 4), 50);
      expect(cellValue(invoices[2], 5), 0);
      expect(cellValue(invoices[2], 6), 30);
      expect(cellValue(invoices[2], 7), 380);
      expect(cellValue(invoices[2], 8), 100);
      expect(cellValue(invoices[2], 9), 280);

      // --- البنود: رأس + سطر واحد + إجمالي ---
      final List<List<Data?>> lines = excel.tables['البنود']!.rows;
      expect(lines.length, 3);
      expect(cellValue(lines[0], 0), 'رقم الفاتورة');
      expect(cellValue(lines[0], 1), 'الصنف');
      expect(cellValue(lines[0], 2), 'الوحدة');
      expect(cellValue(lines[0], 3), 'الكمية');
      expect(cellValue(lines[0], 4), 'سعر الوحدة');
      expect(cellValue(lines[0], 5), 'إجمالي السطر');
      expect(cellValue(lines[1], 0), seeded.salesId);
      expect(cellValue(lines[1], 1), 'سكر');
      expect(cellValue(lines[1], 2), 'قطعة');
      expect(cellValue(lines[1], 3), 4);
      expect(cellValue(lines[1], 4), 100);
      expect(cellValue(lines[1], 5), 400);
      expect(cellValue(lines[2], 0), 'الإجمالي');
      expect(cellValue(lines[2], 5), 400);

      // --- الدفعات: رأس + دفعة واحدة + إجمالي ---
      final List<List<Data?>> payments = excel.tables['الدفعات']!.rows;
      expect(payments.length, 3);
      expect(cellValue(payments[0], 0), 'رقم الدفعة');
      expect(cellValue(payments[0], 1), 'التاريخ');
      expect(cellValue(payments[0], 2), 'نوع الطرف');
      expect(cellValue(payments[0], 3), 'المبلغ');
      expect(cellValue(payments[0], 4), 'طريقة الدفع');
      expect(cellValue(payments[1], 0), seeded.paymentId);
      expect(cellValue(payments[1], 1), today);
      expect(cellValue(payments[1], 2), 'عميل');
      expect(cellValue(payments[1], 3), 50);
      expect(cellValue(payments[2], 0), 'الإجمالي');
      expect(cellValue(payments[2], 3), 50);
    });

    test('purchase: invoice and line rows', () async {
      final seeded = await seedData(service);
      final String today = todayIsoString();
      final File file = await exportService.exportInvoicesExcel(
        type: 'purchase',
        from: today,
        to: today,
        directory: outDir,
      );
      final Excel excel =
          Excel.decodeBytes(await file.readAsBytes());
      final List<List<Data?>> invoices = excel.tables['الفواتير']!.rows;
      expect(invoices.length, 3);
      expect(cellValue(invoices[1], 0), seeded.purchaseId);
      expect(cellValue(invoices[1], 2), 'مورّد اختبار');
      expect(cellValue(invoices[1], 3), 800);
      expect(cellValue(invoices[1], 7), 800);
      expect(cellValue(invoices[1], 8), 0);
      expect(cellValue(invoices[1], 9), 800);
      expect(cellValue(invoices[2], 7), 800);
      final List<List<Data?>> lines = excel.tables['البنود']!.rows;
      expect(cellValue(lines[1], 1), 'سكر');
      expect(cellValue(lines[1], 3), 10);
      expect(cellValue(lines[1], 4), 80);
      expect(cellValue(lines[1], 5), 800);
      expect(cellValue(lines[2], 5), 800);
    });

    test('unknown type throws ArgumentError', () async {
      await seedData(service);
      final String today = todayIsoString();
      expect(
        () => exportService.exportInvoicesExcel(
          type: 'returns',
          from: today,
          to: today,
          directory: outDir,
        ),
        throwsArgumentError,
      );
    });

    test('out-of-range dates export headers and zero totals only', () async {
      await seedData(service);
      final File file = await exportService.exportInvoicesExcel(
        type: 'sales',
        from: '2000-01-01',
        to: '2000-01-31',
        directory: outDir,
      );
      final Excel excel =
          Excel.decodeBytes(await file.readAsBytes());
      final List<List<Data?>> invoices = excel.tables['الفواتير']!.rows;
      expect(invoices.length, 2);
      expect(cellValue(invoices[1], 0), 'الإجمالي');
      expect(cellValue(invoices[1], 7), 0);
    });
  });

  group('PDF', () {
    test('exportReportPdf writes a real PDF file', () async {
      final File file = await exportService.exportReportPdf(
        title: 'تقرير المبيعات',
        lines: <String>['إجمالي المبيعات: 380.00 ر.س', 'عدد الفواتير: 1'],
        directory: outDir,
      );
      expect(await file.exists(), isTrue);
      final Uint8List bytes = await file.readAsBytes();
      expect(bytes.length, greaterThan(0));
      expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
      expect(
        file.path,
        endsWith('تقرير_المبيعات_${todayIsoString()}.pdf'),
      );
    });

    test('buildInvoicePdf returns PDF bytes for a sales invoice', () async {
      final seeded = await seedData(service);
      final Uint8List bytes = await exportService.buildInvoicePdf(
        invoiceId: seeded.salesId,
        type: 'sales',
      );
      expect(bytes.length, greaterThan(1000));
      expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
    });

    test('buildInvoicePdf returns PDF bytes for a purchase invoice',
        () async {
      final seeded = await seedData(service);
      final Uint8List bytes = await exportService.buildInvoicePdf(
        invoiceId: seeded.purchaseId,
        type: 'purchase',
      );
      expect(bytes.length, greaterThan(1000));
      expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
    });

    test('buildInvoicePdf throws for unknown invoice or type', () async {
      await seedData(service);
      expect(
        () => exportService.buildInvoicePdf(invoiceId: 99999, type: 'sales'),
        throwsArgumentError,
      );
      expect(
        () => exportService.buildInvoicePdf(invoiceId: 1, type: 'returns'),
        throwsArgumentError,
      );
    });
  });
}
