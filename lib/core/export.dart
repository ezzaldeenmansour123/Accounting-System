// التصدير والطباعة — المرحلة 3 (Worker C + تكامل المنسق).
// Excel للفواتير + PDF للتقارير والفواتير + طباعة عبر package:printing.
// بلا صلاحية إنترنت وبلا أي اتصال شبكي وقت التشغيل؛ كل شيء محلي.
// الفجوتان اللتان كانتا في الواجهة أُغلقتا في المرحلة 3: عمود الضريبة
// tax_minor موجود في فواتير البيع والشراء، وصفحة «الدفعات» تُبنى من
// listPayments مباشرة (بما فيها طريقة الدفع الحقيقية).

import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'accounting_service.dart';
import 'database.dart';
import 'money.dart';

/// خدمة التصدير والطباعة: Excel للفواتير، وPDF للتقارير والفواتير.
class ExportService {
  ExportService(this._service);

  final AccountingService _service;

  pw.Font? _arabicFont;

  /// خط NotoNaskhArabic العربي (SIL OFL) من أصول التطبيق.
  Future<pw.Font> _font() async {
    final pw.Font? cached = _arabicFont;
    if (cached != null) {
      return cached;
    }
    final ByteData data =
        await rootBundle.load('assets/fonts/NotoNaskhArabic.ttf');
    final pw.Font font = pw.Font.ttf(data);
    _arabicFont = font;
    return font;
  }

  /// تحويل مبلغ بوحدات صغرى من عملته إلى الوحدات الصغرى للعملة الأساسية.
  static int _toBase(int minor, double exchangeRate) =>
      Money.toBaseMinor(minor, exchangeRate);

  static double _rateOf(Map<String, Object?> row) =>
      (row['exchange_rate'] as num).toDouble();

  static bool _inRange(String date, String from, String to) =>
      date.compareTo(from) >= 0 && date.compareTo(to) <= 0;

  // ---------- جلب البيانات (عبر الواجهة الحالية فقط) ----------

  /// كل فواتير البيع في [from]..[to] (التواريخ بصيغة yyyy-MM-dd).
  /// تُصفَّح القوائم وتُصفّى بالتاريخ هنا لأن listSalesInvoices لم
  /// تحصل بعد على مرشحي from/to (يعمل عليهما Worker A).
  Future<List<Map<String, Object?>>> _salesInvoicesInRange(
    String from,
    String to,
  ) async {
    const int pageSize = 100;
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    int offset = 0;
    while (true) {
      final List<Map<String, Object?>> page =
          await _service.listSalesInvoices(limit: pageSize, offset: offset);
      if (page.isEmpty) {
        break;
      }
      for (final Map<String, Object?> row in page) {
        final String date = row['date'] as String;
        // القائمة مرتبة بالتاريخ تنازلياً: ما دون from أقدم كله.
        if (date.compareTo(from) < 0) {
          return out;
        }
        if (_inRange(date, from, to)) {
          out.add(row);
        }
      }
      if (page.length < pageSize) {
        break;
      }
      offset += pageSize;
    }
    return out;
  }

  /// كل فواتير الشراء في [from]..[to].
  Future<List<Map<String, Object?>>> _purchaseInvoicesInRange(
    String from,
    String to,
  ) async {
    const int pageSize = 100;
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    int offset = 0;
    while (true) {
      final List<Map<String, Object?>> page = await _service
          .listPurchaseInvoices(limit: pageSize, offset: offset);
      if (page.isEmpty) {
        break;
      }
      for (final Map<String, Object?> row in page) {
        final String date = row['date'] as String;
        if (date.compareTo(from) < 0) {
          return out;
        }
        if (_inRange(date, from, to)) {
          out.add(row);
        }
      }
      if (page.length < pageSize) {
        break;
      }
      offset += pageSize;
    }
    return out;
  }

