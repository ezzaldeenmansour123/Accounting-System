import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/accounting_service.dart';
import '../core/money.dart';
import 'amount_field.dart';
import 'data_helpers.dart';
import 'empty_state.dart';
import 'money_text.dart';
import 'search_picker.dart';
import '../core/theme.dart';

/// Data collected by [InvoiceForm] and handed to the caller, which
/// performs the real service call and returns its [InvoiceResult].
class InvoiceFormData {
  const InvoiceFormData({
    required this.partyId,
    required this.warehouseId,
    required this.currency,
    required this.exchangeRate,
    required this.lines,
    required this.discountMinor,
    required this.paidMinor,
    required this.transportCostMinor,
    this.notes,
    this.batchExpiryDate,
    this.dueDate,
    this.cashAccountId,
  });

  final int? partyId;
  final int warehouseId;
  final String currency;
  final double exchangeRate;
  final List<InvoiceLineInput> lines;
  final int discountMinor;
  final int paidMinor;
  final int transportCostMinor;
  final String? notes;
  final String? batchExpiryDate;

  /// تاريخ استحقاق الفاتورة الآجلة (yyyy-MM-dd) أو null للنقدية.
  final String? dueDate;

  /// حساب الصندوق/البنك الذي قُبض فيه المبلغ المدفوع، أو null.
  final int? cashAccountId;
}

class _LineDraft {
  _LineDraft({
    required this.itemId,
    required this.itemName,
    required this.units,
  });

  final int itemId;

  /// اسم الصنف للعرض (لا يُعاد تحميل كل الأصناف لمعرفته).
  String itemName;
  final List<Map<String, Object?>> units;
  final TextEditingController priceController = TextEditingController();
  String? unit;
  double qty = 1;
  int unitPriceMinor = 0;

  int get lineTotalMinor => (qty * unitPriceMinor).round();

  void setPrice(int minor) {
    unitPriceMinor = minor;
    final value = minor / 100;
    priceController.text = value.truncateToDouble() == value
        ? value.toInt().toString()
        : value.toString();
  }

  void dispose() {
    priceController.dispose();
  }
}

/// One shared invoice form for sales and purchases.
///
/// [isPurchase] switches the party label (supplier instead of customer),
/// the default line price (buy price instead of sell price) and shows the
/// optional batch expiry date field. The caller supplies [onSubmit], which
/// must call the matching service method and return its [InvoiceResult];
/// this form handles the saving state, the insufficient-stock and
/// cash-customer errors, the credit-limit warning dialog and popping.
class InvoiceForm extends StatefulWidget {
  const InvoiceForm({
    super.key,
    required this.service,
    required this.isPurchase,
    required this.onSubmit,
  });

  final AccountingService service;
  final bool isPurchase;
  final Future<InvoiceResult> Function(InvoiceFormData data) onSubmit;

  @override
  State<InvoiceForm> createState() => _InvoiceFormState();
}

class _InvoiceFormState extends State<InvoiceForm> {
  final _formKey = GlobalKey<FormState>();
  final _notesController = TextEditingController();
  final _rateController = TextEditingController(text: '1');

  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  List<Map<String, Object?>> _warehouses = [];
  String _baseCurrency = 'SAR';

