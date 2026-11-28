import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../core/permissions.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/search_picker.dart';
import '../core/theme.dart';

/// Cheques: received and issued, with due-date alerts and
/// clear / bounce / return actions by status.
class ChequesScreen extends StatefulWidget {
  const ChequesScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<ChequesScreen> createState() => _ChequesScreenState();
}

class _ChequesScreenState extends State<ChequesScreen> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _cheques = [];
  final ScrollController _scrollController = ScrollController();
  bool _hasMore = true;
  String _baseCurrency = 'SAR';
  int _dueCount = 0;

  String? _directionFilter;
  String? _statusFilter;

  bool get _canManage => appSession.can('cheques.manage');

  static String _todayIso() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static String _formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 300 &&
        _hasMore &&
        !_loadingMore &&
        !_loading) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cheques = await widget.service.listCheques(
        direction: _directionFilter,
        status: _statusFilter,
        limit: _pageSize,
      );
      final base = await widget.service.getBaseCurrency();
      int dueCount = 0;
      try {
        final due = await widget.service.dueCheques(withinDays: 7);
        dueCount = due.length;
      } catch (_) {
        dueCount = 0;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _cheques = cheques;
        _hasMore = cheques.length == _pageSize;
        _baseCurrency = base.toString();
        _dueCount = dueCount;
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

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) {
      return;
    }
    setState(() {
      _loadingMore = true;
    });
    try {
      final page = await widget.service.listCheques(
        direction: _directionFilter,
        status: _statusFilter,
        limit: _pageSize,
        offset: _cheques.length,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _cheques = <Map<String, Object?>>[..._cheques, ...page];
        _hasMore = page.length == _pageSize;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingMore = false;
        });
      }
    }
  }

  void _setDirectionFilter(String? direction) {
    setState(() {
      _directionFilter = direction;
    });
    _load();
  }

  void _setStatusFilter(String? status) {
    setState(() {
      _statusFilter = status;
    });
    _load();
  }

  Color? _dueColor(String dueDate) {
    if (dueDate.isEmpty) {
      return null;
    }
    final today = _todayIso();
    if (dueDate.compareTo(today) < 0) {
      return AppColors.danger;
    }
    final due = DateTime.tryParse(dueDate);
    if (due != null &&
        due.difference(DateTime.now()).inDays <= 7) {
      return AppColors.gold;
    }
    return null;
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'pending':
        return 'معلق';
      case 'cleared':
        return 'محصل';
      case 'bounced':
        return 'مرتجع';
      case 'returned':
        return 'مرجع';
      default:
        return status;
    }
  }

  Future<void> _showAddDialog() async {
    var direction = 'received';
    var partyType = 'customer';
    Map<String, Object?>? party;
    var amountMinor = 0;
    var currency = _baseCurrency;
    var rate = 1.0;
    final chequeNoController = TextEditingController();
    final bankController = TextEditingController();
    final notesController = TextEditingController();
    String? issueDate = _todayIso();
    String? dueDate;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إضافة شيك'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: direction,
                  decoration: const InputDecoration(
                    labelText: 'نوع الشيك',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'received',
                      child: Text('وارد (من عميل)'),
                    ),
                    DropdownMenuItem(
                      value: 'issued',
                      child: Text('صادر (إلى مورد)'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() {
                        direction = value;
                        partyType =
                            value == 'received' ? 'customer' : 'supplier';
                        party = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: AppSpacing.card),
                InkWell(
                  onTap: () async {
                    final picked = await SearchPicker.show(
                      context: context,
                      title: partyType == 'customer'
                          ? 'اختر العميل'
                          : 'اختر المورد',
                      searchHint: 'ابحث ببداية الاسم…',
                      search: (query) => partyType == 'customer'
                          ? widget.service.listCustomers(
                              limit: 30,
                              query: query,
                            )
                          : widget.service.listSuppliers(
                              limit: 30,
                              query: query,
                            ),
                    );
                    if (picked != null) {
                      setDialogState(() => party = picked);
                    }
                  },
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: partyType == 'customer' ? 'العميل' : 'المورد',
                      border: const OutlineInputBorder(),
                      suffixIcon: const Icon(Icons.search),
                    ),
                    child: Text(
                      party == null
                          ? 'اضغط لاختيار الطرف'
                          : rowStr(party!, ['name']),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                AmountField(
                  label: 'المبلغ',
                  onMinorChanged: (value) => amountMinor = value,
                ),
                const SizedBox(height: AppSpacing.card),
                TextField(
                  controller: chequeNoController,
                  decoration: const InputDecoration(
                    labelText: 'رقم الشيك (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                TextField(
                  controller: bankController,
                  decoration: const InputDecoration(
                    labelText: 'البنك (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                DropdownButtonFormField<String>(
                  initialValue: currency,
                  decoration: const InputDecoration(
                    labelText: 'العملة',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'SAR', child: Text('SAR')),
                    DropdownMenuItem(value: 'YER', child: Text('YER')),
                    DropdownMenuItem(value: 'USD', child: Text('USD')),
                  ],
                  onChanged: (value) async {
                    if (value == null) {
                      return;
                    }
                    var newRate = 1.0;
                    if (value != _baseCurrency) {
                      newRate =
                          await widget.service.getExchangeRate(value);
                    }
                    setDialogState(() {
                      currency = value;
                      rate = newRate;
                    });
                  },
                ),
                const SizedBox(height: AppSpacing.card),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الإصدار: ${issueDate ?? '—'}',
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: now,
                          firstDate: DateTime(now.year - 5),
                          lastDate: DateTime(now.year + 5),
                        );
                        if (picked != null) {
                          setDialogState(
                            () => issueDate = _formatDate(picked),
                          );
                        }
                      },
                      child: const Text('اختيار'),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'الاستحقاق: ${dueDate ?? '—'}',
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: now,
                          firstDate: DateTime(now.year - 5),
                          lastDate: DateTime(now.year + 5),
                        );
                        if (picked != null) {
                          setDialogState(
                            () => dueDate = _formatDate(picked),
                          );
                        }
                      },
                      child: const Text('اختيار'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.card),
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(
                    labelText: 'ملاحظات (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (rowId(party ?? <String, Object?>{}) == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('اختر الطرف أولاً')),
                  );
                  return;
                }
                if (amountMinor <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('أدخل مبلغاً أكبر من صفر'),
                    ),
                  );
                  return;
                }
                if (issueDate == null || dueDate == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('اختر تاريخي الإصدار والاستحقاق'),
                    ),
                  );
                  return;
                }
                Navigator.of(context).pop(true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final chequeNo = chequeNoController.text.trim();
    final bank = bankController.text.trim();
    final notes = notesController.text.trim();
    chequeNoController.dispose();
    bankController.dispose();
    notesController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.createCheque(
        direction: direction,
        partyType: partyType,
        partyId: rowId(party!)!,
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: rate,
        chequeNo: chequeNo.isEmpty ? null : chequeNo,
        bankName: bank.isEmpty ? null : bank,
        issueDate: issueDate!,
        dueDate: dueDate!,
        notes: notes.isEmpty ? null : notes,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _clearCheque(Map<String, Object?> cheque) async {
    final chequeId = rowId(cheque);
    if (chequeId == null) {
      return;
    }
    List<Map<String, Object?>> accounts = [];
    try {
      accounts = await widget.service.listCashAccounts();
    } catch (_) {
      accounts = [];
    }
    Map<String, Object?>? account =
        accounts.isEmpty ? null : accounts.first;
    if (!mounted) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تحصيل / صرف الشيك'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('سيُسجل الشيك محصلاً ويُقيد مبلغه في الحساب المختار.'),
              const SizedBox(height: AppSpacing.card),
              InkWell(
                onTap: () async {
                  final picked = await SearchPicker.show(
                    context: context,
                    title: 'اختر الحساب',
                    searchHint: 'ابحث بالاسم…',
                    search: (query) async {
                      final q = query.trim();
                      if (q.isEmpty) {
                        return accounts;
                      }
                      return accounts
                          .where(
                            (a) => rowStr(a, ['name']).startsWith(q),
                          )
                          .toList();
                    },
                    subtitleKeys: const ['type', 'currency'],
                    allowNoneLabel: 'بدون حساب محدد',
                  );
                  if (picked != null) {
                    setDialogState(() {
                      account =
                          rowId(picked) == null ? null : picked;
                    });
                  }
                },
                borderRadius: BorderRadius.circular(4),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'الحساب',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.search),
                  ),
                  child: Text(
                    account == null
                        ? 'بدون حساب محدد'
                        : rowStr(account!, ['name']),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('تأكيد التحصيل'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      await widget.service.clearCheque(
        chequeId,
        cashAccountId: rowId(account ?? <String, Object?>{}),
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _bounceCheque(Map<String, Object?> cheque) async {
    final chequeId = rowId(cheque);
    if (chequeId == null) {
      return;
    }
    try {
      await widget.service.bounceCheque(chequeId);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _returnCheque(Map<String, Object?> cheque) async {
    final chequeId = rowId(cheque);
    if (chequeId == null) {
      return;
    }
    try {
      await widget.service.returnCheque(chequeId);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الشيكات')),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _showAddDialog,
              icon: const Icon(Icons.add),
              label: const Text('إضافة شيك'),
            )
          : null,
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
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_dueCount > 0)
                            Card(
                              color: AppColors.goldLight,
                              child: Padding(
                                padding: const EdgeInsets.all(AppSpacing.card),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.warning_amber_outlined,
                                      color: AppColors.gold,
                                    ),
                                    const SizedBox(width: AppSpacing.gap),
                                    Expanded(
                                      child: Text(
                                        'شيكات تستحق خلال 7 أيام (منها متأخرة): $_dueCount',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          const SizedBox(height: AppSpacing.gap),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _filterChip(
                                  'الكل',
                                  _directionFilter == null,
                                  () => _setDirectionFilter(null),
                                ),
                                _filterChip(
                                  'واردة',
                                  _directionFilter == 'received',
                                  () => _setDirectionFilter('received'),
                                ),
                                _filterChip(
                                  'صادرة',
                                  _directionFilter == 'issued',
                                  () => _setDirectionFilter('issued'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.gap),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                _filterChip(
                                  'كل الحالات',
                                  _statusFilter == null,
                                  () => _setStatusFilter(null),
                                ),
                                _filterChip(
                                  'معلقة',
                                  _statusFilter == 'pending',
                                  () => _setStatusFilter('pending'),
                                ),
                                _filterChip(
                                  'محصلة',
                                  _statusFilter == 'cleared',
                                  () => _setStatusFilter('cleared'),
                                ),
                                _filterChip(
                                  'مرتجعة',
                                  _statusFilter == 'bounced',
                                  () => _setStatusFilter('bounced'),
                                ),
                                _filterChip(
                                  'مرجعة',
                                  _statusFilter == 'returned',
                                  () => _setStatusFilter('returned'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.gap),
                    Expanded(
                      child: _cheques.isEmpty
                          ? const EmptyState(message: 'لا توجد شيكات بعد')
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: ListView.builder(
                                controller: _scrollController,
                                itemCount: _cheques.length +
                                    (_loadingMore ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= _cheques.length) {
                                    return const Padding(
                                      padding: EdgeInsets.all(AppSpacing.page),
                                      child: Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    );
                                  }
                                  final cheque = _cheques[index];
                                  final status =
                                      rowStr(cheque, ['status'], 'pending');
                                  final dueDate =
                                      rowStr(cheque, ['due_date']);
                                  final dueColor = _dueColor(dueDate);
                                  final direction =
                                      rowStr(cheque, ['direction']);
                                  return ListTile(
                                    leading: Icon(
                                      direction == 'issued'
                                          ? Icons.outbox_outlined
                                          : Icons.inbox_outlined,
                                    ),
                                    title: Text(
                                      rowStr(
                                        cheque,
                                        ['party_name'],
                                        'طرف ${rowId(cheque, 'party_id') ?? ''}',
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${_statusLabel(status)} — الاستحقاق: ${dueDate.isEmpty ? '—' : dueDate}'
                                      '${rowStr(cheque, ['cheque_no', 'cheque_number']).isNotEmpty ? ' — شيك ${rowStr(cheque, ['cheque_no', 'cheque_number'])}' : ''}'
                                      '${rowStr(cheque, ['bank_name', 'bank']).isNotEmpty ? ' — ${rowStr(cheque, ['bank_name', 'bank'])}' : ''}',
                                      style: TextStyle(color: dueColor),
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        MoneyText(
                                          minor: rowInt(cheque, [
                                            'amount_minor',
                                            'amount',
                                          ]),
                                          currency: rowStr(
                                            cheque,
                                            ['currency'],
                                            _baseCurrency,
                                          ),
                                        ),
                                        if (_canManage &&
                                            (status == 'pending' ||
                                                status == 'cleared'))
                                          PopupMenuButton<String>(
                                            onSelected: (action) {
                                              if (action == 'clear') {
                                                _clearCheque(cheque);
                                              } else if (action ==
                                                  'bounce') {
                                                _bounceCheque(cheque);
                                              } else if (action ==
                                                  'return') {
                                                _returnCheque(cheque);
                                              }
                                            },
                                            itemBuilder: (context) => [
                                              if (status == 'pending')
                                                const PopupMenuItem(
                                                  value: 'clear',
                                                  child: Text(
                                                    'تحصيل / صرف',
                                                  ),
                                                ),
                                              if (status == 'pending')
                                                const PopupMenuItem(
                                                  value: 'return',
                                                  child: Text('إرجاع'),
                                                ),
                                              const PopupMenuItem(
                                                value: 'bounce',
                                                child: Text('مرتجع'),
                                              ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                    ),
                  ],
                ),
    );
  }
}