  /// الدفعات في [from]..[to] من جدول payments مباشرة عبر
  /// listPayments (تصفح صفحات 100). كل دفعة: {id, date,
  /// party_type ('customer'/'supplier'), amount_base_minor,
  /// method}. المبلغ بالعملة الأساسية (amount_minor × سعر الصرف).
  Future<List<Map<String, Object?>>> _listPaymentsInRange(
    String from,
    String to,
  ) async {
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    const int pageSize = 100;
    int offset = 0;
    while (true) {
      final List<Map<String, Object?>> page = await _service.listPayments(
        limit: pageSize,
        offset: offset,
        from: from,
        to: to,
      );
      if (page.isEmpty) {
        break;
      }
      for (final Map<String, Object?> row in page) {
        final double rate = (row['exchange_rate'] as num).toDouble();
        out.add(<String, Object?>{
          'id': row['id'] as int,
          'date': row['date'] as String,
          'party_type': row['party_type'] as String,
          'amount_base_minor':
              ((row['amount_minor'] as int) * rate).round(),
          'method': row['method'] as String? ?? '—',
        });
      }
      if (page.length < pageSize) {
        break;
      }
      offset += pageSize;
    }
    out.sort((Map<String, Object?> a, Map<String, Object?> b) {
      final int byDate =
          (a['date'] as String).compareTo(b['date'] as String);
      if (byDate != 0) {
        return byDate;
      }
      return (a['id'] as int).compareTo(b['id'] as int);
    });
    return out;
  }

  /// البحث عن فاتورة برقمها عبر تصفح القوائم (لا توجد دالة جلب
  /// بالرقم في AccountingService بعد).
  Future<Map<String, Object?>?> _findInvoice(int invoiceId, String type) async {
    const int pageSize = 100;
    int offset = 0;
    while (true) {
      final List<Map<String, Object?>> page = type == 'sales'
          ? await _service.listSalesInvoices(limit: pageSize, offset: offset)
          : await _service.listPurchaseInvoices(
              limit: pageSize,
              offset: offset,
            );
      if (page.isEmpty) {
        return null;
      }
      for (final Map<String, Object?> row in page) {
        if (row['id'] == invoiceId) {
          return row;
        }
      }
      if (page.length < pageSize) {
        return null;
      }
      offset += pageSize;
    }
  }

  // ---------- Excel ----------

