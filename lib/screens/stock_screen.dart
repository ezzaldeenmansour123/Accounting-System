import 'dart:async';

import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/sortable_table.dart';
import '../core/theme.dart';

/// Stock view: pick a warehouse, see every item's quantity there,
/// low-stock highlighting and the batches close to expiry.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _warehouses = [];
  List<Map<String, Object?>> _rows = [];
  List<Map<String, Object?>> _expiring = [];
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _query = '';
  bool _hasMore = true;
  int? _warehouseId;
  String? _sortKey;
  bool _sortAscending = true;

  /// فرز محلي على الصفوف المحمّلة فقط (انظر تعليق SortableTable).
  List<Map<String, Object?>> get _sortedRows {
    if (_sortKey == null) {
      return _rows;
    }
    final sorted = [..._rows];
    int compare(Map<String, Object?> a, Map<String, Object?> b) {
      switch (_sortKey) {
        case 'name':
          return rowStr(a, ['name']).compareTo(rowStr(b, ['name']));
        case 'category':
          return rowStr(a, ['category']).compareTo(rowStr(b, ['category']));
        case 'qty':
          return rowDouble(a, ['qty_base', 'qty', 'stock']).compareTo(
            rowDouble(b, ['qty_base', 'qty', 'stock']),
          );
        case 'min_stock':
          return rowDouble(a, ['min_stock', 'minStock']).compareTo(
            rowDouble(b, ['min_stock', 'minStock']),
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
      final warehouses = await widget.service.listWarehouses();
      final expiring = await widget.service.expiringBatches();
      final selectedId = _warehouseId ?? rowId(warehouses.firstOrNull ?? {});
      // استعلام واحد يجلب صفحة الأصناف مع كميتها في المستودع —
      // بلا stockOf لكل صنف.
      final rows = selectedId == null
          ? <Map<String, Object?>>[]
          : await widget.service.stockByWarehouse(
              selectedId,
              limit: _pageSize,
              query: _query.isEmpty ? null : _query,
            );
      if (!mounted) {
        return;
      }
      setState(() {
        _warehouses = warehouses;
        _rows = rows;
        _expiring = expiring;
        _hasMore = rows.length == _pageSize;
        _warehouseId = selectedId;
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
    if (_loadingMore || !_hasMore || _warehouseId == null) {
      return;
    }
    setState(() {
      _loadingMore = true;
    });
    try {
      final page = await widget.service.stockByWarehouse(
        _warehouseId!,
        limit: _pageSize,
        offset: _rows.length,
        query: _query.isEmpty ? null : _query,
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

  Future<void> _onWarehouseChanged(int? warehouseId) async {
    if (warehouseId == null) {
      return;
    }
    setState(() {
      _warehouseId = warehouseId;
    });
    await _load();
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المخزون')),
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
              : _warehouses.isEmpty
                  ? EmptyState(
                      message: 'لا يوجد مستودع بعد — أضف مستودعاً أولاً',
                      icon: Icons.warehouse_outlined,
                      action: FilledButton(
                        onPressed: _addWarehouse,
                        child: const Text('إضافة مستودع'),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.page,
                              AppSpacing.page,
                              AppSpacing.page,
                              0,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: DropdownButtonFormField<int>(
                                        initialValue: _warehouseId,
                                        decoration: const InputDecoration(
                                          labelText: 'المستودع',
                                          border: OutlineInputBorder(),
                                        ),
                                        items: _warehouses.map((warehouse) {
                                          return DropdownMenuItem<int>(
                                            value: rowId(warehouse),
                                            child: Text(
                                              rowStr(warehouse, ['name']),
                                            ),
                                          );
                                        }).toList(),
                                        onChanged: _onWarehouseChanged,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.gap),
                                    IconButton(
                                      onPressed: _addWarehouse,
                                      icon: const Icon(Icons.add),
                                      tooltip: 'إضافة مستودع',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.card),
                                TextField(
                                  controller: _searchController,
                                  decoration: const InputDecoration(
                                    hintText: 'ابحث ببداية الاسم أو الباركود…',
                                    prefixIcon: Icon(Icons.search),
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: _onSearchChanged,
                                ),
                                const SizedBox(height: AppSpacing.page),
                                const AppSectionHeader(title: 'الأصناف'),
                                const SizedBox(height: AppSpacing.gap),
                              ],
                            ),
                          ),
                          if (_rows.isEmpty)
                            const EmptyState(
                              message: 'لا توجد بيانات بعد',
                            )
                          else
                            Expanded(
                              flex: 3,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.page,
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
                                      label: 'الكمية',
                                      sortKey: 'qty',
                                      numeric: true,
                                    ),
                                    SortableColumn(
                                      label: 'الحد الأدنى',
                                      sortKey: 'min_stock',
                                      numeric: true,
                                    ),
                                  ],
                                  rows: [
                                    for (final row in _sortedRows)
                                      SortableRow(
                                        cells: [
                                          Text(
                                            rowStr(row, ['name']),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            rowStr(row, ['category']),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            '${rowDouble(row, ['qty_base', 'qty', 'stock'])} ${rowStr(row, ['base_unit'])}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color:
                                                  rowDouble(row, [
                                                        'min_stock',
                                                        'minStock',
                                                      ]) >
                                                      0 &&
                                                      rowDouble(row, [
                                                        'qty_base',
                                                        'qty',
                                                        'stock',
                                                      ]) <=
                                                          rowDouble(row, [
                                                            'min_stock',
                                                            'minStock',
                                                          ])
                                                  ? AppColors.danger
                                                  : null,
                                            ),
                                          ),
                                          Text(
                                            rowDouble(row, [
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
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.page,
                              AppSpacing.section,
                              AppSpacing.page,
                              AppSpacing.page,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AppSectionHeader(
                                  title: 'دفعات قاربت على الانتهاء',
                                ),
                                const SizedBox(height: AppSpacing.gap),
                                if (_expiring.isEmpty)
                                  const EmptyState(
                                    message: 'لا توجد بيانات بعد',
                                    icon: Icons.event_outlined,
                                  )
                                else
                                  SizedBox(
                                    height: 180,
                                    child: ListView(
                                      children: _expiring
                                          .map(
                                            (row) => ListTile(
                                              leading: const Icon(
                                                Icons.event_outlined,
                                                color: AppColors.gold,
                                              ),
                                              title: Text(
                                                rowStr(
                                                  row,
                                                  ['item_name', 'name'],
                                                ),
                                              ),
                                              subtitle: Text(
                                                'الكمية: ${rowDouble(row, ['qty_base', 'qty'])}',
                                              ),
                                              trailing: Text(
                                                rowStr(
                                                  row,
                                                  ['expiry_date', 'expiry'],
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }
}
