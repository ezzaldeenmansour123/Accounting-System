import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../core/money.dart';
import '../core/permissions.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/search_picker.dart';
import '../core/theme.dart';

/// Cash and bank accounts: list with balances, add account,
/// transfer between accounts, expense recording, and per-account
/// statement with running balance.
class CashScreen extends StatefulWidget {
  const CashScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _accounts = [];
  String _baseCurrency = 'SAR';

  bool get _canManage => appSession.can('cash.manage');
  bool get _canTransfer => appSession.can('cash.transfer');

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
      final accounts = await widget.service.listCashAccounts();
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _accounts = accounts;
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

  /// Picks a cash account via search (never a full-list dropdown).
  /// Returns null when cancelled; a row with id == null means "none".
  Future<Map<String, Object?>?> _pickAccount({
    String title = 'اختر الحساب',
    String? allowNoneLabel,
  }) {
    return SearchPicker.show(
      context: context,
      title: title,
      searchHint: 'ابحث بالاسم…',
      search: (query) async {
        final q = query.trim();
        if (q.isEmpty) {
          return _accounts;
        }
        return _accounts
            .where((a) => rowStr(a, ['name']).startsWith(q))
            .toList();
      },
      subtitleKeys: const ['type', 'currency'],
      allowNoneLabel: allowNoneLabel,
    );
  }

