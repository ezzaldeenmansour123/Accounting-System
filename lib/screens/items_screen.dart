import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';

/// Items: list, detail (units, batches, stock per warehouse),
/// add-item form and add-unit form.
class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _items = [];
  final Map<int, double> _totalStock = {};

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
      final items = await widget.service.listItems();
      final totals = <int, double>{};
      for (final item in items) {
        final id = rowId(item);
        if (id == null) {
          continue;
        }
        final perWarehouse =
            await widget.service.itemStockByWarehouse(id);
        var total = 0.0;
        for (final row in perWarehouse) {
          total += rowDouble(row, ['qty_base', 'qty', 'stock']);
        }
        totals[id] = total;
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _items = items;
        _totalStock.clear();
        _totalStock.addAll(totals);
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

  Future<void> _showAddItemDialog() async {
    final nameController = TextEditingController();
    final barcodeController = TextEditingController();
    final categoryController = TextEditingController();
    final baseUnitController = TextEditingController();
    final minStockController = TextEditingController(text: '0');
    var hasExpiry = false;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('صنف جديد'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'اسم الصنف',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        value == null || value.trim().isEmpty
                            ? 'أدخل اسم الصنف'
                            : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: barcodeController,
                    decoration: const InputDecoration(
                      labelText: 'الباركود (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: categoryController,
                    decoration: const InputDecoration(
                      labelText: 'الفئة (نص حر)',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        value == null || value.trim().isEmpty
                            ? 'أدخل الفئة'
                            : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: baseUnitController,
                    decoration: const InputDecoration(
                      labelText: 'وحدة الأساس',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        value == null || value.trim().isEmpty
                            ? 'أدخل وحدة الأساس'
                            : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: minStockController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'حد المخزون الأدنى',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('له تاريخ صلاحية'),
                    value: hasExpiry,
                    onChanged: (value) =>
                        setDialogState(() => hasExpiry = value),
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
      ),
    );
    final name = nameController.text.trim();
    final barcode = barcodeController.text.trim();
    final category = categoryController.text.trim();
    final baseUnit = baseUnitController.text.trim();
    final minStock =
        double.tryParse(minStockController.text.trim()) ?? 0;
    nameController.dispose();
    barcodeController.dispose();
    categoryController.dispose();
    baseUnitController.dispose();
    minStockController.dispose();
    if (saved != true) {
      return;
    }
    try {
      final id = await widget.service.createItem(
        name: name,
        barcode: barcode.isEmpty ? null : barcode,
        category: category,
        baseUnit: baseUnit,
        minStock: minStock,
        hasExpiry: hasExpiry,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم إنشاء الصنف — أضف له وحدة من صفحة التفاصيل'),
        ),
      );
      await _load();
      if (!mounted) {
        return;
      }
      final created = _items.firstWhere(
        (row) => rowId(row) == id,
        orElse: () => <String, Object?>{},
      );
      if (created.isNotEmpty) {
        await _openDetail(created);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _openDetail(Map<String, Object?> item) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            _ItemDetailPage(service: widget.service, item: item),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الأصناف')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddItemDialog,
        icon: const Icon(Icons.add),
        label: const Text('صنف جديد'),
      ),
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
              : _items.isEmpty
                  ? const EmptyState(message: 'لا توجد بيانات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final id = rowId(item);
                          final total =
                              id == null ? 0.0 : (_totalStock[id] ?? 0);
                          final minStock = rowDouble(
                            item,
                            ['min_stock', 'minStock'],
                          );
                          final isLow =
                              minStock > 0 && total <= minStock;
                          return ListTile(
                            leading: Icon(
                              Icons.inventory_2_outlined,
                              color: isLow
                                  ? Colors.red
                                  : Theme.of(context)
                                      .colorScheme
                                      .primary,
                            ),
                            title: Text(rowStr(item, ['name'])),
                            subtitle: Text(
                              '${rowStr(item, ['category'])} — المخزون: $total ${rowStr(item, ['base_unit'])}',
                            ),
                            trailing: isLow
                                ? const Chip(
                                    label: Text('مخزون منخفض'),
                                    backgroundColor: Color(0xFFFFEBEE),
                                  )
                                : null,
                            onTap: () => _openDetail(item),
                          );
                        },
                      ),
                    ),
    );
  }
}

class _ItemDetailPage extends StatefulWidget {
  const _ItemDetailPage({required this.service, required this.item});

  final AccountingService service;
  final Map<String, Object?> item;

  @override
  State<_ItemDetailPage> createState() => _ItemDetailPageState();
}

