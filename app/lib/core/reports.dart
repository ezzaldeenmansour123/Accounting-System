// التقارير المالية — امتداد على AccountingService (ملف part).
// كل المبالغ بالوحدات الصغرى للعملة الأساسية، والتواريخ بصيغة
// 'yyyy-MM-dd'، والنطاقات شاملة الطرفين.
// ملاحظتان على حدود الدقة، متعمدتان من العقد:
// - تكلفة النقل في transfers بلا عملة ولا سعر صرف في الجدول، وهي
//   تُسجَّل أصلاً بالعملة الأساسية (انظر createTransfer: مصروف
//   'نقل' بالعملة الأساسية وسعر 1.0)، لذا يُضرب مبلغها في 1.
// - قيمة المخزون في الميزانية = المتبقي × تكلفة الدفعة كما هي
//   مخزَّنة، بلا تحويل صرف، لأن الدفعة لا تحمل سعر صرف؛ وضرائب
//   الميزانية كذلك بلا تحويل صرف، حسب العقد حرفياً.

part of 'accounting_service.dart';

/// التقارير المالية: قائمة الدخل والميزانية والتدفقات النقدية
/// وميزان المراجعة.
extension Reports on AccountingService {
  /// شروط تصفية تاريخ لعمود [column] من [from]/[to] (نطاق شامل)
  /// أو [asOf] (تراكمي حتى التاريخ). يُرجع جملة تبدأ بـ ' AND ...'
  /// وقائمة وسائطها، لتُلحق بعد WHERE موجود.
  ({String clause, List<Object?> args}) _dateFilter(
    String column, {
    String? from,
    String? to,
    String? asOf,
  }) {
    final List<String> conditions = <String>[];
    final List<Object?> args = <Object?>[];
    if (from != null) {
      conditions.add('$column >= ?');
      args.add(from);
    }
    if (to != null) {
      conditions.add('$column <= ?');
      args.add(to);
    }
    if (asOf != null) {
      conditions.add('$column <= ?');
      args.add(asOf);
    }
    if (conditions.isEmpty) {
      return (clause: '', args: args);
    }
    return (clause: ' AND ${conditions.join(' AND ')}', args: args);
  }

  /// مجموع قيمة رقمية واحدة من استعلام يُرجع عموداً 'v'.
  Future<double> _scalarSum(String sql, List<Object?> args) async {
    final List<Map<String, Object?>> rows =
        await _database.rawQuery(sql, args);
    return (rows.first['v'] as num?)?.toDouble() ?? 0;
  }

  /// إجماليات المبيعات: المبيعات = Σ(المجموع الفرعي − الخصم +
  /// النقل) × سعر الصرف، ومرتجعات البيع = Σ(إجمالي المرتجع × سعر
  /// صرف الفاتورة الأصلية)، وصافي المبيعات = المبيعات − المرتجعات.
  Future<({int sales, int salesReturns, int netSales})> _salesTotals({
    String? from,
    String? to,
    String? asOf,
  }) async {
    final ({String clause, List<Object?> args}) salesFilter =
        _dateFilter('date', from: from, to: to, asOf: asOf);
    final double sales = await _scalarSum(
      'SELECT COALESCE(SUM((subtotal_minor - discount_minor + '
      'transport_minor) * exchange_rate), 0) AS v '
      'FROM sales_invoices WHERE 1 = 1${salesFilter.clause}',
      salesFilter.args,
    );
    final ({String clause, List<Object?> args}) returnsFilter =
        _dateFilter('r.date', from: from, to: to, asOf: asOf);
    final double salesReturns = await _scalarSum(
      'SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) AS v '
      'FROM sales_returns r '
      'JOIN sales_invoices i ON i.id = r.invoice_id '
      'WHERE 1 = 1${returnsFilter.clause}',
      returnsFilter.args,
    );
    final int salesMinor = sales.round();
    final int returnsMinor = salesReturns.round();
    return (
      sales: salesMinor,
      salesReturns: returnsMinor,
      netSales: salesMinor - returnsMinor,
    );
  }

  /// مجموع المصروفات × سعر الصرف في النطاق، بلا نقل التحويلات:
  /// مصروف النقل الذي يسجله createTransfer بملاحظات
  /// 'تحويل رقم N' يُستثنى هنا لأنه يُطرح مستقلاً كـ
  /// transferTransport، فلا يُحتسب أي مبلغ مرتين.
  Future<int> _expensesTotal({
    String? from,
    String? to,
    String? asOf,
  }) async {
    final ({String clause, List<Object?> args}) filter =
        _dateFilter('date', from: from, to: to, asOf: asOf);
    final double value = await _scalarSum(
      'SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) AS v '
      'FROM expenses WHERE 1 = 1${filter.clause} '
      "AND (notes IS NULL OR notes NOT LIKE 'تحويل رقم%')",
      filter.args,
    );
    return value.round();
  }

