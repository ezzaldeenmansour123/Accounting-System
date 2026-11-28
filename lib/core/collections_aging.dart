// التحصيلات وأعمار الديون — امتداد على AccountingService.
// جزء من مكتبة accounting_service.dart (مخطط v2: due_date على
// فواتير البيع والشراء).
//
// قاعدة حساب المستحق لكل فاتورة (بالوحدات الصغرى للعملة الأساسية):
//   المستحق = الإجمالي − المدفوع عند الفاتورة − المرتجعات
//             − الدفعات المرتبطة بالفاتورة
//   ثم تُوزَّع الدفعات غير المرتبطة لكل طرف على أقدم فواتيره أولاً
//   (FIFO: بتاريخ الفاتورة ثم رقمها). تُعرض فقط الفواتير بمستحق > 0.
//
// قاعدة شرائح أعمار الديون (overdueDays = اليوم − due_date إن وُجد،
// وإلا اليوم − تاريخ الفاتورة):
//   current: overdueDays <= 0 | 1–30 | 31–60 | 61–90 | 90+ : > 90.
// الاستعلامات مجمّعة: استعلامان اثنان فقط لكل حساب مستحق
// (الفواتير + المرتجعات في استعلام واحد، والدفعات في استعلام واحد)
// مهما بلغ عدد الفواتير — بلا استعلام لكل فاتورة أو طرف.

part of 'accounting_service.dart';

/// عدد أيام التأخر (0 إن لم يحن الاستحقاق بعد): الفرق بين اليوم
/// وتاريخ الاستحقاق إن وُجد، وإلا تاريخ الفاتورة.
int _overdueDays(String todayIso, String? dueDate, String invoiceDate) {
  final DateTime today = DateTime.parse(todayIso);
  final DateTime base = DateTime.parse(dueDate ?? invoiceDate);
  final int diff = today.difference(base).inDays;
  return diff > 0 ? diff : 0;
}