  /// تصدير فواتير البيع أو الشراء في نطاق تاريخي إلى ملف xlsx
  /// بثلاث صفحات: الفواتير، البنود، الدفعات — كل صفحة تنتهي بصف
  /// إجمالي. كل المبالغ بالوحدات الصغرى للعملة الأساسية.
  /// [type] إما 'sales' أو 'purchase'، وغيرهما [ArgumentError].
  Future<File> exportInvoicesExcel({
    required String type,
    required String from,
    required String to,
    required Directory directory,
  }) async {
    if (type != 'sales' && type != 'purchase') {
      throw ArgumentError("type must be 'sales' or 'purchase'");
    }
    final bool isSales = type == 'sales';
    final List<Map<String, Object?>> invoices = isSales
        ? await _salesInvoicesInRange(from, to)
        : await _purchaseInvoicesInRange(from, to);
    final List<Map<String, Object?>> payments =
        await _listPaymentsInRange(from, to);

    final Excel excel = Excel.createExcel();
    // 'Sheet1' الافتراضية لا تُحذف إلا بعد وجود ورقة أخرى
    // (delete يتجاهل الحذف إن كانت الورقة الوحيدة).

    // --- صفحة الفواتير ---
    final Sheet invoiceSheet = excel['الفواتير'];
    invoiceSheet.appendRow(<CellValue?>[
      TextCellValue('رقم الفاتورة'),
      TextCellValue('التاريخ'),
      TextCellValue('الطرف'),
      TextCellValue('المجموع الفرعي'),
      TextCellValue('الخصم'),
      TextCellValue('الضريبة'),
      TextCellValue('النقل'),
      TextCellValue('الإجمالي'),
      TextCellValue('المدفوع'),
      TextCellValue('المتبقي'),
    ]);
    int sumSubtotal = 0;
    int sumDiscount = 0;
    int sumTax = 0;
    int sumTransport = 0;
    int sumTotal = 0;
    int sumPaid = 0;
    int sumRemaining = 0;
    for (final Map<String, Object?> invoice in invoices) {
      final double rate = _rateOf(invoice);
      final int subtotal = _toBase(invoice['subtotal_minor'] as int, rate);
      final int discount = _toBase(invoice['discount_minor'] as int, rate);
      final int tax =
          _toBase(invoice['tax_minor'] as int? ?? 0, rate);
      final int transport = _toBase(invoice['transport_minor'] as int, rate);
      final int total = _toBase(invoice['total_minor'] as int, rate);
      final int paid = _toBase(invoice['paid_minor'] as int, rate);
      final int remaining = total - paid;
      sumSubtotal += subtotal;
      sumDiscount += discount;
      sumTax += tax;
      sumTransport += transport;
      sumTotal += total;
      sumPaid += paid;
      sumRemaining += remaining;
      final String party = isSales
          ? (invoice['customer_name'] as String? ?? 'نقدي')
          : (invoice['supplier_name'] as String? ?? 'نقدي');
      invoiceSheet.appendRow(<CellValue?>[
        IntCellValue(invoice['id'] as int),
        TextCellValue(invoice['date'] as String),
        TextCellValue(party),
        IntCellValue(subtotal),
        IntCellValue(discount),
        IntCellValue(tax),
        IntCellValue(transport),
        IntCellValue(total),
        IntCellValue(paid),
        IntCellValue(remaining),
      ]);
    }
    invoiceSheet.appendRow(<CellValue?>[
      TextCellValue('الإجمالي'),
      null,
      null,
      IntCellValue(sumSubtotal),
      IntCellValue(sumDiscount),
      IntCellValue(sumTax),
      IntCellValue(sumTransport),
      IntCellValue(sumTotal),
      IntCellValue(sumPaid),
      IntCellValue(sumRemaining),
    ]);

    // --- صفحة البنود ---
    final Sheet linesSheet = excel['البنود'];
    linesSheet.appendRow(<CellValue?>[
      TextCellValue('رقم الفاتورة'),
      TextCellValue('الصنف'),
      TextCellValue('الوحدة'),
      TextCellValue('الكمية'),
      TextCellValue('سعر الوحدة'),
      TextCellValue('إجمالي السطر'),
    ]);
    int sumLines = 0;
    for (final Map<String, Object?> invoice in invoices) {
      final int invoiceId = invoice['id'] as int;
      final double rate = _rateOf(invoice);
      final List<Map<String, Object?>> lines = isSales
          ? await _service.listSalesInvoiceLines(invoiceId)
          : await _service.listPurchaseInvoiceLines(invoiceId);
      for (final Map<String, Object?> line in lines) {
        final int unitPrice =
            _toBase(line['unit_price_minor'] as int, rate);
        final int lineTotal =
            _toBase(line['line_total_minor'] as int, rate);
        sumLines += lineTotal;
        linesSheet.appendRow(<CellValue?>[
          IntCellValue(invoiceId),
          TextCellValue(line['item_name'] as String),
          TextCellValue(line['unit'] as String),
          DoubleCellValue((line['qty'] as num).toDouble()),
          IntCellValue(unitPrice),
          IntCellValue(lineTotal),
        ]);
      }
    }
    linesSheet.appendRow(<CellValue?>[
      TextCellValue('الإجمالي'),
      null,
      null,
      null,
      null,
      IntCellValue(sumLines),
    ]);

    // --- صفحة الدفعات ---
    final Sheet paymentsSheet = excel['الدفعات'];
    paymentsSheet.appendRow(<CellValue?>[
      TextCellValue('رقم الدفعة'),
      TextCellValue('التاريخ'),
      TextCellValue('نوع الطرف'),
      TextCellValue('المبلغ'),
      TextCellValue('طريقة الدفع'),
    ]);
    int sumPayments = 0;
    for (final Map<String, Object?> payment in payments) {
      final int amount = payment['amount_base_minor'] as int;
      sumPayments += amount;
      paymentsSheet.appendRow(<CellValue?>[
        IntCellValue(payment['id'] as int),
        TextCellValue(payment['date'] as String),
        TextCellValue(
          payment['party_type'] == 'customer' ? 'عميل' : 'مورّد',
        ),
        IntCellValue(amount),
        TextCellValue(payment['method'] as String? ?? '—'),
      ]);
    }
    paymentsSheet.appendRow(<CellValue?>[
      TextCellValue('الإجمالي'),
      null,
      null,
      IntCellValue(sumPayments),
      null,
    ]);

    // حذف 'Sheet1' الافتراضية قبل الترميز (بعد أن صارت هناك
    // ثلاث صفحات، وإلا تجاهل delete الحذف).
    excel.delete('Sheet1');
    final List<int>? bytes = excel.encode();
    if (bytes == null) {
      throw StateError('Failed to encode the Excel workbook');
    }
    await directory.create(recursive: true);
    final File file = File(
      '${directory.path}/invoices_${type}_${from}_to_$to.xlsx',
    );
    await file.writeAsBytes(bytes);
    return file;
  }

