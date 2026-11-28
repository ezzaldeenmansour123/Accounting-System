// الشيكات الواردة والصادرة — امتداد على AccountingService.
// جزء من مكتبة accounting_service.dart (مخطط v2: جدول cheques +
// payments.cash_account_id + cash_accounts/cash_movements).
//
// القواعد:
// - الشيك يبدأ بحالة 'pending' ولا يحرّك مالاً عند إنشائه.
// - التحصيل (clear) يُدرج دفعة بطريقة 'شيك' (شيك وارد من عميل =
//   مال داخل، وشيك صادر لمورّد = مال خارج) مع حركة صندوقها داخل
//   نفس المعاملة — بنفس صفوف recordPayment تماماً، لأن استدعاء
//   recordPayment من داخل معاملة يجمّد sqflite (بلا معاملات متداخلة).
// - الارتجاع (bounce) أو الإرجاع (return) لشيك محصَّل يعكس المال:
//   قيد دفعة عكسي سالب (recordPayment يرفض المبالغ <= 0 لذلك يُدرج
//   الصف مباشرة) + حركة صندوق معاكسة عبر _postCashMovement.
// - الارتجاع/الإرجاع لشيك معلّق يغيّر الحالة فقط بلا حركة مال.

part of 'accounting_service.dart';

