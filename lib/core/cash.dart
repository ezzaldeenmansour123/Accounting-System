// الصندوق والبنوك — امتداد على AccountingService (ملف part).
// الأرصدة الافتتاحية تُخزَّن بالوحدات الصغرى للعملة الأساسية بعد
// تحويلها بسعر الصرف عند الإنشاء؛ وحركات الصندوق تُخزَّن بعملتها
// وسعر صرفها، وتُحوَّل إلى الأساسية عند الحساب.
// كشف الحساب: الأرصدة الجارية تُحسَب في Dart فوق القائمة الكاملة
// المرتبة زمنياً (وليس بدالة نافذة SQL) — أبطأ قليلاً على الكشوف
// الطويلة جداً، لكنه صحيح ومحمول على كل إصدارات SQLite، ويُبقي
// رصيد كل سطر صحيحاً حتى مع ترقيم الصفحات (limit/offset).

part of 'accounting_service.dart';

/// عمليات الحسابات النقدية والبنكية.
extension CashAccounts on AccountingService {
  /// رصيد حساب نقدي واحد داخل معاملة/منفّذ [ex]، بالوحدات الصغرى
  /// للعملة الأساسية. يرمي [ArgumentError] إن لم يوجد الحساب.
  Future<int> _cashAccountBalanceTx(
    DatabaseExecutor ex,
    int accountId,
  ) async {
    final List<Map<String, Object?>> rows = await ex.rawQuery(
      'SELECT CAST(ROUND(ca.opening_balance_minor + COALESCE('
      '(SELECT SUM(CASE WHEN direction = ? '
      'THEN amount_minor * exchange_rate '
      'ELSE -amount_minor * exchange_rate END) '
      'FROM cash_movements WHERE cash_account_id = ca.id), 0)) '
      'AS INTEGER) AS v FROM cash_accounts ca WHERE ca.id = ?',
      <Object?>['in', accountId],
    );
    if (rows.isEmpty) {
      throw ArgumentError('Cash account not found: $accountId');
    }
    return (rows.first['v'] as num).round();
  }

  /// إنشاء حساب صندوق/بنك، ويُرجع رقمه.
  /// [openingBalanceMinor] بعملة الحساب؛ يُحوَّل إلى العملة الأساسية
  /// بسعر الصرف الحالي ويُخزَّن محوَّلاً.
  Future<int> createCashAccount({
    required String name,
    required String type,
    String? currency,
    int openingBalanceMinor = 0,
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Cash account name must not be empty');
    }
    if (type != 'cash' && type != 'bank') {
      throw ArgumentError("type must be 'cash' or 'bank'");
    }
    if (openingBalanceMinor < 0) {
      throw ArgumentError('openingBalanceMinor must not be negative');
    }
    final String accountCurrency = currency ?? await getBaseCurrency();
    final double rate = await getExchangeRate(accountCurrency);
    final int openingBaseMinor =
        Money.toBaseMinor(openingBalanceMinor, rate);
    final String date = todayIsoString();
    final int id = await _database.transaction((Transaction txn) async {
      final int accountId = await txn.insert('cash_accounts', <String, Object?>{
        'name': name.trim(),
        'type': type,
        'currency': accountCurrency,
        'opening_balance_minor': openingBaseMinor,
        'is_default': 0,
        'created_at': date,
      });
      await _audit(txn, 'create', 'cash_account', accountId, name.trim());
      return accountId;
    });
    return id;
  }

  /// كل الحسابات النقدية مع رصيد كل منها بالعملة الأساسية
  /// (balance_base_minor) في استعلام واحد.
  Future<List<Map<String, Object?>>> listCashAccounts() async {
    return _database.rawQuery(
      'SELECT ca.*, CAST(ROUND(ca.opening_balance_minor + COALESCE('
      '(SELECT SUM(CASE WHEN direction = ? '
      'THEN amount_minor * exchange_rate '
      'ELSE -amount_minor * exchange_rate END) '
      'FROM cash_movements WHERE cash_account_id = ca.id), 0)) '
      'AS INTEGER) AS balance_base_minor '
      'FROM cash_accounts ca ORDER BY ca.id ASC',
      <Object?>['in'],
    );
  }

  /// رصيد حساب نقدي بالوحدات الصغرى للعملة الأساسية.
  /// يرمي [ArgumentError] إن لم يوجد الحساب.
  Future<int> cashAccountBalanceMinor(int accountId) async {
    return _cashAccountBalanceTx(_database, accountId);
  }

