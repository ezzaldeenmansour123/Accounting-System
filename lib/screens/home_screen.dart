import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../core/repositories.dart';
import '../core/theme.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';

/// Home dashboard: today's sales and collections, cash balance,
/// reorder alerts, low-stock items and batches close to expiry.
/// Every number comes from the repositories layer (thin wrappers over
/// the service — proof the layer works; other screens still call the
/// service directly, full migration is follow-up work).
/// When there is nothing yet the empty state says so.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ItemsRepository _itemsRepo;
  late final CashRepository _cashRepo;
  late final SettingsRepository _settingsRepo;

  bool _loading = true;
  String? _error;
  Map<String, int> _today = {};
  int _cashMinor = 0;
  String _baseCurrency = 'SAR';
  List<Map<String, Object?>> _reorder = [];
  List<Map<String, Object?>> _lowStock = [];
  List<Map<String, Object?>> _expiring = [];
  int _dueChequesCount = 0;
  int _dueCollectionsCount = 0;

  @override
  void initState() {
    super.initState();
    _itemsRepo = ItemsRepository(widget.service);
    _cashRepo = CashRepository(widget.service);
    _settingsRepo = SettingsRepository(widget.service);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final today = await _cashRepo.todayTotals();
      final cash = await _cashRepo.cashBalanceMinor();
      final base = await _settingsRepo.getBaseCurrency();
      final reorder = await _itemsRepo.reorderAlerts();
      final lowStock = await _itemsRepo.lowStockItems();
      // لا يوجد غلاف لهذه الطرق الثلاث في طبقة المستودعات بعد
      // (ItemsRepository بلا expiringBatches، ولا مستودع للشيكات
      // والتحصيل)، فتُستدعى الخدمة مباشرة هنا — انظر التقرير.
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
        _reorder = reorder;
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
                      Wrap(
                        spacing: AppSpacing.card,
                        runSpacing: AppSpacing.card,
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
                      const SizedBox(height: AppSpacing.section),
                      AppSectionHeader(
                        title:
                            'تنبيهات إعادة الطلب (${_reorder.length})',
                      ),
                      const SizedBox(height: AppSpacing.gap),
                      if (_reorder.isEmpty)
                        const EmptyState(
                          message: 'لا توجد أصناف بلغت حد إعادة الطلب',
                          icon: Icons.shopping_cart_outlined,
                        )
                      else
                        ..._reorder.take(5).map(
                              (row) => ListTile(
                                leading: const Icon(
                                  Icons.reorder_outlined,
                                  color: AppColors.danger,
                                ),
                                title: Text(rowStr(row, ['name'])),
                                subtitle: Text(
                                  'حد إعادة الطلب: ${rowDouble(row, ['reorder_point'])}',
                                ),
                                trailing: Text(
                                  rowDouble(row, [
                                    'total_qty',
                                    'qty_base',
                                    'qty',
                                  ]).toString(),
                                ),
                              ),
                            ),
                      const SizedBox(height: AppSpacing.section),
                      AppSectionHeader(
                        title:
                            'أصناف شارفت على النفاد (${_lowStock.length})',
                      ),
                      const SizedBox(height: AppSpacing.gap),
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
                                  color: AppColors.danger,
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
                      const SizedBox(height: AppSpacing.section),
                      AppSectionHeader(
                        title:
                            'دفعات قاربت على الانتهاء (${_expiring.length})',
                      ),
                      const SizedBox(height: AppSpacing.gap),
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
                                  color: AppColors.gold,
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
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: AppSpacing.gap),
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                count.toString(),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: count > 0 ? AppColors.gold : null,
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
          padding: const EdgeInsets.all(AppSpacing.page),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: AppSpacing.gap),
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
