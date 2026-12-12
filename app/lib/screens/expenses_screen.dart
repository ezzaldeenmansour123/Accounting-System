import 'dart:async';

import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../core/database.dart';
import '../core/permissions.dart';
import '../core/repositories.dart';
import '../core/theme.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/search_picker.dart';

/// شاشة المصروفات المستقلة — المرحلة 3.
///
/// القائمة عبر [CashRepository] (فلترة بنطاق التاريخ والفئة)،
/// والإضافة عبر [AccountingService.recordExpense].
/// زر الإضافة مخفي لمن لا يملك 'expenses.manage' (الخدمة تفرض
/// الصلاحية في المنطق أيضاً).
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const int _pageSize = 50;

  late final CashRepository _cashRepo;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _expenses = [];
  List<String> _categories = [];
  final ScrollController _scrollController = ScrollController();
  String _from = '';
  String _to = '';
  String? _category;
  bool _hasMore = true;
  String _baseCurrency = 'SAR';

  @override
  void initState() {
    super.initState();
    _cashRepo = CashRepository(widget.service);
    final now = DateTime.now();
    _from =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
    _to = todayIsoString();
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
      final expenses = await _cashRepo.listExpenses(
        limit: _pageSize,
        from: _from,
        to: _to,
        category: _category,
      );
      final categories = await _cashRepo.listExpenseCategories();
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _expenses = expenses;
        _categories = categories;
        _hasMore = expenses.length == _pageSize;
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
      final page = await _cashRepo.listExpenses(
        limit: _pageSize,
        offset: _expenses.length,
        from: _from,
        to: _to,
        category: _category,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _expenses = <Map<String, Object?>>[..._expenses, ...page];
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

  Future<void> _pickDate({required bool isFrom}) async {
    final initial = DateTime.tryParse(isFrom ? _from : _to) ??
        DateTime.now();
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

  Future<void> _showAddDialog() async {
    final categoryController = TextEditingController();
    String? selectedCategory;
    String? selectedAccountName;
    int? cashAccountId;
    var amountMinor = 0;
    final notesController = TextEditingController();
    var date = DateTime.now();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('مصروف جديد'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedCategory,
                    decoration: const InputDecoration(
                      labelText: 'الفئة (من الفئات الحالية)',
                      border: OutlineInputBorder(),
                    ),
                    items: _categories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text(c),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setDialogState(
                      () => selectedCategory = value,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.card),
                  TextFormField(
                    controller: categoryController,
                    decoration: const InputDecoration(
                      labelText: 'أو فئة جديدة (نص حر)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.card),
                  AmountField(
                    label: 'المبلغ',
                    onMinorChanged: (value) => amountMinor = value,
                  ),
                  const SizedBox(height: AppSpacing.card),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'التاريخ: ${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: date,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setDialogState(() => date = picked);
                          }
                        },
                        child: const Text('اختيار التاريخ'),
                      ),
                    ],
                  ),
                  const Text(
                    'يُسجَّل المصروف بتاريخ اليوم في النسخة الحالية '
                    '(الخدمة لا تقبل تاريخاً مخصصاً بعد).',
                    style: TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: AppSpacing.card),
                  InkWell(
                    onTap: () async {
                      final picked = await SearchPicker.show(
                        context: context,
                        title: 'حساب الصندوق',
                        searchHint: 'ابحث باسم الحساب…',
                        subtitleKeys: const ['currency'],
                        search: (query) async {
                          final accounts = await widget.service
                              .listCashAccounts();
                          if (query.trim().isEmpty) {
                            return accounts;
                          }
                          return accounts
                              .where(
                                (a) => rowStr(a, ['name']).contains(
                                  query.trim(),
                                ),
                              )
                              .toList();
                        },
                      );
                      if (picked != null) {
                        setDialogState(() {
                          cashAccountId = rowId(picked);
                          selectedAccountName = rowStr(picked, ['name']);
                        });
                      }
                    },
                    borderRadius:
                        BorderRadius.circular(AppSpacing.radius),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'حساب الصندوق',
                        border: OutlineInputBorder(),
                        suffixIcon: Icon(Icons.search),
                      ),
                      child: Text(
                        selectedAccountName ?? 'الحساب الافتراضي',
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.card),
                  TextFormField(
                    controller: notesController,
                    decoration: const InputDecoration(
                      labelText: 'ملاحظات (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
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
                final category = categoryController.text.trim().isNotEmpty
                    ? categoryController.text.trim()
                    : selectedCategory;
                if (category == null || category.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('اختر فئة أو اكتب فئة جديدة'),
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
    final category = categoryController.text.trim().isNotEmpty
        ? categoryController.text.trim()
        : selectedCategory;
    final notes = notesController.text.trim();
    categoryController.dispose();
    notesController.dispose();
    if (saved != true || category == null) {
      return;
    }
    try {
      await _cashRepo.recordExpense(
        category: category,
        amountMinor: amountMinor,
        currency: _baseCurrency,
        exchangeRate: 1,
        notes: notes.isEmpty ? null : notes,
        cashAccountId: cashAccountId,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تسجيل المصروف')),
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

  @override
  Widget build(BuildContext context) {
    final canManage = appSession.can('expenses.manage');
    return Scaffold(
      appBar: AppBar(title: const Text('المصروفات')),
      floatingActionButton: canManage
          ? FloatingActionButton.extended(
              onPressed: _showAddDialog,
              icon: const Icon(Icons.add),
              label: const Text('مصروف جديد'),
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
                      padding: const EdgeInsets.all(AppSpacing.card),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _pickDate(isFrom: true),
                                  icon: const Icon(
                                    Icons.calendar_today_outlined,
                                  ),
                                  label: Text('من: $_from'),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.gap),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _pickDate(isFrom: false),
                                  icon: const Icon(
                                    Icons.calendar_today_outlined,
                                  ),
                                  label: Text('إلى: $_to'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.card),
                          DropdownButtonFormField<String>(
                            initialValue: _category,
                            decoration: const InputDecoration(
                              labelText: 'الفئة',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem<String>(
                                value: null,
                                child: Text('كل الفئات'),
                              ),
                              ..._categories.map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(c),
                                ),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() {
                                _category = value;
                              });
                              _load();
                            },
                          ),
                        ],
                      ),
                    ),
                    if (_expenses.isEmpty)
                      const Expanded(
                        child: EmptyState(
                          message: 'لا توجد مصروفات في النطاق المختار',
                        ),
                      )
                    else
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            controller: _scrollController,
                            itemCount: _expenses.length +
                                (_loadingMore ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index >= _expenses.length) {
                                return const Padding(
                                  padding:
                                      EdgeInsets.all(AppSpacing.page),
                                  child: Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                );
                              }
                              final expense = _expenses[index];
                              return ListTile(
                                leading: const Icon(
                                  Icons.receipt_outlined,
                                ),
                                title: Text(
                                  rowStr(expense, ['category']),
                                ),
                                subtitle: Text(
                                  '${rowStr(expense, ['date'])}'
                                  '${rowStr(expense, ['cash_account_name']).isEmpty ? '' : ' — ${rowStr(expense, ['cash_account_name'])}'}'
                                  '${rowStr(expense, ['notes']).isEmpty ? '' : ' — ${rowStr(expense, ['notes'])}'}',
                                ),
                                trailing: MoneyText(
                                  minor: rowInt(expense, [
                                    'amount_minor',
                                    'amount',
                                  ]),
                                  currency: rowStr(
                                    expense,
                                    ['currency'],
                                    _baseCurrency,
                                  ),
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