  // ---------- PDF ----------

  static String _sanitizeFileName(String title) {
    final String cleaned =
        title.replaceAll(RegExp(r'[^\w\u0600-\u06FF\-.]'), '_');
    return cleaned.isEmpty ? 'report' : cleaned;
  }

  /// بناء مستند PDF لتقرير من عنوان وسطور «تسمية: قيمة».
  Future<Uint8List> _buildReportPdfBytes(
    String title,
    List<String> lines,
  ) async {
    final pw.Font font = await _font();
    final pw.Document doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: font),
        build: (pw.Context context) => <pw.Widget>[
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: <pw.Widget>[
                pw.Text(
                  title,
                  style: pw.TextStyle(font: font, fontSize: 20),
                ),
                pw.SizedBox(height: 12),
                ...lines.map(
                  (String line) => pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 6),
                    child: pw.Text(
                      line,
                      style: pw.TextStyle(font: font, fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }

  /// تصدير تقرير إلى ملف PDF في [directory] باسم مشتق من العنوان
  /// والتاريخ، ويُرجع الملف.
  Future<File> exportReportPdf({
    required String title,
    required List<String> lines,
    required Directory directory,
  }) async {
    final Uint8List bytes = await _buildReportPdfBytes(title, lines);
    await directory.create(recursive: true);
    final File file = File(
      '${directory.path}/${_sanitizeFileName(title)}_${todayIsoString()}.pdf',
    );
    await file.writeAsBytes(bytes);
    return file;
  }

  /// بناء PDF فاتورة (بيع أو شراء) وإرجاع بايتاته.
  /// [type] إما 'sales' أو 'purchase'، وغيرهما [ArgumentError]؛
  /// ورقم غير موجود [ArgumentError] أيضاً.
  Future<Uint8List> buildInvoicePdf({
    required int invoiceId,
    required String type,
  }) async {
    if (type != 'sales' && type != 'purchase') {
      throw ArgumentError("type must be 'sales' or 'purchase'");
    }
    final bool isSales = type == 'sales';
    final Map<String, Object?>? invoice =
        await _findInvoice(invoiceId, type);
    if (invoice == null) {
      throw ArgumentError('Invoice not found: $invoiceId');
    }
    final List<Map<String, Object?>> lines = isSales
        ? await _service.listSalesInvoiceLines(invoiceId)
        : await _service.listPurchaseInvoiceLines(invoiceId);
    final String companyName =
        await _service.getSetting('company_name') ?? '';
    final String baseCurrency = await _service.getBaseCurrency();
    final pw.Font font = await _font();

    final double rate = _rateOf(invoice);
    final int subtotal = _toBase(invoice['subtotal_minor'] as int, rate);
    final int discount = _toBase(invoice['discount_minor'] as int, rate);
    // لا يوجد عمود ضريبة في المخطط بعد — القيمة 0 (انظر رأس الملف).
    const int tax = 0;
    final int transport = _toBase(invoice['transport_minor'] as int, rate);
    final int total = _toBase(invoice['total_minor'] as int, rate);
    final int paid = _toBase(invoice['paid_minor'] as int, rate);
    final int remaining = total - paid;
    final String party = isSales
        ? (invoice['customer_name'] as String? ?? 'نقدي')
        : (invoice['supplier_name'] as String? ?? 'نقدي');
    final String invoiceTitle =
        isSales ? 'فاتورة بيع' : 'فاتورة شراء';

    String money(int minor) => Money.format(minor, baseCurrency);

    final pw.Document doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: font),
        build: (pw.Context context) => <pw.Widget>[
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: <pw.Widget>[
                if (companyName.isNotEmpty)
                  pw.Text(
                    companyName,
                    style: pw.TextStyle(font: font, fontSize: 20),
                  ),
                pw.Text(
                  '$invoiceTitle رقم $invoiceId',
                  style: pw.TextStyle(font: font, fontSize: 18),
                ),
                pw.SizedBox(height: 8),
                pw.Text(
                  'التاريخ: ${invoice['date'] as String}',
                  style: pw.TextStyle(font: font, fontSize: 14),
                ),
                pw.Text(
                  'الطرف: $party',
                  style: pw.TextStyle(font: font, fontSize: 14),
                ),
                pw.SizedBox(height: 12),
                pw.Table(
                  border: pw.TableBorder.all(),
                  children: <pw.TableRow>[
                    pw.TableRow(
                      children: <pw.Widget>[
                        for (final String h in <String>[
                          'الصنف',
                          'الوحدة',
                          'الكمية',
                          'سعر الوحدة',
                          'الإجمالي',
                        ])
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(4),
                            child: pw.Text(
                              h,
                              style: pw.TextStyle(font: font, fontSize: 13),
                            ),
                          ),
                      ],
                    ),
                    for (final Map<String, Object?> line in lines)
                      pw.TableRow(
                        children: <pw.Widget>[
                          for (final String cell in <String>[
                            line['item_name'] as String,
                            line['unit'] as String,
                            Money.formatQty(
                              (line['qty'] as num).toDouble(),
                            ),
                            money(
                              _toBase(
                                line['unit_price_minor'] as int,
                                rate,
                              ),
                            ),
                            money(
                              _toBase(
                                line['line_total_minor'] as int,
                                rate,
                              ),
                            ),
                          ])
                            pw.Padding(
                              padding: const pw.EdgeInsets.all(4),
                              child: pw.Text(
                                cell,
                                style:
                                    pw.TextStyle(font: font, fontSize: 13),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
                pw.SizedBox(height: 12),
                for (final (String, String) summary in <(String, String)>[
                  ('المجموع الفرعي', money(subtotal)),
                  ('الخصم', money(discount)),
                  ('الضريبة', money(tax)),
                  ('النقل', money(transport)),
                  ('الإجمالي', money(total)),
                  ('المدفوع', money(paid)),
                  ('المتبقي', money(remaining)),
                ])
                  pw.Text(
                    '${summary.$1}: ${summary.$2}',
                    style: pw.TextStyle(font: font, fontSize: 14),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return doc.save();
  }

  // ---------- الطباعة (تحتاج جهازاً — لا تُستدعى من الاختبارات) ----------

  /// طباعة PDF فاتورة عبر نافذة الطباعة/المشاركة في النظام.
  Future<void> printInvoicePdf({
    required int invoiceId,
    required String type,
  }) async {
    final Uint8List bytes =
        await buildInvoicePdf(invoiceId: invoiceId, type: type);
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
    );
  }

  /// طباعة PDF تقرير عبر نافذة الطباعة/المشاركة في النظام.
  Future<void> printReportPdf({
    required String title,
    required List<String> lines,
  }) async {
    final Uint8List bytes = await _buildReportPdfBytes(title, lines);
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
    );
  }
}
