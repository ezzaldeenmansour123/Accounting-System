import 'dart:async';

import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../core/money.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/search_picker.dart';
import '../widgets/sortable_table.dart';
import '../core/theme.dart';

/// Customers: list with balances, add form, detail with statement
/// and a payment recording form.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _customers = [];
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  bool _hasMore = true;
  String? _sortKey;
  bool _sortAscending = true;

  /// فرز محلي على الصفوف المحمّلة فقط (انظر تعليق SortableTable).
  List<Map<String, Object?>> get _sortedCustomers {
    if (_sortKey == null) {
      return _customers;
    }
    final sorted = [..._customers];
    int compare(Map<String, Object?> a, Map<String, Object?> b) {
      switch (_sortKey) {
        case 'name':
          return rowStr(a, ['name']).compareTo(rowStr(b, ['name']));
        case 'phone':
          return rowStr(a, ['phone']).compareTo(rowStr(b, ['phone']));
        case 'balance':
          return rowInt(a, ['balance_minor', 'balance']).compareTo(
            rowInt(b, ['balance_minor', 'balance']),
          );
        default:
          return 0;
      }
    }
    sorted.sort((a, b) => _sortAscending ? compare(a, b) : compare(b, a));
    return sorted;
  }

  void _onSort(String sortKey, bool ascending) {
    setState(() {
      _sortKey = sortKey;
      _sortAscending = ascending;
    });
  }

  List<SortableRow> _tableRows(BuildContext context) {
    return _sortedCustomers.map((row) {
      final balance = rowInt(row, ['balance_minor', 'balance']);
      return SortableRow(
        onTap: () => _openDetail(row),
        cells: [
          Text(rowStr(row, ['name']), overflow: TextOverflow.ellipsis),
          Text(rowStr(row, ['phone'], 'بدون هاتف'), overflow: TextOverflow.ellipsis),
          MoneyText(
            minor: balance,
            currency: _baseCurrency,
            style: TextStyle(
              color: balance > 0
                  ? AppColors.danger
                  : Theme.of(context).colorScheme.primary,
            ),
          ),
        ],
      );
    }).toList();
  }

  String _baseCurrency = 'SAR';

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _searchDebounce?.cancel();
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

  void _onSearchChanged(String text) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      setState(() {
        _query = text.trim();
      });
      _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // استعلام واحد يجلب الصفحة مع الأرصدة (balance_minor) — بلا
      // استعلام رصيد منفصل (4 استعلامات) لكل عميل.
      final customers =
          await widget.service.listCustomersWithBalances(
        limit: _pageSize,
        query: _query.isEmpty ? null : _query,
      );
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _customers = customers;
        _hasMore = customers.length == _pageSize;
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
      final page = await widget.service.listCustomersWithBalances(
        limit: _pageSize,
        offset: _customers.length,
        query: _query.isEmpty ? null : _query,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _customers = <Map<String, Object?>>[..._customers, ...page];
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

  Future<void> _showAddDialog() async {
    final nameController = TextEditingController();
    final phoneController = TextEditingController();
    final addressController = TextEditingController();
    var creditLimitMinor = 0;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('عميل جديد'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'الاسم',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                          ? 'أدخل الاسم'
                          : null,
                ),
                const SizedBox(height: AppSpacing.card),
                TextFormField(
                  controller: phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'الهاتف (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                TextFormField(
                  controller: addressController,
                  decoration: const InputDecoration(
                    labelText: 'العنوان (اختياري)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
                AmountField(
                  label: 'حد الائتمان',
                  onMinorChanged: (value) => creditLimitMinor = value,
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
    final phone = phoneController.text.trim();
    final address = addressController.text.trim();
    nameController.dispose();
    phoneController.dispose();
    addressController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.createCustomer(
        name: name,
        phone: phone.isEmpty ? null : phone,
        address: address.isEmpty ? null : address,
        creditLimitMinor: creditLimitMinor,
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

  Future<void> _openDetail(Map<String, Object?> customer) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => _CustomerDetailPage(
          service: widget.service,
          customer: customer,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('العملاء')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add),
        label: const Text('عميل جديد'),
      ),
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
              : _customers.isEmpty
                  ? const EmptyState(message: 'لا توجد بيانات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(AppSpacing.card),
                            child: TextField(
                              controller: _searchController,
                              decoration: const InputDecoration(
                                hintText: 'ابحث ببداية الاسم…',
                                prefixIcon: Icon(Icons.search),
                                border: OutlineInputBorder(),
                              ),
                              onChanged: _onSearchChanged,
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.card,
                              ),
                              child: SortableTable(
                                scrollController: _scrollController,
                                sortKey: _sortKey,
                                sortAscending: _sortAscending,
                                onSort: _onSort,
                                columns: const [
                                  SortableColumn(
                                    label: 'الاسم',
                                    sortKey: 'name',
                                  ),
                                  SortableColumn(
                                    label: 'الهاتف',
                                    sortKey: 'phone',
                                  ),
                                  SortableColumn(
                                    label: 'الرصيد',
                                    sortKey: 'balance',
                                    numeric: true,
                                  ),
                                ],
                                rows: _tableRows(context),
                              ),
                            ),
                          ),
                          if (_loadingMore)
                            const Padding(
                              padding: EdgeInsets.all(AppSpacing.page),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }
}

class _CustomerDetailPage extends StatefulWidget {
  const _CustomerDetailPage({required this.service, required this.customer});

  final AccountingService service;
  final Map<String, Object?> customer;

  @override
  State<_CustomerDetailPage> createState() => _CustomerDetailPageState();
}

class _CustomerDetailPageState extends State<_CustomerDetailPage> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _statement = [];
  int _balance = 0;
  String _baseCurrency = 'SAR';

  int get _customerId => rowId(widget.customer) ?? 0;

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
      final statement =
          await widget.service.customerStatement(_customerId);
      final balance =
          await widget.service.customerBalanceMinor(_customerId);
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _statement = statement;
        _balance = balance;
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

  Future<void> _showPaymentDialog() async {
    var amountMinor = 0;
    var currency = _baseCurrency;
    var rate = 1.0;
    var method = 'نقد';
    Map<String, Object?>? cashAccount;
    List<Map<String, Object?>> cashAccounts = [];
    try {
      cashAccounts = await widget.service.listCashAccounts();
    } catch (_) {
      cashAccounts = [];
    }
    if (!mounted) {
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تسجيل دفعة'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AmountField(
                  label: 'المبلغ',
                  onMinorChanged: (value) => amountMinor = value,
                  validator: (value) {
                    final parsed = double.tryParse(value ?? '');
                    if (parsed == null || parsed <= 0) {
                      return 'أدخل مبلغاً أكبر من صفر';
                    }
                    return null;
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
                  onChanged: (value) async {
                    if (value == null) {
                      return;
                    }
                    var newRate = 1.0;
                    if (value != _baseCurrency) {
                      final fetched = await widget.service
                          .getExchangeRate(value);
                      newRate = fetched;
                    }
                    setDialogState(() {
                      currency = value;
                      rate = newRate;
                    });
                  },
                ),
                const SizedBox(height: AppSpacing.card),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'طريقة الدفع',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'نقد', child: Text('نقد')),
                    DropdownMenuItem(
                      value: 'تحويل',
                      child: Text('تحويل'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => method = value);
                    }
                  },
                ),
                const SizedBox(height: AppSpacing.card),
                InkWell(
                  onTap: () async {
                    final picked = await SearchPicker.show(
                      context: context,
                      title: 'اختر حساب الصندوق',
                      searchHint: 'ابحث بالاسم…',
                      search: (query) async {
                        final q = query.trim();
                        if (q.isEmpty) {
                          return cashAccounts;
                        }
                        return cashAccounts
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
                        cashAccount =
                            rowId(picked) == null ? null : picked;
                      });
                    }
                  },
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'حساب الصندوق',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.search),
                    ),
                    child: Text(
                      cashAccount == null
                          ? 'بدون حساب محدد'
                          : rowStr(cashAccount!, ['name']),
                    ),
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
    if (saved != true) {
      return;
    }
    try {
      await widget.service.recordPayment(
        partyType: 'customer',
        partyId: _customerId,
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: rate,
        method: method,
        cashAccountId: rowId(cashAccount ?? <String, Object?>{}),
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
    final name = rowStr(widget.customer, ['name']);
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showPaymentDialog,
        icon: const Icon(Icons.payments_outlined),
        label: const Text('تسجيل دفعة'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.page),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.page),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'الهاتف: ${rowStr(widget.customer, ['phone'], 'بدون هاتف')}',
                              ),
                              Text(
                                'العنوان: ${rowStr(widget.customer, ['address'], 'بدون عنوان')}',
                              ),
                              Text(
                                'حد الائتمان: ${rowInt(widget.customer, ['credit_limit_minor', 'credit_limit'])}',
                              ),
                              const SizedBox(height: AppSpacing.gap),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'الرصيد المستحق',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  MoneyText(
                                    minor: _balance,
                                    currency: _baseCurrency,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.section),
                      Text(
                        'كشف الحساب',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.gap),
                      if (_statement.isEmpty)
                        const EmptyState(message: 'لا توجد بيانات بعد')
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _statement.length,
                          itemBuilder: (context, index) {
                            final row = _statement[index];
                            return ListTile(
                              title: Text(
                                rowStr(row, [
                                  'description',
                                  'type',
                                  'notes',
                                  'ref_type',
                                ], 'حركة'),
                              ),
                              subtitle: Text(
                                '${rowStr(row, ['date', 'created_at'])} — الرصيد: ${Money.format(rowInt(row, ['balance_base_minor']), _baseCurrency)}',
                              ),
                              trailing: MoneyText(
                                minor: rowInt(row, [
                                  'amount_base_minor',
                                  'amount_minor',
                                  'amount',
                                ]),
                                currency: rowStr(
                                  row,
                                  ['currency'],
                                  _baseCurrency,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
    );
  }
}