  Future<void> _showAddDialog() async {
    final nameController = TextEditingController();
    var type = 'cash';
    var currency = _baseCurrency;
    var openingMinor = 0;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إضافة حساب'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الحساب',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                          ? 'أدخل الاسم'
                          : null,
                ),
                const SizedBox(height: AppSpacing.card),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(
                    labelText: 'النوع',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'cash',
                      child: Text('صندوق (نقد)'),
                    ),
                    DropdownMenuItem(
                      value: 'bank',
                      child: Text('حساب بنكي'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      type = value;
                    }
                  },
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
                  onChanged: (value) {
                    if (value != null) {
                      currency = value;
                    }
                  },
                ),
                const SizedBox(height: AppSpacing.card),
                AmountField(
                  label: 'الرصيد الافتتاحي',
                  onMinorChanged: (value) => openingMinor = value,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(context).pop(true);
              }
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.createCashAccount(
        name: name,
        type: type,
        currency: currency,
        openingBalanceMinor: openingMinor,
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

  Future<void> _showTransferDialog() async {
    if (_accounts.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يلزم حسابان على الأقل للتحويل')),
      );
      return;
    }
    Map<String, Object?>? from = _accounts.first;
    Map<String, Object?>? to = _accounts[1];
    var amountMinor = 0;
    var currency = _baseCurrency;
    var rate = 1.0;
    final notesController = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تحويل بين الحسابات'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () async {
                    final picked = await _pickAccount(title: 'من الحساب');
                    if (picked != null) {
                      setDialogState(() => from = picked);
                    }
                  },
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'من الحساب',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.search),
                    ),
                    child: Text(
                      from == null ? 'اختر الحساب' : rowStr(from!, ['name']),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                InkWell(
                  onTap: () async {
                    final picked = await _pickAccount(title: 'إلى الحساب');
                    if (picked != null) {
                      setDialogState(() => to = picked);
                    }
                  },
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'إلى الحساب',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.search),
                    ),
                    child: Text(
                      to == null ? 'اختر الحساب' : rowStr(to!, ['name']),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                AmountField(
                  label: 'المبلغ',
                  onMinorChanged: (value) => amountMinor = value,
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
                final fromId = rowId(from ?? <String, Object?>{});
                final toId = rowId(to ?? <String, Object?>{});
                if (fromId == null || toId == null) {
                  return;
                }
                if (fromId == toId) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('حساب المصدر والوجهة يجب أن يكونا مختلفين'),
                    ),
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
                Navigator.of(context).pop(true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final notes = notesController.text.trim();
    notesController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.transferCash(
        fromAccountId: rowId(from!)!,
        toAccountId: rowId(to!)!,
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: rate,
        notes: notes.isEmpty ? null : notes,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        final message = e is StateError &&
                e.message.contains('insufficient cash')
            ? 'رصيد حساب المصدر غير كافٍ'
            : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    }
  }

  Future<void> _showExpenseDialog() async {
    final categoryController = TextEditingController();
    final notesController = TextEditingController();
    var amountMinor = 0;
    var currency = _baseCurrency;
    var rate = 1.0;
    Map<String, Object?>? account =
        _accounts.isEmpty ? null : _accounts.first;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تسجيل مصروف'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: categoryController,
                    decoration: const InputDecoration(
                      labelText: 'فئة المصروف (إيجار، كهرباء، نقل…)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        value == null || value.trim().isEmpty
                            ? 'أدخل الفئة'
                            : null,
                  ),
                  const SizedBox(height: AppSpacing.card),
                  AmountField(
                    label: 'المبلغ',
                    onMinorChanged: (value) => amountMinor = value,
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
                  InkWell(
                    onTap: () async {
                      final picked = await _pickAccount(
                        title: 'حساب الصرف',
                        allowNoneLabel: 'بدون حساب محدد',
                      );
                      if (picked != null) {
                        setDialogState(() {
                          account = rowId(picked) == null ? null : picked;
                        });
                      }
                    },
                    borderRadius: BorderRadius.circular(4),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'من الحساب',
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
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) {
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
                Navigator.of(context).pop(true);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    final category = categoryController.text.trim();
    final notes = notesController.text.trim();
    categoryController.dispose();
    notesController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.recordExpense(
        category: category,
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: rate,
        notes: notes.isEmpty ? null : notes,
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

  Future<void> _openStatement(Map<String, Object?> account) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _CashStatementPage(
          service: widget.service,
          account: account,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الصندوق')),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _showAddDialog,
              icon: const Icon(Icons.add),
              label: const Text('إضافة حساب'),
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
              : _accounts.isEmpty
                  ? const EmptyState(message: 'لا توجد حسابات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.all(AppSpacing.page),
                        children: [
                          Row(
                            children: [
                              if (_canTransfer)
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _showTransferDialog,
                                    icon: const Icon(Icons.swap_horiz),
                                    label: const Text('تحويل بين الحسابات'),
                                  ),
                                ),
                              if (_canTransfer && _canManage)
                                const SizedBox(width: AppSpacing.gap),
                              if (_canManage)
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _showExpenseDialog,
                                    icon: const Icon(Icons.receipt_outlined),
                                    label: const Text('تسجيل مصروف'),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.card),
                          ..._accounts.map((account) {
                            final balance = rowInt(account, [
                              'balance_base_minor',
                              'balance_minor',
                              'balance',
                            ]);
                            final type = rowStr(account, ['type']);
                            return Card(
                              child: ListTile(
                                leading: Icon(
                                  type == 'bank'
                                      ? Icons.account_balance_outlined
                                      : Icons.account_balance_wallet_outlined,
                                ),
                                title: Text(rowStr(account, ['name'])),
                                subtitle: Text(
                                  '${type == 'bank' ? 'حساب بنكي' : 'صندوق'} — ${rowStr(account, ['currency'], _baseCurrency)}'
                                  '${rowBool(account, ['is_default']) ? ' — افتراضي' : ''}',
                                ),
                                trailing: MoneyText(
                                  minor: balance,
                                  currency: _baseCurrency,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                onTap: () => _openStatement(account),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
    );
  }
}

class _CashStatementPage extends StatefulWidget {
  const _CashStatementPage({required this.service, required this.account});

  final AccountingService service;
  final Map<String, Object?> account;

  @override
  State<_CashStatementPage> createState() => _CashStatementPageState();
}

class _CashStatementPageState extends State<_CashStatementPage> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _rows = [];
  final ScrollController _scrollController = ScrollController();
  bool _hasMore = true;
  String _baseCurrency = 'SAR';

  int get _accountId => rowId(widget.account) ?? 0;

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
      final rows = await widget.service.cashAccountStatement(
        _accountId,
        limit: _pageSize,
      );
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _rows = rows;
        _hasMore = rows.length == _pageSize;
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

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) {
      return;
    }
    setState(() {
      _loadingMore = true;
    });
    try {
      final page = await widget.service.cashAccountStatement(
        _accountId,
        limit: _pageSize,
        offset: _rows.length,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _rows = <Map<String, Object?>>[..._rows, ...page];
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('كشف ${rowStr(widget.account, ['name'])}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : _rows.isEmpty
                  ? const EmptyState(message: 'لا توجد حركات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        controller: _scrollController,
                        itemCount: _rows.length + (_loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _rows.length) {
                            return const Padding(
                              padding: EdgeInsets.all(AppSpacing.page),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final row = _rows[index];
                          final direction =
                              rowStr(row, ['direction']);
                          final isIn = direction == 'in';
                          return ListTile(
                            leading: Icon(
                              isIn
                                  ? Icons.arrow_downward
                                  : Icons.arrow_upward,
                              color: isIn ? AppColors.success : AppColors.danger,
                            ),
                            title: Text(
                              rowStr(row, [
                                'notes',
                                'type',
                                'ref_type',
                              ], 'حركة'),
                            ),
                            subtitle: Text(
                              '${rowStr(row, ['date', 'created_at'])} — الرصيد بعد الحركة: ${Money.format(rowInt(row, ['balance_after_base_minor']), _baseCurrency)}',
                            ),
                            trailing: MoneyText(
                              minor: rowInt(row, [
                                'amount_minor',
                                'amount',
                              ]),
                              currency: rowStr(
                                row,
                                ['currency'],
                                _baseCurrency,
                              ),
                              style: TextStyle(
                                color: isIn ? AppColors.success : AppColors.danger,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