/// عمليات التحصيل وأعمار الديون على [AccountingService].
extension CollectionsAging on AccountingService {
  /// المستحق لكل فاتورة (بعد FIFO) لطرف أو لكل الأطراف من نوع
  /// [partyType]. كل صف: {invoice_id, party_id, party_name, date,
  /// due_date, total_base_minor, outstanding_base_minor,
  /// overdue_days}. استعلامان فقط: الفواتير (+المرتجعات) والدفعات.
  Future<List<Map<String, Object?>>> _outstandingRowsTx(
    DatabaseExecutor ex, {
    required String partyType,
    int? partyId,
  }) async {
    final bool isSales = partyType == 'customer';
    final String invoiceTable =
        isSales ? 'sales_invoices' : 'purchase_invoices';
    final String partyTable = isSales ? 'customers' : 'suppliers';
    final String partyColumn = isSales ? 'customer_id' : 'supplier_id';
    final String returnsTable =
        isSales ? 'sales_returns' : 'purchase_returns';

    // (1) الفواتير + إجمالي مرتجع كل فاتورة (باستعلام فرعي مجمّع).
    final List<Object?> invoiceArgs = <Object?>[];
    final StringBuffer invoiceSql = StringBuffer(
      'SELECT i.id AS invoice_id, i.$partyColumn AS party_id, '
      'p.name AS party_name, i.date AS date, i.due_date AS due_date, '
      'i.total_minor AS total_minor, '
      'i.exchange_rate AS exchange_rate, '
      'i.paid_minor AS paid_minor, '
      'COALESCE(ret.returns_base, 0) AS returns_base '
      'FROM $invoiceTable i '
      'LEFT JOIN $partyTable p ON p.id = i.$partyColumn '
      'LEFT JOIN (SELECT r.invoice_id AS invoice_id, '
      'SUM(r.total_minor * i2.exchange_rate) AS returns_base '
      'FROM $returnsTable r '
      'JOIN $invoiceTable i2 ON i2.id = r.invoice_id '
      'GROUP BY r.invoice_id) ret ON ret.invoice_id = i.id '
      'WHERE i.$partyColumn IS NOT NULL ',
    );
    if (partyId != null) {
      invoiceSql.write('AND i.$partyColumn = ? ');
      invoiceArgs.add(partyId);
    }
    final List<Map<String, Object?>> invoices =
        await ex.rawQuery(invoiceSql.toString(), invoiceArgs);

    // (2) كل الدفعات (مرتبطة وغير مرتبطة) لهذا النوع من الأطراف.
    final List<Object?> paymentArgs = <Object?>[partyType];
    final StringBuffer paymentSql = StringBuffer(
      'SELECT party_id, ref_invoice_id, '
      'amount_minor * exchange_rate AS amount_base '
      'FROM payments WHERE party_type = ? ',
    );
    if (partyId != null) {
      paymentSql.write('AND party_id = ? ');
      paymentArgs.add(partyId);
    }
    final List<Map<String, Object?>> payments =
        await ex.rawQuery(paymentSql.toString(), paymentArgs);

    // الدفعات المرتبطة لكل فاتورة + رصيد الدفعات غير المرتبطة لكل طرف.
    final Map<int, double> linked = <int, double>{};
    final Map<int, double> unlinkedPool = <int, double>{};
    for (final Map<String, Object?> payment in payments) {
      final int pid = payment['party_id'] as int;
      final double amount = (payment['amount_base'] as num).toDouble();
      final int? refInvoiceId = payment['ref_invoice_id'] as int?;
      if (refInvoiceId == null) {
        unlinkedPool[pid] = (unlinkedPool[pid] ?? 0) + amount;
      } else {
        linked[refInvoiceId] =
            (linked[refInvoiceId] ?? 0) + amount;
      }
    }

    final String today = todayIsoString();
    // سجلات العمل: الفواتير مرتبة FIFO (التاريخ ثم الرقم) للتوزيع.
    final List<_OutstandingWork> work = <_OutstandingWork>[];
    for (final Map<String, Object?> invoice in invoices) {
      final int invoiceId = invoice['invoice_id'] as int;
      final double rate = (invoice['exchange_rate'] as num).toDouble();
      final int totalBase =
          ((invoice['total_minor'] as int) * rate).round();
      final double outstanding = (invoice['total_minor'] as int) * rate -
          (invoice['paid_minor'] as int) * rate -
          (invoice['returns_base'] as num).toDouble() -
          (linked[invoiceId] ?? 0);
      work.add(_OutstandingWork(
        invoiceId: invoiceId,
        partyId: invoice['party_id'] as int,
        partyName: invoice['party_name'] as String?,
        date: invoice['date'] as String,
        dueDate: invoice['due_date'] as String?,
        totalBaseMinor: totalBase,
        outstanding: outstanding,
      ));
    }
    work.sort((_OutstandingWork a, _OutstandingWork b) {
      final int byDate = a.date.compareTo(b.date);
      if (byDate != 0) {
        return byDate;
      }
      return a.invoiceId.compareTo(b.invoiceId);
    });

    // توزيع الدفعات غير المرتبطة لكل طرف على أقدم فواتيره أولاً.
    final Map<int, List<_OutstandingWork>> byParty =
        <int, List<_OutstandingWork>>{};
    for (final _OutstandingWork row in work) {
      byParty.putIfAbsent(row.partyId, () => <_OutstandingWork>[]).add(row);
    }
    for (final MapEntry<int, List<_OutstandingWork>> entry
        in byParty.entries) {
      double pool = unlinkedPool[entry.key] ?? 0;
      if (pool > 0) {
        for (final _OutstandingWork row in entry.value) {
          if (pool <= 0) {
            break;
          }
          if (row.outstanding <= 0) {
            continue;
          }
          final double take =
              row.outstanding < pool ? row.outstanding : pool;
          row.outstanding -= take;
          pool -= take;
        }
      } else if (pool < 0) {
        // دفعة غير مرتبطة سالبة (مثل ارتجاع شيك غير مرتبط): تعيد الدين
        // على أقدم فاتورة للطرف.
        if (entry.value.isNotEmpty) {
          entry.value.first.outstanding += -pool;
        }
      }
    }

    final List<Map<String, Object?>> result = <Map<String, Object?>>[];
    for (final _OutstandingWork row in work) {
      final int outstandingMinor = row.outstanding.round();
      if (outstandingMinor <= 0) {
        continue;
      }
      result.add(<String, Object?>{
        'invoice_id': row.invoiceId,
        'party_id': row.partyId,
        'party_name': row.partyName,
        'date': row.date,
        'due_date': row.dueDate,
        'total_base_minor': row.totalBaseMinor,
        'outstanding_base_minor': outstandingMinor,
        'overdue_days': _overdueDays(today, row.dueDate, row.date),
      });
    }
    return result;
  }

