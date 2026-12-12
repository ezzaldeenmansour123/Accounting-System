import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../core/theme.dart';

/// Debt aging: per-party buckets (current, 1–30, 31–60, 61–90, 90+)
/// for customers and suppliers. Read-only.
class AgingScreen extends StatefulWidget {
  const AgingScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<AgingScreen> createState() => _AgingScreenState();
}

class _AgingScreenState extends State<AgingScreen> {
  bool _loading = true;
  String? _error;
  Map<String, Object?> _customersReport = {};
  Map<String, Object?> _suppliersReport = {};
  String _baseCurrency = 'SAR';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final customers = await widget.service.agingReport('customer');
      final suppliers = await widget.service.agingReport('supplier');
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _customersReport = customers;
        _suppliersReport = suppliers;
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

  List<Map<String, Object?>> _parties(Map<String, Object?> report) {
    final raw = report['parties'];
    if (raw is List) {
      return raw.whereType<Map<String, Object?>>().toList();
    }
    return [];
  }

  Map<String, Object?> _totals(Map<String, Object?> report) {
    final raw = report['totals'];
    if (raw is Map<String, Object?>) {
      return raw;
    }
    return {};
  }

  Widget _section(String title, Map<String, Object?> report) {
    final parties = _parties(report);
    final totals = _totals(report);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.gap),
        if (parties.isEmpty)
          const EmptyState(message: 'لا توجد مديونيات')
        else
          Card(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('الطرف')),
                  DataColumn(label: Text('حالية')),
                  DataColumn(label: Text('1–30')),
                  DataColumn(label: Text('31–60')),
                  DataColumn(label: Text('61–90')),
                  DataColumn(label: Text('+90')),
                  DataColumn(label: Text('الإجمالي')),
                ],
                rows: [
                  ...parties.map(
                    (party) => DataRow(
                      cells: [
                        DataCell(
                          Text(rowStr(party, ['party_name', 'name'])),
                        ),
                        DataCell(
                          MoneyText(
                            minor: rowInt(party, ['current']),
                            currency: _baseCurrency,
                          ),
                        ),
                        DataCell(
                          MoneyText(
                            minor: rowInt(party, ['d1_30']),
                            currency: _baseCurrency,
                          ),
                        ),
                        DataCell(
                          MoneyText(
                            minor: rowInt(party, ['d31_60']),
                            currency: _baseCurrency,
                          ),
                        ),
                        DataCell(
                          MoneyText(
                            minor: rowInt(party, ['d61_90']),
                            currency: _baseCurrency,
                          ),
                        ),
                        DataCell(
                          MoneyText(
                            minor: rowInt(party, ['d90plus']),
                            currency: _baseCurrency,
                          ),
                        ),
                        DataCell(
                          MoneyText(
                            minor: rowInt(party, ['total']),
                            currency: _baseCurrency,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  DataRow(
                    cells: [
                      const DataCell(
                        Text(
                          'الإجمالي',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      DataCell(
                        MoneyText(
                          minor: rowInt(totals, ['current']),
                          currency: _baseCurrency,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        MoneyText(
                          minor: rowInt(totals, ['d1_30']),
                          currency: _baseCurrency,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        MoneyText(
                          minor: rowInt(totals, ['d31_60']),
                          currency: _baseCurrency,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        MoneyText(
                          minor: rowInt(totals, ['d61_90']),
                          currency: _baseCurrency,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        MoneyText(
                          minor: rowInt(totals, ['d90plus']),
                          currency: _baseCurrency,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        MoneyText(
                          minor: rowInt(totals, ['total']),
                          currency: _baseCurrency,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('أعمار الديون')),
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
                      _section('مديونيات العملاء', _customersReport),
                      const SizedBox(height: AppSpacing.section),
                      _section('مستحقات الموردين', _suppliersReport),
                    ],
                  ),
                ),
    );
  }
}
