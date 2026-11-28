// اختبار حمل المرحلة 2 (شيكات + تحصيلات + أعمار ديون): زرع آلاف
// السجلات وقياس زمن العمليات الجديدة. كل عملية يجب أن تنتهي خلال
// 5000ms، وتُطبع الأزمنة (LOAD <العملية>: Nms).
//
// البيانات المزروعة: 500 عميل، 500 مورّد، 3000 فاتورة بيع + 1500
// دفعة (نصفها مرتبط ونصفها غير مرتبط)، 3000 فاتورة شراء + 1000
// دفعة موردين، 200 شيك. كل فاتورة يبقى لها مستحق > 0 بالبناء
// (الإجمالي 10000+i ناقص مدفوع ≤ 1000 ناقص دفعة مرتبطة ≤ 500
// ناقص حصة FIFO ≤ 600)، فيساوي إجمالي المستحق:
// مجموع (الإجمالي − المدفوع عند الفاتورة) − مجموع الدفعات.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// يقيس زمن [fn] ويطبعه ويفشل إن تجاوز [maxMs]
/// (نفس نمط test/load_test.dart).
Future<T> timed<T>(
  String label,
  Future<T> Function() fn, {
  int maxMs = 5000,
}) async {
  final Stopwatch sw = Stopwatch()..start();
  final T result = await fn();
  sw.stop();
  // ignore: avoid_print
  print('LOAD $label: ${sw.elapsedMilliseconds}ms');
  expect(
    sw.elapsedMilliseconds,
    lessThan(maxMs),
    reason: '$label exceeded ${maxMs}ms',
  );
  return result;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test(
    'load phase2: aging and collections stay fast on thousands of rows',
    () async {
      final AppDatabase db = AppDatabase();
      await db.open(path: ':memory:');
      final AccountingService service = AccountingService(db);
      addTearDown(() async {
        await db.close();
      });

      final Database database = db.db;
      final String today = todayIsoString();
      String daysFrom(int days) => daysFromTodayIsoString(days);

      // ---------- الزرع (دفعات SQL مباشرة للسرعة) ----------
      Batch batch = database.batch();
      for (int i = 1; i <= 500; i++) {
        batch.insert('customers', <String, Object?>{
          'name': 'عميل $i',
          'phone': '700000$i',
          'credit_limit_minor': 0,
        });
        batch.insert('suppliers', <String, Object?>{
          'name': 'مورد $i',
          'phone': '710000$i',
        });
      }
      await batch.commit(noResult: true);

      batch = database.batch();
      for (int i = 1; i <= 3000; i++) {
        // تاريخ الفاتورة: اليوم رجوعاً إلى -120 يوماً.
        final String date = daysFrom(-(i % 121));
        // الاستحقاق: null لثلث الفواتير، وإلا التاريخ + 0..44 يوماً.
        final String? dueDate =
            i % 3 == 0 ? null : daysFrom(-(i % 121) + (i % 45));
        batch.insert('sales_invoices', <String, Object?>{
          'customer_id': (i % 500) + 1,
          'warehouse_id': 1,
          'date': date,
          'due_date': dueDate,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'subtotal_minor': 10000 + i,
          'discount_minor': 0,
          'transport_minor': 0,
          'total_minor': 10000 + i,
          'paid_minor': i % 3 == 0 ? 0 : 1000,
          'status': 'approved',
        });
        batch.insert('purchase_invoices', <String, Object?>{
          'supplier_id': (i % 500) + 1,
          'warehouse_id': 1,
          'date': date,
          'due_date': dueDate,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'subtotal_minor': 8000 + i,
          'discount_minor': 0,
          'transport_minor': 0,
          'total_minor': 8000 + i,
          'paid_minor': 500,
          'status': 'approved',
        });
      }
      await batch.commit(noResult: true);

      batch = database.batch();
      for (int i = 1; i <= 750; i++) {
        // دفعات مرتبطة: الفاتورة i لعميلها (i % 500) + 1.
        batch.insert('payments', <String, Object?>{
          'party_type': 'customer',
          'party_id': (i % 500) + 1,
          'date': today,
          'amount_minor': 500,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'method': 'نقد',
          'ref_invoice_id': i,
        });
      }
      for (int i = 751; i <= 1500; i++) {
        // دفعات غير مرتبطة.
        batch.insert('payments', <String, Object?>{
          'party_type': 'customer',
          'party_id': (i % 500) + 1,
          'date': today,
          'amount_minor': 300,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'method': 'نقد',
        });
      }
      for (int i = 1; i <= 500; i++) {
        batch.insert('payments', <String, Object?>{
          'party_type': 'supplier',
          'party_id': (i % 500) + 1,
          'date': today,
          'amount_minor': 400,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'method': 'نقد',
          'ref_invoice_id': i,
        });
      }
      for (int i = 501; i <= 1000; i++) {
        batch.insert('payments', <String, Object?>{
          'party_type': 'supplier',
          'party_id': (i % 500) + 1,
          'date': today,
          'amount_minor': 200,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'method': 'نقد',
        });
      }
      for (int i = 1; i <= 200; i++) {
        batch.insert('cheques', <String, Object?>{
          'direction': i % 2 == 0 ? 'received' : 'issued',
          'party_type': i % 2 == 0 ? 'customer' : 'supplier',
          'party_id': (i % 500) + 1,
          'amount_minor': 1000 + i,
          'currency': 'SAR',
          'exchange_rate': 1.0,
          'cheque_no': 'CH$i',
          'bank_name': 'بنك ${i % 5}',
          'issue_date': daysFrom(-30),
          'due_date': daysFrom((i % 15) - 5),
          'status': i % 5 == 0 ? 'cleared' : 'pending',
          'created_at': today,
        });
      }
      await batch.commit(noResult: true);

      // ---------- تحقق من حجم البيانات المزروعة ----------
      final List<Map<String, Object?>> counts = await database.rawQuery(
        'SELECT (SELECT COUNT(*) FROM sales_invoices) AS sales, '
        '(SELECT COUNT(*) FROM purchase_invoices) AS purchases, '
        '(SELECT COUNT(*) FROM payments) AS payments, '
        '(SELECT COUNT(*) FROM cheques) AS cheques',
      );
      expect(counts.first['sales'], 3000);
      expect(counts.first['purchases'], 3000);
      expect(counts.first['payments'], 2500);
      expect(counts.first['cheques'], 200);

      // ---------- الإجماليات المتوقعة بحساب SQL مستقل ----------
      Future<int> expectedOutstanding(String partyType) async {
        final String invoiceTable =
            partyType == 'customer' ? 'sales_invoices' : 'purchase_invoices';
        final List<Map<String, Object?>> rows = await database.rawQuery(
          'SELECT '
          '(SELECT COALESCE(SUM(total_minor * exchange_rate '
          '- paid_minor * exchange_rate), 0) FROM $invoiceTable) '
          '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
          'FROM payments WHERE party_type = ?) AS expected',
          <Object?>[partyType],
        );
        return (rows.first['expected'] as num).round();
      }

      final int expectedCustomer = await expectedOutstanding('customer');
      final int expectedSupplier = await expectedOutstanding('supplier');
      expect(expectedCustomer, greaterThan(0));
      expect(expectedSupplier, greaterThan(0));

      // ---------- قياس العمليات الجديدة ----------
      final Map<String, Object?> customerAging =
          await timed('agingReport customer', () {
        return service.agingReport('customer');
      });
      final Map<String, int> customerTotals =
          (customerAging['totals'] as Map).cast<String, int>();
      expect(customerTotals['total'], expectedCustomer);
      final List<Map<String, Object?>> customerParties =
          (customerAging['parties'] as List).cast<Map<String, Object?>>();
      expect(customerParties.length, 500);
      int sumParties = 0;
      for (final Map<String, Object?> party in customerParties) {
        sumParties += party['total'] as int;
      }
      expect(sumParties, customerTotals['total']);

      final Map<String, Object?> supplierAging =
          await timed('agingReport supplier', () {
        return service.agingReport('supplier');
      });
      final Map<String, int> supplierTotals =
          (supplierAging['totals'] as Map).cast<String, int>();
      expect(supplierTotals['total'], expectedSupplier);

      final List<Map<String, Object?>> due =
          await timed('collectionsDue', () {
        return service.collectionsDue();
      });
      expect(due, isNotEmpty);
      for (final Map<String, Object?> row in due) {
        expect(row['due_date'], isNotNull);
        expect(
          (row['due_date'] as String).compareTo(today),
          lessThanOrEqualTo(0),
        );
        expect(row['outstanding_base_minor'] as int, greaterThan(0));
      }

      final List<Map<String, Object?>> outstanding =
          await timed('outstandingInvoices customer', () {
        return service.outstandingInvoices(
          partyType: 'customer',
          limit: 5000,
        );
      });
      expect(outstanding.length, 3000);
      final List<Map<String, Object?>> outstandingSuppliers =
          await timed('outstandingInvoices supplier', () {
        return service.outstandingInvoices(
          partyType: 'supplier',
          limit: 5000,
        );
      });
      expect(outstandingSuppliers.length, 3000);

      final List<Map<String, Object?>> dueChequesList =
          await timed('dueCheques', () {
        return service.dueCheques();
      });
      expect(dueChequesList, isNotEmpty);
      for (final Map<String, Object?> row in dueChequesList) {
        expect(row['status'], 'pending');
        expect(
          (row['due_date'] as String).compareTo(daysFrom(7)),
          lessThanOrEqualTo(0),
        );
        expect(row['party_name'], isNotNull);
      }

      final List<Map<String, Object?>> chequesPage =
          await timed('listCheques page 1', () {
        return service.listCheques(limit: 50);
      });
      expect(chequesPage.length, 50);
      expect(chequesPage.first['party_name'], isNotNull);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