  /// الفواتير المستحقة لطرف ('customer' مبيعات / 'supplier' مشتريات)،
  /// مرتبة بتاريخ الاستحقاق (NULL أخيراً) ثم التاريخ ثم الرقم.
  /// الترقيم (limit/offset) يُطبَّق بعد حساب FIFO حتى لا يفسد التوزيع.
  Future<List<Map<String, Object?>>> outstandingInvoices({
    required String partyType,
    int? partyId,
    int limit = 50,
    int offset = 0,
  }) async {
    if (partyType != 'customer' && partyType != 'supplier') {
      throw ArgumentError('partyType must be customer or supplier');
    }
    final List<Map<String, Object?>> rows = await _outstandingRowsTx(
      _database,
      partyType: partyType,
      partyId: partyId,
    );
    rows.sort((Map<String, Object?> a, Map<String, Object?> b) {
      final String? dueA = a['due_date'] as String?;
      final String? dueB = b['due_date'] as String?;
      if (dueA == null && dueB == null) {
        // تابع للمقارنة التالية.
      } else if (dueA == null) {
        return 1;
      } else if (dueB == null) {
        return -1;
      } else {
        final int byDue = dueA.compareTo(dueB);
        if (byDue != 0) {
          return byDue;
        }
      }
      final int byDate =
          (a['date'] as String).compareTo(b['date'] as String);
      if (byDate != 0) {
        return byDate;
      }
      return (a['invoice_id'] as int).compareTo(b['invoice_id'] as int);
    });
    return rows.skip(offset).take(limit).toList();
  }

  /// فواتير العملاء المستحقة التي حان أو اقترب استحقاقها:
  /// due_date غير null و<= اليوم + [daysAhead]، مرتبة بالاستحقاق.
  /// كل صف يحمل is_overdue (due_date < اليوم).
  Future<List<Map<String, Object?>>> collectionsDue({
    int daysAhead = 0,
  }) async {
    final String today = todayIsoString();
    final String cutoff = daysFromTodayIsoString(daysAhead);
    final List<Map<String, Object?>> rows = await _outstandingRowsTx(
      _database,
      partyType: 'customer',
    );
    final List<Map<String, Object?>> due = rows.where(
      (Map<String, Object?> row) {
        final String? dueDate = row['due_date'] as String?;
        return dueDate != null && dueDate.compareTo(cutoff) <= 0;
      },
    ).toList();
    due.sort((Map<String, Object?> a, Map<String, Object?> b) {
      final int byDue =
          (a['due_date'] as String).compareTo(b['due_date'] as String);
      if (byDue != 0) {
        return byDue;
      }
      final int byDate =
          (a['date'] as String).compareTo(b['date'] as String);
      if (byDate != 0) {
        return byDate;
      }
      return (a['invoice_id'] as int).compareTo(b['invoice_id'] as int);
    });
    return due
        .map((Map<String, Object?> row) => <String, Object?>{
              ...row,
              'is_overdue':
                  (row['due_date'] as String).compareTo(today) < 0,
            })
        .toList();
  }

  /// تسجيل تحصيل من عميل (دفعة عبر recordPayment). العملة null تعني
  /// الأساسية، وسعر الصرف null يعني أحدث سعر مسجّل. يُرجع رقم الدفعة.
  Future<int> recordCollection({
    required int customerId,
    required int amountMinor,
    String? currency,
    double? exchangeRate,
    int? refInvoiceId,
    int? cashAccountId,
    String method = 'نقد',
  }) async {
    final String resolvedCurrency =
        currency ?? await getBaseCurrency();
    final double resolvedRate =
        exchangeRate ?? await getExchangeRate(resolvedCurrency);
    return recordPayment(
      partyType: 'customer',
      partyId: customerId,
      amountMinor: amountMinor,
      currency: resolvedCurrency,
      exchangeRate: resolvedRate,
      refInvoiceId: refInvoiceId,
      method: method,
      cashAccountId: cashAccountId,
    );
  }