/// عمليات الشيكات على [AccountingService].
extension Cheques on AccountingService {
  /// قراءة شيك داخل منفّذ [ex]؛ يرمي [ArgumentError] إن لم يوجد.
  Future<Map<String, Object?>> _chequeTx(
    DatabaseExecutor ex,
    int chequeId,
  ) async {
    final List<Map<String, Object?>> rows = await ex.query(
      'cheques',
      where: 'id = ?',
      whereArgs: <Object?>[chequeId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw ArgumentError('Cheque not found: $chequeId');
    }
    return rows.first;
  }

  /// إنشاء شيك وارد ('received') أو صادر ('issued')، ويُرجع رقمه.
  /// الحالة الأولى 'pending' ولا يحرّك مالاً. العملة null تعني العملة
  /// الأساسية، وسعر الصرف null يعني أحدث سعر مسجّل للعملة.
  Future<int> createCheque({
    required String direction,
    required String partyType,
    required int partyId,
    required int amountMinor,
    String? currency,
    double? exchangeRate,
    String? chequeNo,
    String? bankName,
    required String issueDate,
    required String dueDate,
    int? refInvoiceId,
    int? cashAccountId,
    String? notes,
  }) async {
    if (direction != 'received' && direction != 'issued') {
      throw ArgumentError('direction must be received or issued');
    }
    if (partyType != 'customer' && partyType != 'supplier') {
      throw ArgumentError('partyType must be customer or supplier');
    }
    if (amountMinor <= 0) {
      throw ArgumentError('amountMinor must be positive');
    }
    // مقارنة نصية تكفي لأن التواريخ بصيغة yyyy-MM-dd.
    if (dueDate.compareTo(issueDate) < 0) {
      throw ArgumentError('dueDate must not be before issueDate');
    }
    final String resolvedCurrency =
        currency ?? await getBaseCurrency();
    final double resolvedRate =
        exchangeRate ?? await getExchangeRate(resolvedCurrency);
    if (resolvedRate <= 0) {
      throw ArgumentError('exchangeRate must be positive');
    }
    final String today = todayIsoString();
    final int id = await _database.transaction((Transaction txn) async {
      final String partyTable =
          partyType == 'customer' ? 'customers' : 'suppliers';
      final List<Map<String, Object?>> partyRows = await txn.query(
        partyTable,
        columns: <String>['id'],
        where: 'id = ?',
        whereArgs: <Object?>[partyId],
        limit: 1,
      );
      if (partyRows.isEmpty) {
        throw ArgumentError('$partyType not found: $partyId');
      }
      final int chequeId = await txn.insert('cheques', <String, Object?>{
        'direction': direction,
        'party_type': partyType,
        'party_id': partyId,
        'amount_minor': amountMinor,
        'currency': resolvedCurrency,
        'exchange_rate': resolvedRate,
        'cheque_no': chequeNo,
        'bank_name': bankName,
        'issue_date': issueDate,
        'due_date': dueDate,
        'status': 'pending',
        'ref_invoice_id': refInvoiceId,
        'cleared_payment_id': null,
        'cash_account_id': cashAccountId,
        'notes': notes,
        'created_at': today,
      });
      await _audit(txn, 'create', 'cheque', chequeId,
          '$direction $partyType $partyId amount $amountMinor '
          '$resolvedCurrency');
      return chequeId;
    });
    return id;
  }

  /// تحصيل شيك معلّق: دفعة بطريقة 'شيك' ثم تحديث الشيك إلى 'cleared'
  /// مع رقم الدفعة وحساب الصندوق — كل ذلك في معاملة واحدة.
  /// يرمي [StateError] إن لم يكن الشيك معلّقاً. يُرجع رقم الدفعة.
  ///
  /// ملاحظة: الدفعة تُدرج هنا مباشرة بدل استدعاء recordPayment، لأن
  /// استدعاء recordPayment (يفتح معاملته الخاصة) من داخل هذه
  /// المعاملة يجمّد قاعدة البيانات في sqflite (معاملة متداخلة غير
  /// مدعومة — ثُبت تجريبياً: "database has been locked" ثم مهلة
  /// 30 ثانية). الصف المُدرج مطابق تماماً لما تكتبه recordPayment:
  /// نفس الأعمدة وطريقة 'شيك' وحركة الصندوق (type 'payment') وسطر
  /// التدقيق ('create' 'payment').
  Future<int> clearCheque(int chequeId, {int? cashAccountId}) async {
    final int paymentId =
        await _database.transaction((Transaction txn) async {
      final Map<String, Object?> cheque = await _chequeTx(txn, chequeId);
      if (cheque['status'] as String != 'pending') {
        throw StateError(
          'Only a pending cheque can be cleared: $chequeId',
        );
      }
      final int resolvedCashAccountId =
          cashAccountId ?? await _defaultCashAccountId(txn);
      final String date = todayIsoString();
      final int id = await txn.insert('payments', <String, Object?>{
        'party_type': cheque['party_type'],
        'party_id': cheque['party_id'],
        'date': date,
        'amount_minor': cheque['amount_minor'],
        'currency': cheque['currency'],
        'exchange_rate': cheque['exchange_rate'],
        'method': 'شيك',
        'ref_invoice_id': cheque['ref_invoice_id'],
        'cash_account_id': resolvedCashAccountId,
      });
      await _postCashMovement(
        txn,
        cashAccountId: resolvedCashAccountId,
        date: date,
        direction:
            cheque['party_type'] == 'customer' ? 'in' : 'out',
        amountMinor: cheque['amount_minor'] as int,
        currency: cheque['currency'] as String,
        exchangeRate: (cheque['exchange_rate'] as num).toDouble(),
        type: 'payment',
        refType: 'payment',
        refId: id,
      );
      await _audit(
        txn,
        'create',
        'payment',
        id,
        "${cheque['party_type']} ${cheque['party_id']} amount "
        "${cheque['amount_minor']} ${cheque['currency']}",
      );
      await txn.update(
        'cheques',
        <String, Object?>{
          'status': 'cleared',
          'cleared_payment_id': id,
          'cash_account_id': resolvedCashAccountId,
        },
        where: 'id = ?',
        whereArgs: <Object?>[chequeId],
      );
      await _audit(txn, 'clear', 'cheque', chequeId, 'payment $id');
      return id;
    });
    return paymentId;
  }

  /// عكس مال شيك محصَّل: قيد دفعة عكسي سالب (طريقة 'شيك مرتجع') +
  /// حركة صندوق معاكسة لحركة التحصيل الأصلية، على حساب الصندوق
  /// المسجّل على الشيك (أو الافتراضي). نوع الحركة يميّز الارتجاع
  /// ('cheque_bounce') عن الإرجاع ('cheque_return').
  Future<void> _reverseClearedChequeTx(
    Transaction txn,
    Map<String, Object?> cheque, {
    required String movementType,
  }) async {
    final String direction = cheque['direction'] as String;
    final int chequeId = cheque['id'] as int;
    final int cashAccountId = cheque['cash_account_id'] as int? ??
        await _defaultCashAccountId(txn);
    final int amountMinor = cheque['amount_minor'] as int;
    final String currency = cheque['currency'] as String;
    final double rate = (cheque['exchange_rate'] as num).toDouble();
    final String today = todayIsoString();
    // recordPayment يرفض المبالغ <= 0، لذلك يُدرج القيد العكسي مباشرة.
    await txn.insert('payments', <String, Object?>{
      'party_type': cheque['party_type'],
      'party_id': cheque['party_id'],
      'date': today,
      'amount_minor': -amountMinor,
      'currency': currency,
      'exchange_rate': rate,
      'method': 'شيك مرتجع',
      'ref_invoice_id': cheque['ref_invoice_id'],
      'cash_account_id': cashAccountId,
    });
    // التحصيل الأصلي: شيك وارد = 'in'، شيك صادر = 'out'؛
    // العكس هنا هو الاتجاه المعاكس.
    await _postCashMovement(
      txn,
      cashAccountId: cashAccountId,
      date: today,
      direction: direction == 'received' ? 'out' : 'in',
      amountMinor: amountMinor,
      currency: currency,
      exchangeRate: rate,
      type: movementType,
      refType: 'cheque',
      refId: chequeId,
      notes: 'شيك مرتجع',
    );
  }

  /// ارتجاع شيك: من 'pending' يغيّر الحالة فقط بلا حركة مال؛
  /// من 'cleared' يعكس المال ثم تصبح الحالة 'bounced'.
  /// يرمي [StateError] إن كان الشيك مرتجعاً أو مُرجعاً أصلاً.
  Future<void> bounceCheque(int chequeId) async {
    await _database.transaction((Transaction txn) async {
      final Map<String, Object?> cheque = await _chequeTx(txn, chequeId);
      final String status = cheque['status'] as String;
      if (status == 'bounced' || status == 'returned') {
        throw StateError('Cheque is already $status: $chequeId');
      }
      if (status == 'cleared') {
        await _reverseClearedChequeTx(
          txn,
          cheque,
          movementType: 'cheque_bounce',
        );
      } else if (status != 'pending') {
        throw StateError('Unknown cheque status: $status');
      }
      await txn.update(
        'cheques',
        <String, Object?>{'status': 'bounced'},
        where: 'id = ?',
        whereArgs: <Object?>[chequeId],
      );
      await _audit(txn, 'bounce', 'cheque', chequeId, 'status $status');
    });
  }

  /// إرجاع شيك: نفس منطق عكس المال في الارتجاع عند التحصيل، لكن
  /// الحالة النهائية 'returned'؛ ومن 'pending' بلا حركة مال.
  /// يرمي [StateError] إن كان الشيك مرتجعاً أو مُرجعاً أصلاً.
  Future<void> returnCheque(int chequeId) async {
    await _database.transaction((Transaction txn) async {
      final Map<String, Object?> cheque = await _chequeTx(txn, chequeId);
      final String status = cheque['status'] as String;
      if (status == 'bounced' || status == 'returned') {
        throw StateError('Cheque is already $status: $chequeId');
      }
      if (status == 'cleared') {
        await _reverseClearedChequeTx(
          txn,
          cheque,
          movementType: 'cheque_return',
        );
      } else if (status != 'pending') {
        throw StateError('Unknown cheque status: $status');
      }
      await txn.update(
        'cheques',
        <String, Object?>{'status': 'returned'},
        where: 'id = ?',
        whereArgs: <Object?>[chequeId],
      );
      await _audit(txn, 'return', 'cheque', chequeId, 'status $status');
    });
  }

  /// صفحة من الشيكات مع اسم الطرف (party_name) من JOIN مع العملاء
  /// والموردين. فلاتر اختيارية بالاتجاه والحالة، وبحث اختياري
  /// ببداية رقم الشيك أو اسم البنك أو اسم الطرف. الترتيب بتاريخ
  /// الاستحقاق ثم الرقم.
  Future<List<Map<String, Object?>>> listCheques({
    String? direction,
    String? status,
    int limit = 50,
    int offset = 0,
    String? query,
  }) async {
    if (direction != null &&
        direction != 'received' &&
        direction != 'issued') {
      throw ArgumentError('direction must be received or issued');
    }
    if (status != null &&
        status != 'pending' &&
        status != 'cleared' &&
        status != 'bounced' &&
        status != 'returned') {
      throw ArgumentError('Unknown cheque status: $status');
    }
    final List<Object?> args = <Object?>[];
    final StringBuffer sql = StringBuffer(
      'SELECT ch.*, COALESCE(c.name, s.name) AS party_name '
      'FROM cheques ch '
      'LEFT JOIN customers c ON c.id = ch.party_id '
      "AND ch.party_type = 'customer' "
      'LEFT JOIN suppliers s ON s.id = ch.party_id '
      "AND ch.party_type = 'supplier' WHERE 1 = 1 ",
    );
    if (direction != null) {
      sql.write('AND ch.direction = ? ');
      args.add(direction);
    }
    if (status != null) {
      sql.write('AND ch.status = ? ');
      args.add(status);
    }
    final String? q = query?.trim();
    if (q != null && q.isNotEmpty) {
      final String pattern = AccountingService.likePrefixPattern(q);
      sql.write(
        "AND (ch.cheque_no LIKE ? ESCAPE '\\' "
        "OR ch.bank_name LIKE ? ESCAPE '\\' "
        "OR c.name LIKE ? ESCAPE '\\' "
        "OR s.name LIKE ? ESCAPE '\\') ",
      );
      args.addAll(<Object?>[pattern, pattern, pattern, pattern]);
    }
    sql.write('ORDER BY ch.due_date ASC, ch.id ASC LIMIT ? OFFSET ?');
    args.addAll(<Object?>[limit, offset]);
    return _database.rawQuery(sql.toString(), args);
  }

  /// الشيكات المعلّقة المستحقة خلال [withinDays] يوماً (ومنها
  /// المتأخرة أصلاً: due_date <= اليوم + withinDays)، مرتبة بتاريخ
  /// الاستحقاق. كل صف يحمل party_name أيضاً.
  Future<List<Map<String, Object?>>> dueCheques({
    int withinDays = 7,
  }) async {
    final String cutoff = daysFromTodayIsoString(withinDays);
    return _database.rawQuery(
      'SELECT ch.*, COALESCE(c.name, s.name) AS party_name '
      'FROM cheques ch '
      'LEFT JOIN customers c ON c.id = ch.party_id '
      "AND ch.party_type = 'customer' "
      'LEFT JOIN suppliers s ON s.id = ch.party_id '
      "AND ch.party_type = 'supplier' "
      "WHERE ch.status = 'pending' AND ch.due_date <= ? "
      'ORDER BY ch.due_date ASC, ch.id ASC',
      <Object?>[cutoff],
    );
  }
}