class _ItemDetailPageState extends State<_ItemDetailPage> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _units = [];
  List<Map<String, Object?>> _batches = [];
  List<Map<String, Object?>> _stockByWarehouse = [];
  List<Map<String, Object?>> _warehouses = [];
  String _baseCurrency = 'SAR';

  int get _itemId => rowId(widget.item) ?? 0;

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
      final units = await widget.service.listItemUnits(_itemId);
      final batches = await widget.service.listItemBatches(_itemId);
      final stock = await widget.service.itemStockByWarehouse(_itemId);
      final warehouses = await widget.service.listWarehouses();
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _units = units;
        _batches = batches;
        _stockByWarehouse = stock;
        _warehouses = warehouses;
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

  String _warehouseName(int warehouseId) {
    for (final warehouse in _warehouses) {
      if (rowId(warehouse) == warehouseId) {
        return rowStr(warehouse, ['name']);
      }
    }
    return 'مستودع $warehouseId';
  }

  Future<void> _showAddUnitDialog() async {
    final unitController = TextEditingController();
    final factorController = TextEditingController(text: '1');
    var buyMinor = 0;
    var sellMinor = 0;
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('وحدة جديدة'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: unitController,
                  decoration: const InputDecoration(
                    labelText: 'اسم الوحدة',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                          ? 'أدخل اسم الوحدة'
                          : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: factorController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'المعامل إلى وحدة الأساس',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final parsed = double.tryParse(value ?? '');
                    if (parsed == null || parsed <= 0) {
                      return 'أدخل معاملاً أكبر من صفر';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                AmountField(
                  label: 'سعر الشراء',
                  onMinorChanged: (value) => buyMinor = value,
                ),
                const SizedBox(height: 12),
                AmountField(
                  label: 'سعر البيع',
                  onMinorChanged: (value) => sellMinor = value,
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
    final unit = unitController.text.trim();
    final factor = double.tryParse(factorController.text.trim()) ?? 1;
    unitController.dispose();
    factorController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.addUnit(
        itemId: _itemId,
        unit: unit,
        factorToBase: factor,
        buyPriceMinor: buyMinor,
        sellPriceMinor: sellMinor,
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
    final name = rowStr(widget.item, ['name']);
    final baseUnit = rowStr(widget.item, ['base_unit']);
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        'الفئة: ${rowStr(widget.item, ['category'])} — وحدة الأساس: $baseUnit',
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'الباركود: ${rowStr(widget.item, ['barcode'], 'بدون باركود')}',
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Text(
                            'المخزون حسب المستودع',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_stockByWarehouse.isEmpty)
                        const EmptyState(message: 'لا توجد بيانات بعد')
                      else
                        ..._stockByWarehouse.map(
                          (row) => ListTile(
                            leading: const Icon(Icons.warehouse_outlined),
                            title: Text(
                              _warehouseName(
                                rowInt(row, ['warehouse_id', 'warehouseId']),
                              ),
                            ),
                            trailing: Text(
                              '${rowDouble(row, ['qty_base', 'qty', 'stock'])} $baseUnit',
                            ),
                          ),
                        ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Text(
                            'الوحدات والأسعار',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _showAddUnitDialog,
                            icon: const Icon(Icons.add),
                            label: const Text('إضافة وحدة'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_units.isEmpty)
                        const EmptyState(message: 'لا توجد بيانات بعد')
                      else
                        ..._units.map(
                          (row) => ListTile(
                            title: Text(rowStr(row, ['unit', 'name'])),
                            subtitle: Text(
                              'المعامل: ${rowDouble(row, ['factor_to_base', 'factor'])}',
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                MoneyText(
                                  minor: rowInt(row, [
                                    'buy_price_minor',
                                    'buy_price',
                                  ]),
                                  currency: _baseCurrency,
                                ),
                                MoneyText(
                                  minor: rowInt(row, [
                                    'sell_price_minor',
                                    'sell_price',
                                  ]),
                                  currency: _baseCurrency,
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 24),
                      Text(
                        'الدفعات',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (_batches.isEmpty)
                        const EmptyState(message: 'لا توجد بيانات بعد')
                      else
                        ..._batches.map(
                          (row) => ListTile(
                            leading: const Icon(Icons.inventory_outlined),
                            title: Text(
                              _warehouseName(
                                rowInt(row, ['warehouse_id', 'warehouseId']),
                              ),
                            ),
                            subtitle: Text(
                              'الكمية المتبقية: ${rowDouble(row, ['remaining_qty', 'qty_base', 'qty'])} $baseUnit'
                              '${rowStr(row, ['expiry_date', 'expiry']).isEmpty ? '' : ' — الصلاحية: ${rowStr(row, ['expiry_date', 'expiry'])}'}',
                            ),
                            trailing: MoneyText(
                              minor: rowInt(row, [
                                'cost_minor_per_base',
                                'cost_minor',
                                'cost',
                              ]),
                              currency: _baseCurrency,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }
}