  /// دفعات طرف مرتبة من الأحدث (التاريخ ثم الرقم تنازلياً).
  Future<List<Map<String, Object?>>> listPartyPayments(
    String partyType,
    int partyId, {
    int limit = 50,
    int offset = 0,
  }) async {
    if (partyType != 'customer' && partyType != 'supplier') {
      throw ArgumentError('partyType must be customer or supplier');
    }
    return _database.query(
      'payments',
      where: 'party_type = ? AND party_id = ?',
      whereArgs: <Object?>[partyType, partyId],
      orderBy: 'date DESC, id DESC',
      limit: limit,
      offset: offset,
    );
  }

  /// تقرير أعمار الديون لطرف ('customer' أو 'supplier'):
  /// {parties: [{party_id, party_name, current, d1_30, d31_60, d61_90,
  /// d90plus, total}] مرتبة بـ total تنازلياً، totals: {...}}.
  /// كل المبالغ بالوحدات الصغرى للعملة الأساسية. الأطراف بلا مستحق
  /// تُحذف. استعلامان فقط مهما بلغ عدد الفواتير.
  Future<Map<String, Object?>> agingReport(String partyType) async {
    if (partyType != 'customer' && partyType != 'supplier') {
      throw ArgumentError('partyType must be customer or supplier');
    }
    final List<Map<String, Object?>> rows = await _outstandingRowsTx(
      _database,
      partyType: partyType,
    );
    final Map<int, Map<String, Object?>> perParty =
        <int, Map<String, Object?>>{};
    for (final Map<String, Object?> row in rows) {
      final int partyId = row['party_id'] as int;
      final Map<String, Object?> buckets = perParty.putIfAbsent(
        partyId,
        () => <String, Object?>{
          'party_id': partyId,
          'party_name': row['party_name'],
          'current': 0,
          'd1_30': 0,
          'd31_60': 0,
          'd61_90': 0,
          'd90plus': 0,
          'total': 0,
        },
      );
      final int amount = row['outstanding_base_minor'] as int;
      final int overdue = row['overdue_days'] as int;
      // شرائح العمر: current <= 0، ثم 1–30، 31–60، 61–90، ثم > 90.
      final String bucket;
      if (overdue <= 0) {
        bucket = 'current';
      } else if (overdue <= 30) {
        bucket = 'd1_30';
      } else if (overdue <= 60) {
        bucket = 'd31_60';
      } else if (overdue <= 90) {
        bucket = 'd61_90';
      } else {
        bucket = 'd90plus';
      }
      buckets[bucket] = (buckets[bucket] as int) + amount;
      buckets['total'] = (buckets['total'] as int) + amount;
    }
    final List<Map<String, Object?>> parties = perParty.values.toList()
      ..sort((Map<String, Object?> a, Map<String, Object?> b) =>
          (b['total'] as int).compareTo(a['total'] as int));
    final Map<String, int> totals = <String, int>{
      'current': 0,
      'd1_30': 0,
      'd31_60': 0,
      'd61_90': 0,
      'd90plus': 0,
      'total': 0,
    };
    for (final Map<String, Object?> party in parties) {
      for (final String key in totals.keys) {
        totals[key] = totals[key]! + (party[key] as int);
      }
    }
    return <String, Object?>{
      'parties': parties,
      'totals': totals,
    };
  }
}

/// سجل عمل داخلي لحساب المستحق قبل التصفية والترتيب.
class _OutstandingWork {
  _OutstandingWork({
    required this.invoiceId,
    required this.partyId,
    required this.partyName,
    required this.date,
    required this.dueDate,
    required this.totalBaseMinor,
    required this.outstanding,
  });

  final int invoiceId;
  final int partyId;
  final String? partyName;
  final String date;
  final String? dueDate;
  final int totalBaseMinor;

  /// المستحق بالوحدات الصغرى للعملة الأساسية (double أثناء الحساب
  /// لأن الضرب بسعر الصرف قد يعطي كسراً؛ يُقرَّب عند الإرجاع).
  double outstanding;
}