  /// مجموع تكلفة نقل التحويلات في النطاق. جدول transfers بلا عملة
  /// ولا سعر صرف، والمبلغ مخزَّن بالعملة الأساسية أصلاً، فسعر
  /// الصرف هنا 1.
  Future<int> _transferTransportTotal({
    String? from,
    String? to,
    String? asOf,
  }) async {
    final ({String clause, List<Object?> args}) filter =
        _dateFilter('date', from: from, to: to, asOf: asOf);
    final double value = await _scalarSum(
      'SELECT COALESCE(SUM(transport_minor), 0) AS v '
      'FROM transfers WHERE 1 = 1${filter.clause}',
      filter.args,
    );
    return value.round();
  }

  /// إجماليات المشتريات: الخصومات والضرائب والنقل، كلٌّ × سعر صرف
  /// فاتورته، في النطاق.
  Future<({int discounts, int tax, int transport})> _purchaseTotals({
    String? from,
    String? to,
    String? asOf,
  }) async {
    final ({String clause, List<Object?> args}) filter =
        _dateFilter('date', from: from, to: to, asOf: asOf);
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COALESCE(SUM(discount_minor * exchange_rate), 0) '
      'AS discounts, '
      'COALESCE(SUM(tax_minor * exchange_rate), 0) AS tax, '
      'COALESCE(SUM(transport_minor * exchange_rate), 0) AS transport '
      'FROM purchase_invoices WHERE 1 = 1${filter.clause}',
      filter.args,
    );
    final Map<String, Object?> row = rows.first;
    return (
      discounts: (row['discounts'] as num).round(),
      tax: (row['tax'] as num).round(),
      transport: (row['transport'] as num).round(),
    );
  }

  /// تكلفة البضاعة المباعة (COGS) في النطاق.
  ///
  /// الصيغة (بأدلة من كود الحركات):
  /// - الاستهلاك: كل حركة مخزون صادرة (type='out'، qty_base سالبة)
  ///   بـ ref_type='sales_invoice' تحمل تكلفة الدفعة في
  ///   cost_minor_per_base — يكتبها _consumeStock من تكلفة الدفعة
  ///   المستهلكة بنظام FEFO — فتكلفة البيع =
  ///   Σ(−qty_base × cost_minor_per_base × سعر صرف الفاتورة).
  /// - المرتجع: مرتجع البيع يكتب حركة دخول (type='in') بـ
  ///   ref_type='sales_return' لكن cost_minor_per_base = 0 فيها
  ///   (انظر salesReturn)، فلا يمكن اشتقاق التكلفة المستردة من
  ///   الحركة نفسها. تُسترد التكلفة من تكلفة الدفعة الأصلية في
  ///   item_batches عبر batch_id في سطر المرتجع، وإن كان batch_id
  ///   فارغاً فمن متوسط تكلفة الاستهلاك الأصلي لنفس الفاتورة
  ///   والصنف (محسوباً بالعملة الأساسية أصلاً)، وإن لم يوجد فصفر.
  ///   التكلفة المستردة =
  ///   Σ(qty_base × التكلفة × سعر صرف الفاتورة الأصلية).
  /// - COGS = تكلفة الاستهلاك − التكلفة المستردة.
  /// - حركات التحويل (ref_type='transfer') ومرتجع الشراء
  ///   (ref_type='purchase_return') لا تدخل في COGS.
  Future<int> _cogs({String? from, String? to, String? asOf}) async {
    final ({String clause, List<Object?> args}) consumptionFilter =
        _dateFilter('m.date', from: from, to: to, asOf: asOf);
    final List<Map<String, Object?>> consumed =
        await _database.rawQuery(
      'SELECT m.ref_id AS invoice_id, m.item_id AS item_id, '
      'SUM(-m.qty_base) AS qty, '
      'SUM(-m.qty_base * m.cost_minor_per_base * i.exchange_rate) '
      'AS cost_base '
      'FROM stock_moves m '
      'JOIN sales_invoices i ON i.id = m.ref_id '
      "WHERE m.ref_type = 'sales_invoice'${consumptionFilter.clause} "
      'GROUP BY m.ref_id, m.item_id',
      consumptionFilter.args,
    );
    double consumedCost = 0;
    // متوسط التكلفة بالعملة الأساسية لكل (فاتورة، صنف) — للرجوع
    // إليه عند مرتجع بلا batch_id.
    final Map<String, double> avgCostByInvoiceItem = <String, double>{};
    for (final Map<String, Object?> row in consumed) {
      final double cost = (row['cost_base'] as num).toDouble();
      consumedCost += cost;
      final double qty = (row['qty'] as num).toDouble();
      if (qty > 0) {
        avgCostByInvoiceItem['${row['invoice_id']}:${row['item_id']}'] =
            cost / qty;
      }
    }
    final ({String clause, List<Object?> args}) returnsFilter =
        _dateFilter('r.date', from: from, to: to, asOf: asOf);
    final List<Map<String, Object?>> returns =
        await _database.rawQuery(
      'SELECT r.invoice_id AS invoice_id, l.item_id AS item_id, '
      'l.qty_base AS qty_base, '
      'b.cost_minor_per_base AS batch_cost, '
      'i.exchange_rate AS exchange_rate '
      'FROM sales_returns r '
      'JOIN sales_return_lines l ON l.return_id = r.id '
      'LEFT JOIN item_batches b ON b.id = l.batch_id '
      'JOIN sales_invoices i ON i.id = r.invoice_id '
      'WHERE 1 = 1${returnsFilter.clause}',
      returnsFilter.args,
    );
    double restoredCost = 0;
    for (final Map<String, Object?> row in returns) {
      final double qty = (row['qty_base'] as num).toDouble();
      final num? batchCost = row['batch_cost'] as num?;
      if (batchCost != null) {
        restoredCost += qty *
            batchCost.toDouble() *
            (row['exchange_rate'] as num).toDouble();
      } else {
        restoredCost += qty *
            (avgCostByInvoiceItem[
                    '${row['invoice_id']}:${row['item_id']}'] ??
                0);
      }
    }
    return (consumedCost - restoredCost).round();
  }

  /// الأرباح المحتجزة التراكمية (تُصفَّى بـ [asOf] عند إعطائه):
  /// صافي المبيعات − تكلفة البضاعة − المصروفات − نقل التحويلات +
  /// خصومات المشتريات − ضرائب المشتريات − نقل المشتريات.
  Future<int> _retainedProfit({String? asOf}) async {
    final ({int sales, int salesReturns, int netSales}) salesTotals =
        await _salesTotals(asOf: asOf);
    final int cogs = await _cogs(asOf: asOf);
    final int expenses = await _expensesTotal(asOf: asOf);
    final int transferTransport =
        await _transferTransportTotal(asOf: asOf);
    final ({int discounts, int tax, int transport}) purchaseTotals =
        await _purchaseTotals(asOf: asOf);
    return salesTotals.netSales -
        cogs -
        expenses -
        transferTransport +
        purchaseTotals.discounts -
        purchaseTotals.tax -
        purchaseTotals.transport;
  }

  /// قائمة الدخل في نطاق شامل [from]..[to] ('yyyy-MM-dd').
  /// المفاتيح: sales, salesReturns, netSales, cogs, grossProfit,
  /// expenses, transferTransport, netProfit.
  /// ملاحظة: تكلفة نقل التحويلات لا تدخل في expenses (تُستثنى
  /// بملاحظاتها 'تحويل رقم N') بل تُطرح مستقلة كـ transferTransport،
  /// فلا يُحتسب أي مبلغ مرتين.
  Future<Map<String, int>> profitLoss({
    required String from,
    required String to,
  }) async {
    final ({int sales, int salesReturns, int netSales}) salesTotals =
        await _salesTotals(from: from, to: to);
    final int cogs = await _cogs(from: from, to: to);
    final int expenses = await _expensesTotal(from: from, to: to);
    final int transferTransport =
        await _transferTransportTotal(from: from, to: to);
    final int grossProfit = salesTotals.netSales - cogs;
    final int netProfit = grossProfit - expenses - transferTransport;
    return <String, int>{
      'sales': salesTotals.sales,
      'salesReturns': salesTotals.salesReturns,
      'netSales': salesTotals.netSales,
      'cogs': cogs,
      'grossProfit': grossProfit,
      'expenses': expenses,
      'transferTransport': transferTransport,
      'netProfit': netProfit,
    };
  }

  /// مجموع الأرصدة الموجبة فقط لطرف (عميل/مورّد) في استعلام واحد،
  /// بإعادة استخدام تعبير الرصيد نفسه من
  /// listCustomersWithBalances / listSuppliersWithBalances.
  Future<int> _positiveBalanceSum(bool customers) async {
    final String balanceSql;
    final String table;
    if (customers) {
      table = 'customers';
      balanceSql = '(SELECT COALESCE(SUM(total_minor * exchange_rate), 0) '
          'FROM sales_invoices WHERE customer_id = c.id) '
          '- (SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
          'FROM sales_invoices WHERE customer_id = c.id) '
          '- (SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) '
          'FROM sales_returns r '
          'JOIN sales_invoices i ON i.id = r.invoice_id '
          'WHERE i.customer_id = c.id) '
          '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
          "FROM payments WHERE party_type = 'customer' "
          'AND party_id = c.id)';
    } else {
      table = 'suppliers';
      balanceSql = '(SELECT COALESCE(SUM(total_minor * exchange_rate), 0) '
          'FROM purchase_invoices WHERE supplier_id = c.id) '
          '- (SELECT COALESCE(SUM(paid_minor * exchange_rate), 0) '
          'FROM purchase_invoices WHERE supplier_id = c.id) '
          '- (SELECT COALESCE(SUM(r.total_minor * i.exchange_rate), 0) '
          'FROM purchase_returns r '
          'JOIN purchase_invoices i ON i.id = r.invoice_id '
          'WHERE i.supplier_id = c.id) '
          '- (SELECT COALESCE(SUM(amount_minor * exchange_rate), 0) '
          "FROM payments WHERE party_type = 'supplier' "
          'AND party_id = c.id)';
    }
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT COALESCE(SUM(b), 0) AS v FROM '
      '(SELECT $balanceSql AS b FROM $table c) WHERE b > 0',
    );
    return (rows.first['v'] as num).round();
  }

  /// الميزانية العمومية. [asOf] اختياري: يصفّي الأرباح المحتجزة
  /// التراكمية فقط حتى ذلك التاريخ، أما النقدية والذمم والمخزون
  /// والضرائب فهي القيم الحالية كما ينص العقد؛ وأي فرق يمتصه
  /// roundingDifference بالبناء.
  /// المفاتيح: cash, receivables, inventory, taxReceivable,
  /// totalAssets, payables, taxPayable, openingCapital,
  /// retainedProfit, roundingDifference, totalLiabilitiesEquity.
  Future<Map<String, int>> balanceSheet({String? asOf}) async {
    final int cash = await cashBalanceMinor();
    final int receivables = await _positiveBalanceSum(true);
    final int payables = await _positiveBalanceSum(false);
    final List<Map<String, Object?>> inventoryRows =
        await _database.rawQuery(
      'SELECT COALESCE(SUM(remaining * cost_minor_per_base), 0) AS v '
      'FROM (SELECT b.cost_minor_per_base AS cost_minor_per_base, '
      'COALESCE(SUM(m.qty_base), 0) AS remaining '
      'FROM item_batches b '
      'LEFT JOIN stock_moves m ON m.batch_id = b.id '
      'GROUP BY b.id HAVING remaining > 0)',
    );
    final int inventory = (inventoryRows.first['v'] as num).round();
    final double salesTax = await _scalarSum(
      'SELECT COALESCE(SUM(tax_minor), 0) AS v FROM sales_invoices',
      <Object?>[],
    );
    final double purchaseTax = await _scalarSum(
      'SELECT COALESCE(SUM(tax_minor), 0) AS v FROM purchase_invoices',
      <Object?>[],
    );
    final int taxBalance = salesTax.round() - purchaseTax.round();
    final int taxPayable = taxBalance > 0 ? taxBalance : 0;
    final int taxReceivable = taxBalance < 0 ? -taxBalance : 0;
    final int openingCapital = await getOpeningCapitalMinor();
    final int retainedProfit = await _retainedProfit(asOf: asOf);
    final int totalAssets = cash + receivables + inventory + taxReceivable;
    final int roundingDifference = totalAssets -
        (payables + taxPayable + openingCapital + retainedProfit);
    final int totalLiabilitiesEquity = payables +
        taxPayable +
        openingCapital +
        retainedProfit +
        roundingDifference;
    return <String, int>{
      'cash': cash,
      'receivables': receivables,
      'inventory': inventory,
      'taxReceivable': taxReceivable,
      'totalAssets': totalAssets,
      'payables': payables,
      'taxPayable': taxPayable,
      'openingCapital': openingCapital,
      'retainedProfit': retainedProfit,
      'roundingDifference': roundingDifference,
      'totalLiabilitiesEquity': totalLiabilitiesEquity,
    };
  }

  /// التدفقات النقدية في نطاق شامل [from]..[to] من حركات الصندوق.
  /// المفاتيح: salesIn, collectionsIn, purchasesOut,
  /// supplierPaymentsOut, expensesOut, transferTransportOut, net.
  /// تكلفة نقل التحويلات تُسجَّل في createTransfer كحركة 'expense'
  /// (لا نوع مستقل لها)، ويميزها أن صف المصروف المرتبط بها فئته
  /// 'نقل' وملاحظته 'تحويل رقم N'؛ لذا تُقسَّم حركات 'expense'
  /// على هذا العلامة: ما طابقها → transferTransportOut، وما عداه
  /// → expensesOut، فلا يُحتسب أي مبلغ مرتين في net.
  Future<Map<String, int>> cashFlow({
    required String from,
    required String to,
  }) async {
    final List<Map<String, Object?>> rows = await _database.rawQuery(
      'SELECT m.type AS type, m.direction AS direction, '
      "CASE WHEN m.type = 'expense' AND e.notes LIKE 'تحويل رقم %' "
      'THEN 1 ELSE 0 END AS is_transfer, '
      'COALESCE(SUM(m.amount_minor * m.exchange_rate), 0) AS v '
      'FROM cash_movements m '
      'LEFT JOIN expenses e '
      "ON e.id = m.ref_id AND m.ref_type = 'expense' "
      'WHERE m.date BETWEEN ? AND ? '
      'GROUP BY m.type, m.direction, is_transfer',
      <Object?>[from, to],
    );
    int salesIn = 0;
    int collectionsIn = 0;
    int purchasesOut = 0;
    int supplierPaymentsOut = 0;
    int expensesOut = 0;
    int transferTransportOut = 0;
    for (final Map<String, Object?> row in rows) {
      final String type = row['type'] as String;
      final String direction = row['direction'] as String;
      final int value = (row['v'] as num).round();
      if (type == 'sale_paid') {
        salesIn += value;
      } else if (type == 'payment' && direction == 'in') {
        collectionsIn += value;
      } else if (type == 'purchase_paid') {
        purchasesOut += value;
      } else if (type == 'payment' && direction == 'out') {
        supplierPaymentsOut += value;
      } else if (type == 'expense') {
        if ((row['is_transfer'] as num).toInt() == 1) {
          transferTransportOut += value;
        } else {
          expensesOut += value;
        }
      }
      // أنواع أخرى (مثل 'transfer' بين الحسابات النقدية) تُتجاهل:
      // ليست تدفقاً تشغيلياً داخل هذا التقرير.
    }
    final int net = salesIn +
        collectionsIn -
        purchasesOut -
        supplierPaymentsOut -
        expensesOut -
        transferTransportOut;
    return <String, int>{
      'salesIn': salesIn,
      'collectionsIn': collectionsIn,
      'purchasesOut': purchasesOut,
      'supplierPaymentsOut': supplierPaymentsOut,
      'expensesOut': expensesOut,
      'transferTransportOut': transferTransportOut,
      'net': net,
    };
  }

  /// ميزان المراجعة. كل صف: {account, debit_minor, credit_minor}.
  /// الطرفان متساويان بالبناء (فروقات التقريب على الطرف الذي
  /// يوازن الميزانية).
  Future<List<Map<String, Object?>>> trialBalance({String? asOf}) async {
    final Map<String, int> sheet = await balanceSheet(asOf: asOf);
    final int cash = sheet['cash']!;
    final int receivables = sheet['receivables']!;
    final int inventory = sheet['inventory']!;
    final int taxReceivable = sheet['taxReceivable']!;
    final int payables = sheet['payables']!;
    final int taxPayable = sheet['taxPayable']!;
    final int openingCapital = sheet['openingCapital']!;
    final int retainedProfit = sheet['retainedProfit']!;
    final int roundingDifference = sheet['roundingDifference']!;
    Map<String, Object?> row(
      String account,
      int debit,
      int credit,
    ) =>
        <String, Object?>{
          'account': account,
          'debit_minor': debit,
          'credit_minor': credit,
        };
    return <Map<String, Object?>>[
      row('النقدية', cash > 0 ? cash : 0, cash < 0 ? -cash : 0),
      row('الذمم المدينة', receivables, 0),
      row('المخزون', inventory, 0),
      row('ضريبة مستردة', taxReceivable, 0),
      row('الذمم الدائنة', 0, payables),
      row('ضريبة مستحقة', 0, taxPayable),
      row('رأس المال', 0, openingCapital),
      row(
        'الأرباح المحتجزة',
        retainedProfit < 0 ? -retainedProfit : 0,
        retainedProfit > 0 ? retainedProfit : 0,
      ),
      row(
        'فروقات تقريب',
        roundingDifference < 0 ? -roundingDifference : 0,
        roundingDifference > 0 ? roundingDifference : 0,
      ),
    ];
  }
}