  /// تحويل مبلغ بين حسابين نقديين في معاملة واحدة: حركة خروج من
  /// المصدر وحركة دخول إلى الوجهة، كلتاهما type = 'transfer' و
  /// refType = 'cash_transfer' وrefId = رقم حركة الخروج.
  /// [amountMinor] بعملة [currency] (الأساسية إن لم تُعطَ).
  /// يرمي [StateError] برسالة 'insufficient cash' إن كان رصيد
  /// المصدر (بالأساسية) أقل من المبلغ المحوَّل. يُرجع رقم حركة الخروج.
  Future<int> transferCash({
    required int fromAccountId,
    required int toAccountId,
    required int amountMinor,
    String? currency,
    double? exchangeRate,
    String? notes,
  }) async {
    if (fromAccountId == toAccountId) {
      throw ArgumentError('Source and destination accounts must differ');
    }
    if (amountMinor <= 0) {
      throw ArgumentError('amountMinor must be positive');
    }
    final String transferCurrency = currency ?? await getBaseCurrency();
    final double rate =
        exchangeRate ?? await getExchangeRate(transferCurrency);
    if (rate <= 0) {
      throw ArgumentError('exchangeRate must be positive');
    }
    final int amountBaseMinor = Money.toBaseMinor(amountMinor, rate);
    final String date = todayIsoString();
    final int outId = await _database.transaction((Transaction txn) async {
      final List<Map<String, Object?>> accounts = await txn.query(
        'cash_accounts',
        columns: <String>['id'],
        where: 'id IN (?, ?)',
        whereArgs: <Object?>[fromAccountId, toAccountId],
      );
      if (accounts.length != 2) {
        throw ArgumentError('Cash account not found');
      }
      final int sourceBalance =
          await _cashAccountBalanceTx(txn, fromAccountId);
      if (sourceBalance < amountBaseMinor) {
        throw StateError('insufficient cash');
      }
      await _postCashMovement(
        txn,
        cashAccountId: fromAccountId,
        date: date,
        direction: 'out',
        amountMinor: amountMinor,
        currency: transferCurrency,
        exchangeRate: rate,
        type: 'transfer',
        refType: 'cash_transfer',
        notes: notes,
      );
      final List<Map<String, Object?>> last = await txn.rawQuery(
        'SELECT MAX(id) AS id FROM cash_movements',
      );
      final int outMovementId = (last.first['id'] as num).toInt();
      // حركة الخروج نفسها تحمل ref_id = رقمها، مثل حركة الدخول،
      // فيرتبط طرفا التحويل بنفس المرجع.
      await txn.update(
        'cash_movements',
        <String, Object?>{'ref_id': outMovementId},
        where: 'id = ?',
        whereArgs: <Object?>[outMovementId],
      );
      await _postCashMovement(
        txn,
        cashAccountId: toAccountId,
        date: date,
        direction: 'in',
        amountMinor: amountMinor,
        currency: transferCurrency,
        exchangeRate: rate,
        type: 'transfer',
        refType: 'cash_transfer',
        refId: outMovementId,
        notes: notes,
      );
      await _audit(
        txn,
        'transfer',
        'cash_transfer',
        outMovementId,
        'from $fromAccountId to $toAccountId amount $amountMinor '
        '$transferCurrency',
      );
      return outMovementId;
    });
    return outId;
  }

  /// كشف حساب نقدي: الحركات الأحدث أولاً، كل حركة مع
  /// balance_after_base_minor (الرصيد الجاري بعدها بالعملة الأساسية).
  /// الأرصدة الجارية تُحسَب في Dart فوق كل الحركات مرتبة زمنياً
  /// تصاعدياً، ثم تُؤخذ الصفحة المطلوبة من الأحدث — فيبقى رصيد كل
  /// سطر صحيحاً مع أي limit/offset.
  Future<List<Map<String, Object?>>> cashAccountStatement(
    int accountId, {
    int limit = 100,
    int offset = 0,
  }) async {
    final List<Map<String, Object?>> account = await _database.query(
      'cash_accounts',
      columns: <String>['opening_balance_minor'],
      where: 'id = ?',
      whereArgs: <Object?>[accountId],
      limit: 1,
    );
    if (account.isEmpty) {
      throw ArgumentError('Cash account not found: $accountId');
    }
    final int opening = account.first['opening_balance_minor'] as int;
    final List<Map<String, Object?>> all = await _database.query(
      'cash_movements',
      where: 'cash_account_id = ?',
      whereArgs: <Object?>[accountId],
      orderBy: 'date ASC, id ASC',
    );
    final Map<int, int> balanceAfter = <int, int>{};
    int running = opening;
    for (final Map<String, Object?> movement in all) {
      final int signed = Money.toBaseMinor(
        movement['amount_minor'] as int,
        (movement['exchange_rate'] as num).toDouble(),
      );
      running += movement['direction'] == 'in' ? signed : -signed;
      balanceAfter[movement['id'] as int] = running;
    }
    final List<Map<String, Object?>> newestFirst =
        all.reversed.toList();
    final List<Map<String, Object?>> page =
        newestFirst.skip(offset).take(limit).toList();
    return page
        .map(
          (Map<String, Object?> movement) => <String, Object?>{
            ...movement,
            'balance_after_base_minor': balanceAfter[movement['id'] as int],
          },
        )
        .toList();
  }
}
