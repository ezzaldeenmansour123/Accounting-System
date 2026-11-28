import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../core/permissions.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/search_picker.dart';
import '../core/theme.dart';

/// Collections: invoices due today and overdue, per-invoice
/// collection, and per-customer outstanding + payment history.
class CollectionsScreen extends StatefulWidget {
  const CollectionsScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _due = [];
  String _baseCurrency = 'SAR';

  Map<String, Object?>? _searchedCustomer;
  List<Map<String, Object?>> _customerOutstanding = [];
  List<Map<String, Object?>> _customerPayments = [];
  bool _customerLoading = false;

  bool get _canCollect => appSession.can('collections.collect');

  static String _todayIso() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  List<Map<String, Object?>> get _overdue {
    final today = _todayIso();
    return _due
        .where(
          (row) => rowStr(row, ['due_date']).compareTo(today) < 0,
        )
        .toList();
  }

  List<Map<String, Object?>> get _dueToday {
    final today = _todayIso();
    return _due
        .where((row) => rowStr(row, ['due_date']) == today)
        .toList();
  }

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
      final due = await widget.service.collectionsDue(daysAhead: 0);
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _due = due;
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

  Future<void> _pickCustomer() async {
    final picked = await SearchPicker.show(
      context: context,
      title: 'اختر العميل',
      searchHint: 'ابحث ببداية الاسم…',
      search: (query) =>
          widget.service.listCustomers(limit: 30, query: query),
    );
    if (picked == null || !mounted) {
      return;
    }
    final customerId = rowId(picked);
    if (customerId == null) {
      return;
    }
    setState(() {
      _searchedCustomer = picked;
      _customerLoading = true;
      _customerOutstanding = [];
      _customerPayments = [];
    });
    try {
      final outstanding = await widget.service.outstandingInvoices(
        partyType: 'customer',
        partyId: customerId,
      );
      final payments = await widget.service.listPartyPayments(
        'customer',
        customerId,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _customerOutstanding = outstanding;
        _customerPayments = payments;
        _customerLoading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _customerLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _showCollectDialog(Map<String, Object?> row) async {
    final customerId = rowId(row, 'party_id');
    final invoiceId = rowId(row, 'invoice_id');
    if (customerId == null) {
      return;
    }
    final outstanding = rowInt(row, [
      'outstanding_base_minor',
      'outstanding_minor',
      'outstanding',
    ]);
    var amountMinor = outstanding;
    var method = 'نقد';
    var currency = _baseCurrency;
    var rate = 1.0;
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
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('تحصيل من ${rowStr(row, ['party_name'])}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AmountField(
                  label: 'المبلغ',
                  initialMinor: amountMinor,
                  onMinorChanged: (value) => amountMinor = value,
                ),
                const SizedBox(height: AppSpacing.card),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'طريقة التحصيل',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'نقد', child: Text('نقد')),
                    DropdownMenuItem(value: 'شيك', child: Text('شيك')),
                    DropdownMenuItem(value: 'تحويل', child: Text('تحويل')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => method = value);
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
                        account = rowId(picked) == null ? null : picked;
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
      await widget.service.recordCollection(
        customerId: customerId,
        amountMinor: amountMinor,
        currency: currency,
        exchangeRate: rate,
        refInvoiceId: invoiceId,
        cashAccountId: rowId(account ?? <String, Object?>{}),
        method: method,
      );
      await _load();
      if (_searchedCustomer != null &&
          rowId(_searchedCustomer!) == customerId) {
        await _refreshSearchedCustomer(customerId);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _refreshSearchedCustomer(int customerId) async {
    try {
      final outstanding = await widget.service.outstandingInvoices(
        partyType: 'customer',
        partyId: customerId,
      );
      final payments = await widget.service.listPartyPayments(
        'customer',
        customerId,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _customerOutstanding = outstanding;
        _customerPayments = payments;
      });
    } catch (_) {
      // Keep the previous view; the main list already reloaded.
    }
  }

  Widget _buildRow(Map<String, Object?> row) {
    final dueDate = rowStr(row, ['due_date']);
    final overdue = dueDate.isNotEmpty && dueDate.compareTo(_todayIso()) < 0;
    return Card(
      child: ListTile(
        leading: Icon(
          Icons.payments_outlined,
          color: overdue ? AppColors.danger : AppColors.gold,
        ),
        title: Text(rowStr(row, ['party_name'], 'عميل')),
        subtitle: Text(
          'فاتورة #${rowId(row, 'invoice_id') ?? ''} — ${rowStr(row, ['date'])} — الاستحقاق: ${dueDate.isEmpty ? '—' : dueDate}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyText(
              minor: rowInt(row, [
                'outstanding_base_minor',
                'outstanding_minor',
                'outstanding',
              ]),
              currency: _baseCurrency,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (_canCollect)
              TextButton(
                onPressed: () => _showCollectDialog(row),
                child: const Text('تحصيل'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        '$title ($count)',
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التحصيل')),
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
                      _sectionTitle('مستحق اليوم', _dueToday.length),
                      if (_dueToday.isEmpty)
                        const EmptyState(
                          message: 'لا توجد فواتير مستحقة اليوم',
                          icon: Icons.event_available_outlined,
                        )
                      else
                        ..._dueToday.map(_buildRow),
                      _sectionTitle('متأخر', _overdue.length),
                      if (_overdue.isEmpty)
                        const EmptyState(
                          message: 'لا توجد فواتير متأخرة',
                          icon: Icons.check_circle_outlined,
                        )
                      else
                        ..._overdue.map(_buildRow),
                      const SizedBox(height: AppSpacing.page),
                      Row(
                        children: [
                          Text(
                            'كشف عميل',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _pickCustomer,
                            icon: const Icon(Icons.search),
                            label: const Text('بحث عن عميل'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.gap),
                      if (_searchedCustomer != null) ...[
                        Text(
                          'العميل: ${rowStr(_searchedCustomer!, ['name'])}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: AppSpacing.gap),
                        if (_customerLoading)
                          const Center(child: CircularProgressIndicator())
                        else ...[
                          Text(
                            'الفواتير المستحقة (${_customerOutstanding.length})',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          if (_customerOutstanding.isEmpty)
                            const EmptyState(
                              message: 'لا توجد فواتير مستحقة لهذا العميل',
                            )
                          else
                            ..._customerOutstanding.map(_buildRow),
                          const SizedBox(height: AppSpacing.card),
                          Text(
                            'سجل الدفعات (${_customerPayments.length})',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          if (_customerPayments.isEmpty)
                            const EmptyState(
                              message: 'لا توجد دفعات مسجلة',
                            )
                          else
                            ..._customerPayments.map(
                              (payment) => ListTile(
                                leading: const Icon(
                                  Icons.receipt_outlined,
                                ),
                                title: Text(
                                  rowStr(
                                    payment,
                                    ['method', 'type'],
                                    'دفعة',
                                  ),
                                ),
                                subtitle: Text(
                                  rowStr(payment, ['date', 'created_at']),
                                ),
                                trailing: MoneyText(
                                  minor: rowInt(payment, [
                                    'amount_minor',
                                    'amount',
                                  ]),
                                  currency: rowStr(
                                    payment,
                                    ['currency'],
                                    _baseCurrency,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ],
                  ),
                ),
    );
  }
}
