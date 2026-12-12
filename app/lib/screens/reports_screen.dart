import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/accounting_service.dart';
import '../core/database.dart';
import '../core/export.dart';
import '../core/money.dart';
import '../core/repositories.dart';
import '../core/theme.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/sortable_table.dart';

/// شاشة التقارير المالية — المرحلة 3.
///
/// الأقسام عبر [ReportsRepository]: قائمة الأرباح والخسائر،
/// الميزانية، التدفق النقدي، ميزان المراجعة.
/// التصدير عبر [ExportService]: Excel للفواتير وPDF للتقارير،
/// والطباعة عبر طرق الطباعة نفسها. ملفات التصدير تُحفظ في مجلد
/// مستندات التطبيق ويُعرض مسارها في حوار.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  late final ReportsRepository _reportsRepo;
  late final ExportService _exportService;

  bool _loading = true;
  String? _error;
  String _from = '';
  String _to = '';
  String _baseCurrency = 'SAR';
  Map<String, int> _profitLoss = {};
  Map<String, int> _balanceSheet = {};
  Map<String, int> _cashFlow = {};
  List<Map<String, Object?>> _trialBalance = [];
  bool _busy = false;
  String? _trialSortKey;
  bool _trialAscending = true;

  @override
  void initState() {
    super.initState();
    _reportsRepo = ReportsRepository(widget.service);
    _exportService = ExportService(widget.service);
    final now = DateTime.now();
    _from =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
    _to = todayIsoString();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profitLoss = await _reportsRepo.profitLoss(
        from: _from,
        to: _to,
      );
      final balanceSheet = await _reportsRepo.balanceSheet(asOf: _to);
      final cashFlow = await _reportsRepo.cashFlow(from: _from, to: _to);
      final trialBalance = await _reportsRepo.trialBalance(asOf: _to);
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _profitLoss = profitLoss;
        _balanceSheet = balanceSheet;
        _cashFlow = cashFlow;
        _trialBalance = trialBalance;
        _baseCurrency = base.toString();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final initial =
        DateTime.tryParse(isFrom ? _from : _to) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) {
      return;
    }
    final iso =
        '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() {
      if (isFrom) {
        _from = iso;
      } else {
        _to = iso;
      }
    });
    await _load();
  }

  Future<void> _showSavedPath(String path) async {
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تم التصدير'),
        content: Text('حُفظ الملف في:\n$path'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('حسناً'),
          ),
        ],
      ),
    );
  }

  void _showError(Object e) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(e.toString())),
    );
  }

  Future<void> _exportInvoicesExcel(String type) async {
    setState(() {
      _busy = true;
    });
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = await _exportService.exportInvoicesExcel(
        type: type,
        from: _from,
        to: _to,
        directory: dir,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      await _showSavedPath(file.path);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      _showError(e);
    }
  }

  List<String> _reportLines(String title, Map<String, int> values,
      List<(String, String)> labels) {
    final lines = <String>[title, 'من $_from إلى $_to'];
    for (final (label, key) in labels) {
      lines.add('$label: ${Money.format(values[key] ?? 0, _baseCurrency)}');
    }
    return lines;
  }

  Future<void> _exportReportPdf(
    String title,
    Map<String, int> values,
    List<(String, String)> labels,
  ) async {
    setState(() {
      _busy = true;
    });
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = await _exportService.exportReportPdf(
        title: title,
        lines: _reportLines(title, values, labels),
        directory: dir,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      await _showSavedPath(file.path);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      _showError(e);
    }
  }

  Future<void> _printReportPdf(
    String title,
    Map<String, int> values,
    List<(String, String)> labels,
  ) async {
    setState(() {
      _busy = true;
    });
    try {
      await _exportService.printReportPdf(
        title: title,
        lines: _reportLines(title, values, labels),
      );
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      _showError(e);
    }
  }

  Widget _moneyRow(String label, int minor, {bool bold = false}) {
    final style = bold
        ? const TextStyle(fontWeight: FontWeight.bold)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          MoneyText(
            minor: minor,
            currency: _baseCurrency,
            style: style,
          ),
        ],
      ),
    );
  }

  Widget _reportCard({
    required String title,
    required List<Widget> rows,
    required VoidCallback onExportPdf,
    required VoidCallback onPrint,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppSectionHeader(title: title),
            const SizedBox(height: AppSpacing.gap),
            ...rows,
            const SizedBox(height: AppSpacing.card),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : onExportPdf,
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: const Text('تصدير PDF'),
                  ),
                ),
                const SizedBox(width: AppSpacing.gap),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : onPrint,
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('طباعة'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Map<String, Object?>> get _sortedTrial {
    if (_trialSortKey == null) {
      return _trialBalance;
    }
    final sorted = [..._trialBalance];
    int compare(Map<String, Object?> a, Map<String, Object?> b) {
      switch (_trialSortKey) {
        case 'account':
          return rowStr(a, ['account']).compareTo(rowStr(b, ['account']));
        case 'debit':
          return rowInt(a, ['debit_minor']).compareTo(
            rowInt(b, ['debit_minor']),
          );
        case 'credit':
          return rowInt(a, ['credit_minor']).compareTo(
            rowInt(b, ['credit_minor']),
          );
        default:
          return 0;
      }
    }

    sorted.sort(
      (a, b) => _trialAscending ? compare(a, b) : compare(b, a),
    );
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: AppSpacing.card),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.page),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _pickDate(isFrom: true),
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                              ),
                              label: Text('من: $_from'),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.gap),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _pickDate(isFrom: false),
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                              ),
                              label: Text('إلى: $_to'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.section),
                      _reportCard(
                        title: 'قائمة الأرباح والخسائر',
                        rows: [
                          _moneyRow(
                            'المبيعات',
                            _profitLoss['sales'] ?? 0,
                          ),
                          _moneyRow(
                            'مرتجعات المبيعات',
                            _profitLoss['salesReturns'] ?? 0,
                          ),
                          _moneyRow(
                            'صافي المبيعات',
                            _profitLoss['netSales'] ?? 0,
                          ),
                          _moneyRow(
                            'تكلفة البضاعة المباعة',
                            _profitLoss['cogs'] ?? 0,
                          ),
                          _moneyRow(
                            'إجمالي الربح',
                            _profitLoss['grossProfit'] ?? 0,
                            bold: true,
                          ),
                          _moneyRow(
                            'المصروفات',
                            _profitLoss['expenses'] ?? 0,
                          ),
                          _moneyRow(
                            'مصروف نقل التحويلات',
                            _profitLoss['transferTransport'] ?? 0,
                          ),
                          _moneyRow(
                            'صافي الربح',
                            _profitLoss['netProfit'] ?? 0,
                            bold: true,
                          ),
                        ],
                        onExportPdf: () => _exportReportPdf(
                          'قائمة الأرباح والخسائر',
                          _profitLoss,
                          const [
                            ('المبيعات', 'sales'),
                            ('مرتجعات المبيعات', 'salesReturns'),
                            ('صافي المبيعات', 'netSales'),
                            ('تكلفة البضاعة المباعة', 'cogs'),
                            ('إجمالي الربح', 'grossProfit'),
                            ('المصروفات', 'expenses'),
                            ('مصروف نقل التحويلات', 'transferTransport'),
                            ('صافي الربح', 'netProfit'),
                          ],
                        ),
                        onPrint: () => _printReportPdf(
                          'قائمة الأرباح والخسائر',
                          _profitLoss,
                          const [
                            ('المبيعات', 'sales'),
                            ('مرتجعات المبيعات', 'salesReturns'),
                            ('صافي المبيعات', 'netSales'),
                            ('تكلفة البضاعة المباعة', 'cogs'),
                            ('إجمالي الربح', 'grossProfit'),
                            ('المصروفات', 'expenses'),
                            ('مصروف نقل التحويلات', 'transferTransport'),
                            ('صافي الربح', 'netProfit'),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.section),
                      _reportCard(
                        title: 'الميزانية (حتى $_to)',
                        rows: [
                          _moneyRow('النقد', _balanceSheet['cash'] ?? 0),
                          _moneyRow(
                            'الذمم المدينة',
                            _balanceSheet['receivables'] ?? 0,
                          ),
                          _moneyRow(
                            'المخزون',
                            _balanceSheet['inventory'] ?? 0,
                          ),
                          _moneyRow(
                            'ضريبة مستحقة للمنشأة',
                            _balanceSheet['taxReceivable'] ?? 0,
                          ),
                          _moneyRow(
                            'إجمالي الأصول',
                            _balanceSheet['totalAssets'] ?? 0,
                            bold: true,
                          ),
                          _moneyRow(
                            'الذمم الدائنة',
                            _balanceSheet['payables'] ?? 0,
                          ),
                          _moneyRow(
                            'ضريبة مستحقة',
                            _balanceSheet['taxPayable'] ?? 0,
                          ),
                          _moneyRow(
                            'رأس المال الافتتاحي',
                            _balanceSheet['openingCapital'] ?? 0,
                          ),
                          _moneyRow(
                            'الأرباح المحتجزة',
                            _balanceSheet['retainedProfit'] ?? 0,
                          ),
                          _moneyRow(
                            'فرق التقريب',
                            _balanceSheet['roundingDifference'] ?? 0,
                          ),
                          _moneyRow(
                            'إجمالي الخصوم وحقوق الملكية',
                            _balanceSheet['totalLiabilitiesEquity'] ?? 0,
                            bold: true,
                          ),
                        ],
                        onExportPdf: () => _exportReportPdf(
                          'الميزانية',
                          _balanceSheet,
                          const [
                            ('النقد', 'cash'),
                            ('الذمم المدينة', 'receivables'),
                            ('المخزون', 'inventory'),
                            ('ضريبة مستحقة للمنشأة', 'taxReceivable'),
                            ('إجمالي الأصول', 'totalAssets'),
                            ('الذمم الدائنة', 'payables'),
                            ('ضريبة مستحقة', 'taxPayable'),
                            ('رأس المال الافتتاحي', 'openingCapital'),
                            ('الأرباح المحتجزة', 'retainedProfit'),
                            ('فرق التقريب', 'roundingDifference'),
                            (
                              'إجمالي الخصوم وحقوق الملكية',
                              'totalLiabilitiesEquity',
                            ),
                          ],
                        ),
                        onPrint: () => _printReportPdf(
                          'الميزانية',
                          _balanceSheet,
                          const [
                            ('النقد', 'cash'),
                            ('الذمم المدينة', 'receivables'),
                            ('المخزون', 'inventory'),
                            ('ضريبة مستحقة للمنشأة', 'taxReceivable'),
                            ('إجمالي الأصول', 'totalAssets'),
                            ('الذمم الدائنة', 'payables'),
                            ('ضريبة مستحقة', 'taxPayable'),
                            ('رأس المال الافتتاحي', 'openingCapital'),
                            ('الأرباح المحتجزة', 'retainedProfit'),
                            ('فرق التقريب', 'roundingDifference'),
                            (
                              'إجمالي الخصوم وحقوق الملكية',
                              'totalLiabilitiesEquity',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.section),
                      _reportCard(
                        title: 'التدفق النقدي',
                        rows: [
                          _moneyRow(
                            'مقبوضات المبيعات',
                            _cashFlow['salesIn'] ?? 0,
                          ),
                          _moneyRow(
                            'مقبوضات التحصيل',
                            _cashFlow['collectionsIn'] ?? 0,
                          ),
                          _moneyRow(
                            'مدفوعات المشتريات',
                            _cashFlow['purchasesOut'] ?? 0,
                          ),
                          _moneyRow(
                            'مدفوعات الموردين',
                            _cashFlow['supplierPaymentsOut'] ?? 0,
                          ),
                          _moneyRow(
                            'المصروفات',
                            _cashFlow['expensesOut'] ?? 0,
                          ),
                          _moneyRow(
                            'مصروف نقل التحويلات',
                            _cashFlow['transferTransportOut'] ?? 0,
                          ),
                          _moneyRow(
                            'صافي التدفق',
                            _cashFlow['net'] ?? 0,
                            bold: true,
                          ),
                        ],
                        onExportPdf: () => _exportReportPdf(
                          'التدفق النقدي',
                          _cashFlow,
                          const [
                            ('مقبوضات المبيعات', 'salesIn'),
                            ('مقبوضات التحصيل', 'collectionsIn'),
                            ('مدفوعات المشتريات', 'purchasesOut'),
                            ('مدفوعات الموردين', 'supplierPaymentsOut'),
                            ('المصروفات', 'expensesOut'),
                            ('مصروف نقل التحويلات', 'transferTransportOut'),
                            ('صافي التدفق', 'net'),
                          ],
                        ),
                        onPrint: () => _printReportPdf(
                          'التدفق النقدي',
                          _cashFlow,
                          const [
                            ('مقبوضات المبيعات', 'salesIn'),
                            ('مقبوضات التحصيل', 'collectionsIn'),
                            ('مدفوعات المشتريات', 'purchasesOut'),
                            ('مدفوعات الموردين', 'supplierPaymentsOut'),
                            ('المصروفات', 'expensesOut'),
                            ('مصروف نقل التحويلات', 'transferTransportOut'),
                            ('صافي التدفق', 'net'),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.section),
                      const AppSectionHeader(title: 'ميزان المراجعة'),
                      const SizedBox(height: AppSpacing.gap),
                      if (_trialBalance.isEmpty)
                        const EmptyState(
                          message: 'لا توجد بيانات بعد',
                        )
                      else
                        SizedBox(
                          height: 320,
                          child: SortableTable(
                            sortKey: _trialSortKey,
                            sortAscending: _trialAscending,
                            onSort: (key, ascending) {
                              setState(() {
                                _trialSortKey = key;
                                _trialAscending = ascending;
                              });
                            },
                            columns: const [
                              SortableColumn(
                                label: 'الحساب',
                                sortKey: 'account',
                              ),
                              SortableColumn(
                                label: 'مدين',
                                sortKey: 'debit',
                                numeric: true,
                              ),
                              SortableColumn(
                                label: 'دائن',
                                sortKey: 'credit',
                                numeric: true,
                              ),
                            ],
                            rows: [
                              for (final row in _sortedTrial)
                                SortableRow(
                                  cells: [
                                    Text(
                                      rowStr(row, ['account']),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    MoneyText(
                                      minor: rowInt(
                                        row,
                                        ['debit_minor'],
                                      ),
                                      currency: _baseCurrency,
                                    ),
                                    MoneyText(
                                      minor: rowInt(
                                        row,
                                        ['credit_minor'],
                                      ),
                                      currency: _baseCurrency,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: AppSpacing.section),
                      const AppSectionHeader(title: 'تصدير الفواتير Excel'),
                      const SizedBox(height: AppSpacing.gap),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _exportInvoicesExcel('sales'),
                              icon: const Icon(
                                Icons.table_chart_outlined,
                              ),
                              label: const Text('فواتير البيع Excel'),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.gap),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _exportInvoicesExcel('purchase'),
                              icon: const Icon(
                                Icons.table_chart_outlined,
                              ),
                              label: const Text('فواتير الشراء Excel'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
    );
  }
}