  int? _partyId;
  String _partyName = '';
  int? _warehouseId;
  String _currency = 'SAR';
  double _rate = 1;
  final List<_LineDraft> _lines = [];
  int _discountMinor = 0;
  double _taxRate = 0;
  int _paidMinor = 0;
  int _transportMinor = 0;
  String? _batchExpiryDate;
  String? _dueDate;
  int? _cashAccountId;
  String _cashAccountName = '';
  List<Map<String, Object?>> _cashAccounts = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notesController.dispose();
    _rateController.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      // لا يُحمَّل هنا لا كل الأطراف ولا كل الأصناف: كلاهما يُختار
      // عبر منتقي بحث (صفحة 30 كحد أقصى لكل استعلام) حتى مع آلاف
      // السجلات. المستودعات قليلة بطبيعتها فتُحمَّل كاملة.
      final warehouses = await widget.service.listWarehouses();
      final base = await widget.service.getBaseCurrency();
      double taxRate = 0;
      try {
        taxRate = await widget.service.getTaxRate();
      } catch (_) {
        taxRate = 0;
      }
      final baseCurrency = base.toString();
      final rate = await _rateFor(_currency, baseCurrency);
      List<Map<String, Object?>> cashAccounts = [];
      try {
        cashAccounts = await widget.service.listCashAccounts();
      } catch (_) {
        cashAccounts = [];
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _warehouses = warehouses;
        _taxRate = taxRate;
        _baseCurrency = baseCurrency;
        _currency = baseCurrency;
        _rate = rate;
        _rateController.text = _formatRate(rate);
        _warehouseId =
            warehouses.isEmpty ? null : rowId(warehouses.first);
        _cashAccounts = cashAccounts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  Future<double> _rateFor(String currency, String baseCurrency) async {
    if (currency == baseCurrency) {
      return 1;
    }
    return widget.service.getExchangeRate(currency);
  }

  static String _formatRate(double rate) {
    if (rate.truncateToDouble() == rate) {
      return rate.toInt().toString();
    }
    return rate.toString();
  }

  Future<void> _onCurrencyChanged(String? currency) async {
    if (currency == null) {
      return;
    }
    final rate = await _rateFor(currency, _baseCurrency);
    if (!mounted) {
      return;
    }
    setState(() {
      _currency = currency;
      _rate = rate;
      _rateController.text = _formatRate(rate);
    });
  }

  Future<void> _addWarehouse() async {
    final nameController = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مستودع جديد'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            labelText: 'اسم المستودع',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(nameController.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || name.isEmpty) {
      return;
    }
    try {
      await widget.service.createWarehouse(name);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  /// اختيار الطرف (عميل/مورّد) عبر منتقي بحث — لا قائمة منسدلة كاملة.
  Future<void> _pickParty() async {
    final picked = await SearchPicker.show(
      context: context,
      title: widget.isPurchase ? 'اختر المورد' : 'اختر العميل',
      searchHint: 'ابحث ببداية الاسم…',
      search: (query) => widget.isPurchase
          ? widget.service.listSuppliers(limit: 30, query: query)
          : widget.service.listCustomers(limit: 30, query: query),
      allowNoneLabel:
          widget.isPurchase ? 'بدون مورد' : 'نقدي (بدون عميل)',
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _partyId = rowId(picked);
      _partyName = rowStr(picked, ['name']);
    });
  }

  Future<void> _addLine() async {
    final picked = await SearchPicker.show(
      context: context,
      title: 'اختر الصنف',
      searchHint: 'ابحث ببداية الاسم أو الباركود…',
      search: (query) =>
          widget.service.listItems(limit: 30, query: query),
    );
    if (picked == null || !mounted) {
      return;
    }
    final itemId = rowId(picked);
    if (itemId == null) {
      return;
    }
    try {
      final units = await widget.service.listItemUnits(itemId);
      if (!mounted) {
        return;
      }
      final draft = _LineDraft(
        itemId: itemId,
        itemName: rowStr(picked, ['name']),
        units: units,
      );
      if (units.isNotEmpty) {
        draft.unit = rowStr(units.first, ['unit', 'name']);
        draft.setPrice(
          rowInt(
            units.first,
            widget.isPurchase
                ? ['buy_price_minor', 'buy_price']
                : ['sell_price_minor', 'sell_price'],
          ),
        );
      }
      setState(() {
        _lines.add(draft);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _onLineItemChanged(
    _LineDraft draft,
    int? itemId,
    String itemName,
  ) async {
    if (itemId == null) {
      return;
    }
    try {
      final units = await widget.service.listItemUnits(itemId);
      if (!mounted) {
        return;
      }
      setState(() {
        final index = _lines.indexOf(draft);
        final replacement = _LineDraft(
          itemId: itemId,
          itemName: itemName,
          units: units,
        )..qty = draft.qty;
        if (units.isNotEmpty) {
          replacement.unit = rowStr(units.first, ['unit', 'name']);
          replacement.setPrice(
            rowInt(
              units.first,
              widget.isPurchase
                  ? ['buy_price_minor', 'buy_price']
                  : ['sell_price_minor', 'sell_price'],
            ),
          );
        }
        _lines[index].dispose();
        _lines[index] = replacement;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  /// فتح منتقي الأصناف لتغيير صنف سطر موجود.
  Future<void> _pickLineItem(_LineDraft draft) async {
    final picked = await SearchPicker.show(
      context: context,
      title: 'اختر الصنف',
      searchHint: 'ابحث ببداية الاسم أو الباركود…',
      search: (query) =>
          widget.service.listItems(limit: 30, query: query),
    );
    if (picked == null || !mounted) {
      return;
    }
    await _onLineItemChanged(
      draft,
      rowId(picked),
      rowStr(picked, ['name']),
    );
  }

  void _onLineUnitChanged(_LineDraft draft, String? unit) {
    if (unit == null) {
      return;
    }
    final match = draft.units.firstWhere(
      (row) => rowStr(row, ['unit', 'name']) == unit,
      orElse: () => <String, Object?>{},
    );
    setState(() {
      draft.unit = unit;
      if (match.isNotEmpty) {
        draft.setPrice(
          rowInt(
            match,
            widget.isPurchase
                ? ['buy_price_minor', 'buy_price']
                : ['sell_price_minor', 'sell_price'],
          ),
        );
      }
    });
  }

  int get _linesTotalMinor =>
      _lines.fold(0, (sum, line) => sum + line.lineTotalMinor);

  int get _grandTotalMinor =>
      _linesTotalMinor - _discountMinor + _transportMinor;

  /// مبلغ الضريبة التقديري للعرض فقط — الخدمة هي التي تحسب
  /// الضريبة الفعلية عند إنشاء الفاتورة؛ هذا السطر لا يغيّر المنطق.
  int get _taxMinor =>
      ((_linesTotalMinor - _discountMinor) * _taxRate / 100).round();

  Future<void> _pickDueDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null) {
      return;
    }
    setState(() {
      _dueDate =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    });
  }

  /// اختيار حساب الصندوق/البنك للمبلغ المدفوع — عبر منتقي بحث.
  Future<void> _pickCashAccount() async {
    final picked = await SearchPicker.show(
      context: context,
      title: 'اختر حساب الصندوق',
      searchHint: 'ابحث بالاسم…',
      search: (query) async {
        final q = query.trim();
        if (q.isEmpty) {
          return _cashAccounts;
        }
        return _cashAccounts
            .where((a) => rowStr(a, ['name']).startsWith(q))
            .toList();
      },
      subtitleKeys: const ['type', 'currency'],
      allowNoneLabel: 'بدون حساب محدد',
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      _cashAccountId = rowId(picked);
      _cashAccountName = rowStr(picked, ['name']);
    });
  }

  Future<void> _pickExpiryDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: DateTime(now.year + 10),
    );
    if (picked == null) {
      return;
    }
    setState(() {
      _batchExpiryDate =
          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _save() async {
    if (_warehouseId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('اختر المستودع أولاً')),
      );
      return;
    }
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف سطراً واحداً على الأقل')),
      );
      return;
    }
    for (final line in _lines) {
      if (line.unit == null || line.unit!.isEmpty || line.qty <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أكمل بيانات كل سطر: الوحدة والكمية')),
        );
        return;
      }
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_partyId == null && _paidMinor != _grandTotalMinor) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('الفاتورة النقدية يجب أن تُدفع كاملاً'),
        ),
      );
      return;
    }
    final data = InvoiceFormData(
      partyId: _partyId,
      warehouseId: _warehouseId!,
      currency: _currency,
      exchangeRate: _rate,
      lines: _lines
          .map(
            (line) => InvoiceLineInput(
              itemId: line.itemId,
              unit: line.unit!,
              qty: line.qty,
              unitPriceMinor: line.unitPriceMinor,
            ),
          )
          .toList(),
      discountMinor: _discountMinor,
      paidMinor: _paidMinor,
      transportCostMinor: _transportMinor,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
      batchExpiryDate: _batchExpiryDate,
      dueDate: _dueDate,
      cashAccountId: _cashAccountId,
    );
    setState(() {
      _saving = true;
    });
    try {
      final result = await widget.onSubmit(data);
      if (!mounted) {
        return;
      }
      if (result.creditLimitExceeded) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('تنبيه: تجاوز حد الائتمان'),
            content: const Text(
              'تم حفظ الفاتورة، لكن إجمالي رصيد العميل تجاوز حد الائتمان المحدد له.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('حسناً'),
              ),
            ],
          ),
        );
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
      });
      final message = e is StateError &&
              e.message.contains('insufficient stock')
          ? 'المخزون غير كافٍ'
          : e.toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.isPurchase ? 'فاتورة شراء جديدة' : 'فاتورة بيع جديدة'),
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_loadError!),
              const SizedBox(height: AppSpacing.card),
              FilledButton(
                onPressed: _load,
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    if (_warehouses.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.isPurchase ? 'فاتورة شراء جديدة' : 'فاتورة بيع جديدة'),
        ),
        body: EmptyState(
          message: 'لا يوجد مستودع بعد — أضف مستودعاً أولاً لإنشاء فاتورة',
          icon: Icons.warehouse_outlined,
          action: FilledButton(
            onPressed: _addWarehouse,
            child: const Text('إضافة مستودع'),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isPurchase ? 'فاتورة شراء جديدة' : 'فاتورة بيع جديدة'),
      ),
      body: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.keyS, control: true):
              _SaveIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _SaveIntent: CallbackAction<_SaveIntent>(
              onInvoke: (intent) {
                if (!_saving) {
                  _save();
                }
                return null;
              },
            ),
          },
          child: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.page),
          children: [
            InkWell(
              onTap: _pickParty,
              borderRadius: BorderRadius.circular(4),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: widget.isPurchase ? 'المورد' : 'العميل',
                  border: const OutlineInputBorder(),
                  suffixIcon: const Icon(Icons.search),
                ),
                child: Text(
                  _partyId == null
                      ? (widget.isPurchase
                          ? 'بدون مورد'
                          : 'نقدي (بدون عميل)')
                      : _partyName,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.card),
            DropdownButtonFormField<int>(
              initialValue: _warehouseId,
              decoration: const InputDecoration(
                labelText: 'المستودع',
                border: OutlineInputBorder(),
              ),
              items: _warehouses.map((warehouse) {
                return DropdownMenuItem<int>(
                  value: rowId(warehouse),
                  child: Text(rowStr(warehouse, ['name'])),
                );
              }).toList(),
              onChanged: (value) => setState(() => _warehouseId = value),
            ),
            const SizedBox(height: AppSpacing.card),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _currency,
                    decoration: const InputDecoration(
                      labelText: 'العملة',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'SAR', child: Text('ريال سعودي (SAR)')),
                      DropdownMenuItem(value: 'YER', child: Text('ريال يمني (YER)')),
                      DropdownMenuItem(value: 'USD', child: Text('دولار (USD)')),
                    ],
                    onChanged: _onCurrencyChanged,
                  ),
                ),
                const SizedBox(width: AppSpacing.card),
                Expanded(
                  child: TextFormField(
                    controller: _rateController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'سعر الصرف',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (text) {
                      _rate = double.tryParse(text.trim()) ?? 1;
                    },
                  ),
                ),
              ],
            ),
            if (widget.isPurchase) ...[
              const SizedBox(height: AppSpacing.card),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _batchExpiryDate == null
                          ? 'تاريخ انتهاء الدفعة: بدون تاريخ'
                          : 'تاريخ انتهاء الدفعة: $_batchExpiryDate',
                    ),
                  ),
                  TextButton(
                    onPressed: _pickExpiryDate,
                    child: const Text('اختيار التاريخ'),
                  ),
                  if (_batchExpiryDate != null)
                    TextButton(
                      onPressed: () =>
                          setState(() => _batchExpiryDate = null),
                      child: const Text('إلغاء'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Text(
                  'السطور',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _addLine,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة سطر'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.gap),
            if (_lines.isEmpty)
              const EmptyState(
                message: 'لا توجد سطور بعد',
                icon: Icons.receipt_long_outlined,
              )
            else
              ..._lines.map(_buildLineCard),
            const SizedBox(height: 20),
            AmountField(
              label: 'الخصم',
              onMinorChanged: (value) =>
                  setState(() => _discountMinor = value),
            ),
            const SizedBox(height: AppSpacing.card),
            AmountField(
              label: 'المبلغ المدفوع',
              onMinorChanged: (value) => setState(() => _paidMinor = value),
            ),
            if (_paidMinor > 0) ...[
              const SizedBox(height: AppSpacing.card),
              InkWell(
                onTap: _pickCashAccount,
                borderRadius: BorderRadius.circular(4),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'حساب الصندوق للمبلغ المدفوع',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.search),
                  ),
                  child: Text(
                    _cashAccountId == null
                        ? 'بدون حساب محدد'
                        : _cashAccountName,
                  ),
                ),
              ),
            ],
            if (_partyId != null) ...[
              const SizedBox(height: AppSpacing.card),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _dueDate == null
                          ? 'تاريخ الاستحقاق: بدون تاريخ'
                          : 'تاريخ الاستحقاق: $_dueDate',
                    ),
                  ),
                  TextButton(
                    onPressed: _pickDueDate,
                    child: const Text('اختيار التاريخ'),
                  ),
                  if (_dueDate != null)
                    TextButton(
                      onPressed: () => setState(() => _dueDate = null),
                      child: const Text('إلغاء'),
                    ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.card),
            AmountField(
              label: 'تكلفة النقل',
              onMinorChanged: (value) =>
                  setState(() => _transportMinor = value),
            ),
            const SizedBox(height: AppSpacing.card),
            TextFormField(
              controller: _notesController,
              decoration: const InputDecoration(
                labelText: 'ملاحظات (اختياري)',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.page),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('مجموع السطور'),
                        MoneyText(
                          minor: _linesTotalMinor,
                          currency: _currency,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.gap),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('الضريبة (${_taxRate.toString()}%)'),
                        MoneyText(
                          minor: _taxMinor,
                          currency: _currency,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.gap),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'الإجمالي',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        MoneyText(
                          minor: _grandTotalMinor,
                          currency: _currency,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.gap),
            const Text(
              'Ctrl+S للحفظ — Tab للتنقل بين الحقول',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: AppSpacing.page),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('حفظ الفاتورة'),
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }

  Widget _buildLineCard(_LineDraft line) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.card),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _pickLineItem(line),
                    borderRadius: BorderRadius.circular(4),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'الصنف',
                        border: OutlineInputBorder(),
                        suffixIcon: Icon(Icons.search),
                      ),
                      child: Text(line.itemName),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() {
                    _lines.remove(line);
                    line.dispose();
                  }),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'حذف السطر',
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.gap),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: line.unit,
                    decoration: const InputDecoration(
                      labelText: 'الوحدة',
                      border: OutlineInputBorder(),
                    ),
                    items: line.units
                        .map((unitRow) =>
                            rowStr(unitRow, ['unit', 'name']))
                        .where((unit) => unit.isNotEmpty)
                        .map(
                          (unit) => DropdownMenuItem(
                            value: unit,
                            child: Text(unit),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => _onLineUnitChanged(line, value),
                  ),
                ),
                const SizedBox(width: AppSpacing.gap),
                Expanded(
                  child: TextFormField(
                    initialValue: '1',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'الكمية',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (text) {
                      setState(() {
                        line.qty = double.tryParse(text.trim()) ?? 0;
                      });
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.gap),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: line.priceController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'سعر الوحدة',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (text) {
                      setState(() {
                        line.unitPriceMinor = Money.toMinor(
                          double.tryParse(text.trim()) ?? 0,
                        );
                      });
                    },
                  ),
                ),
                const SizedBox(width: AppSpacing.gap),
                MoneyText(
                  minor: line.lineTotalMinor,
                  currency: _currency,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// نية الحفظ بلوحة المفاتيح (Ctrl+S) في نموذج الفاتورة.
class _SaveIntent extends Intent {
  const _SaveIntent();
}
