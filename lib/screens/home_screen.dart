import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';

/// Home dashboard: today's sales and collections, cash balance,
/// low-stock items and batches close to expiry. Every number comes from
/// the service; when there is nothing yet the empty state says so.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _loading = true;
  String? _error;
  Map<String, int> _today = {};
  int _cashMinor = 0;
  String _baseCurrency = 'SAR';
  List<Map<String, Object?>> _lowStock = [];
  List<Map<String, Object?>> _expiring = [];
  int _dueChequesCount = 0;
  int _dueCollectionsCount = 0;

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
      final today = await widget.service.todayTotals();
      final cash = await widget.service.cashBalanceMinor();
      final base = await widget.service.getBaseCurrency();
      final lowStock = await widget.service.lowStockItems();
      final expiring = await widget.service.expiringBatches();
      int dueCheques = 0;
      int dueCollections = 0;
      try {
        dueCheques =
            (await widget.service.dueCheques(withinDays: 7)).length;
      } catch (_) {
        dueCheques = 0;
      }
      try {
        dueCollections =
            (await widget.service.collectionsDue(daysAhead: 0)).length;
      } catch (_) {
        dueCollections = 0;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _today = today;
        _cashMinor = cash;
        _baseCurrency = base.toString();
        _lowStock = lowStock;
        _expiring = expiring;
        _dueChequesCount = dueCheques;
        _dueCollectionsCount = dueCollections;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الرئيسية')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 12),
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
                    padding: const EdgeInsets.all(16),
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _SummaryCard(
                            title: 'مبيعات اليوم',
                            minor: _today['sales'] ?? 0,
                            currency: _baseCurrency,
                            icon: Icons.point_of_sale,
                          ),
                          _SummaryCard(
                            title: 'تحصيلات اليوم',
                            minor: _today['payments'] ?? 0,
                            currency: _baseCurrency,
                            icon: Icons.payments_outlined,
                          ),
                          _SummaryCard(
                            title: 'رصيد الصندوق',
                            minor: _cashMinor,
                            currency: _baseCurrency,
                            icon: Icons.account_balance_wallet_outlined,
                          ),
                          _CountCard(
                            title: 'شيكات تستحق خلال 7 أيام',
                            count: _dueChequesCount,
                            icon: Icons.receipt_long_outlined,
                          ),
                          _CountCard(
                            title: 'تحصيلات مستحقة اليوم',
                            count: _dueCollectionsCount,
                            icon: Icons.payments_outlined,
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'أصناف شارفت على النفاد (${_lowStock.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (_lowStock.isEmpty)
                        const EmptyState(
                          message: 'لا توجد بيانات بعد',
                          icon: Icons.inventory_2_outlined,
                        )
                      else
                        ..._lowStock.take(5).map(
                              (row) => ListTile(
                                leading: const Icon(
                                  Icons.warning_amber_outlined,
                                  color: Colors.red,
                                ),
                                title: Text(
                                  rowStr(row, ['name', 'item_name']),
                                ),
                                subtitle: Text(
                                  'الحد الأدنى: ${rowDouble(row, ['min_stock'])}',
                                ),
                                trailing: Text(
                                  rowDouble(row, [
                                    'total_qty',
                                    'qty_base',
                                    'qty',
                                    'stock',
                                  ]).toString(),
                                ),
                              ),
                            ),
                      const SizedBox(height: 24),
                      Text(
                        'دفعات قاربت على الانتهاء (${_expiring.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (_expiring.isEmpty)
                        const EmptyState(
                          message: 'لا توجد بيانات بعد',
                          icon: Icons.event_outlined,
                        )
                      else
                        ..._expiring.take(5).map(
                              (row) => ListTile(
                                leading: const Icon(
                                  Icons.event_outlined,
                                  color: Colors.orange,
                                ),
                                title: Text(
                                  rowStr(row, ['item_name', 'name']),
                                ),
                                subtitle: Text(
                                  'الكمية: ${rowDouble(row, ['qty_base', 'qty'])}',
                                ),
                                trailing: Text(
                                  rowStr(row, ['expiry_date', 'expiry']),
                                ),
                              ),
                            ),
                    ],
                  ),
                ),
    );
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard({
    required this.title,
    required this.count,
    required this.icon,
  });

  final String title;
  final int count;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                count.toString(),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: count > 0 ? Colors.orange : null,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.minor,
    required this.currency,
    required this.icon,
  });

  final String title;
  final int minor;
  final String currency;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 220,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              MoneyText(
                minor: minor,
                currency: currency,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
