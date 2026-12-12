import 'dart:async';

import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/money_text.dart';
import '../widgets/sortable_table.dart';
import '../core/theme.dart';

/// Items: list, detail (units, batches, stock per warehouse),
/// add-item form and add-unit form.
class ItemsScreen extends StatefulWidget {
  const ItemsScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _items = [];
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  bool _hasMore = true;
  String? _sortKey;
  bool _sortAscending = true;

  /// الصفوف المحمّلة مرتبة حسب العمود المختار (فرز محلي على الصفحة
  /// المحمّلة فقط — انظر تعليق SortableTable).
  List<Map<String, Object?>> get _sortedItems {
    if (_sortKey == null) {
      return _items;
    }
    final sorted = [..._items];
    int compare(Map<String, Object?> a, Map<String, Object?> b) {
      switch (_sortKey) {
        case 'name':
          return rowStr(a, ['name']).compareTo(rowStr(b, ['name']));
        case 'category':
          return rowStr(a, ['category'])
              .compareTo(rowStr(b, ['category']));
        case 'stock':
          return rowDouble(a, ['total_qty']).compareTo(
            rowDouble(b, ['total_qty']),
          );
        case 'min_stock':
          return rowDouble(a, ['min_stock']).compareTo(
            rowDouble(b, ['min_stock']),
          );
        default:
          return 0;
      }
    }

    sorted.sort(
      (a, b) =>
          _sortAscending ? compare(a, b) : compare(b, a),
    );
    return sorted;
  }

  void _onSort(String sortKey, bool ascending) {
    setState(() {
      _sortKey = sortKey;
      _sortAscending = ascending;
    });
  }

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
      // استعلام واحد يجلب الصفحة مع الرصيد الإجمالي لكل صنف
      // (total_qty) — بلا استعلام منفصل لكل صنف.
      final items = await widget.service.listItemsWithTotalStock(
        limit: _pageSize,
        query: _query.isEmpty ? null : _query,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _items = items;
        _hasMore = items.length == _pageSize;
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
      final page = await widget.service.listItemsWithTotalStock(
        limit: _pageSize,
        offset: _items.length,
        query: _query.isEmpty ? null : _query,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _items = <Map<String, Object?>>[..._items, ...page];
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

  Future<void> _showAddItemDialog() async {
    final nameController = TextEditingController();
    final barcodeController = TextEditingController();
    final categoryController = TextEditingController();
    final baseUnitController = TextEditingController();
    final minStockController = TextEditingController(text: '0');
    final reorderPointController = TextEditingController(text: '0');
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
                  const SizedBox(height: AppSpacing.card),
                  TextFormField(
                    controller: barcodeController,
                    decoration: const InputDecoration(
                      labelText: 'الباركود (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.card),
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
                  const SizedBox(height: AppSpacing.card),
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
                  const SizedBox(height: AppSpacing.card),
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
                  const SizedBox(height: AppSpacing.card),
                  TextFormField(
                    controller: reorderPointController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'حد إعادة الطلب (التنبيه عند بلوغه)',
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
    final reorderPoint =
        double.tryParse(reorderPointController.text.trim()) ?? 0;
    nameController.dispose();
    barcodeController.dispose();
    categoryController.dispose();
    baseUnitController.dispose();
    minStockController.dispose();
    reorderPointController.dispose();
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
        reorderPoint: reorderPoint,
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
      // فتح صفحة التفاصيل مباشرة من بيانات الإدخال: الصنف الجديد قد
      // لا يكون في الصفحة الأولى بعد الترقيم.
      await _openDetail(<String, Object?>{
        'id': id,
        'name': name,
        'barcode': barcode,
        'category': category,
        'base_unit': baseUnit,
        'min_stock': minStock,
        'reorder_point': reorderPoint,
        'has_expiry': hasExpiry ? 1 : 0,
      });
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
                      const SizedBox(height: AppSpacing.card),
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
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(AppSpacing.card),
                            child: TextField(
                              controller: _searchController,
                              decoration: const InputDecoration(
                                hintText: 'ابحث ببداية الاسم أو الباركود…',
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
                                    label: 'الصنف',
                                    sortKey: 'name',
                                  ),
                                  SortableColumn(
                                    label: 'الفئة',
                                    sortKey: 'category',
                                  ),
                                  SortableColumn(
                                    label: 'المخزون',
                                    sortKey: 'stock',
                                    numeric: true,
                                  ),
                                  SortableColumn(
                                    label: 'الحد الأدنى',
                                    sortKey: 'min_stock',
                                    numeric: true,
                                  ),
                                ],
                                rows: [
                                  for (final item in _sortedItems)
                                    SortableRow(
                                      onTap: () => _openDetail(item),
                                      cells: [
                                        Text(
                                          rowStr(item, ['name']),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          rowStr(item, ['category']),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          '${rowDouble(item, ['total_qty', 'qty_base', 'qty', 'stock'])} ${rowStr(item, ['base_unit'])}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color:
                                                rowDouble(item, [
                                                      'min_stock',
                                                      'minStock',
                                                    ]) >
                                                    0 &&
                                                    rowDouble(item, [
                                                      'total_qty',
                                                      'qty_base',
                                                      'qty',
                                                      'stock',
                                                    ]) <=
                                                        rowDouble(item, [
                                                          'min_stock',
                                                          'minStock',
                                                        ])
                                                ? AppColors.danger
                                                : null,
                                          ),
                                        ),
                                        Text(
                                          rowDouble(item, [
                                            'min_stock',
                                            'minStock',
                                          ]).toString(),
                                        ),
                                      ],
                                    ),
                                ],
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
                const SizedBox(height: AppSpacing.card),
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
                const SizedBox(height: AppSpacing.card),
                AmountField(
                  label: 'سعر الشراء',
                  onMinorChanged: (value) => buyMinor = value,
                ),
                const SizedBox(height: AppSpacing.card),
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

  Future<void> _showEditReorderPoint() async {
    final controller = TextEditingController(
      text: rowDouble(
        widget.item,
        ['reorder_point', 'reorderPoint'],
      ).toString(),
    );
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حد إعادة الطلب'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            decoration: const InputDecoration(
              labelText: 'حد إعادة الطلب',
              border: OutlineInputBorder(),
            ),
            validator: (value) {
              final parsed = double.tryParse(value ?? '');
              if (parsed == null || parsed < 0) {
                return 'أدخل قيمة صفر أو أكبر';
              }
              return null;
            },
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
    final value = double.tryParse(controller.text.trim()) ?? 0;
    controller.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.setReorderPoint(_itemId, value);
      setState(() {
        widget.item['reorder_point'] = value;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ حد إعادة الطلب')),
        );
      }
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
                    padding: const EdgeInsets.all(AppSpacing.page),
                    children: [
                      Text(
                        'الفئة: ${rowStr(widget.item, ['category'])} — وحدة الأساس: $baseUnit',
                      ),
                      const SizedBox(height: AppSpacing.gap),
                      Text(
                        'الباركود: ${rowStr(widget.item, ['barcode'], 'بدون باركود')}',
                      ),
                      const SizedBox(height: AppSpacing.gap),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'حد إعادة الطلب: ${rowDouble(widget.item, ['reorder_point', 'reorderPoint'])} $baseUnit',
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _showEditReorderPoint,
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('تعديل'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.section),
                      Row(
                        children: [
                          Text(
                            'المخزون حسب المستودع',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.gap),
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
                      const SizedBox(height: AppSpacing.section),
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
                      const SizedBox(height: AppSpacing.gap),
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
                      const SizedBox(height: AppSpacing.section),
                      Text(
                        'الدفعات',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.gap),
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
