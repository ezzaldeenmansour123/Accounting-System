import 'dart:async';

import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';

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
                      const SizedBox(height: 12),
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
                      child: CustomScrollView(
                        controller: _scrollController,
                        slivers: [
                          SliverPadding(
                            padding:
                                const EdgeInsets.fromLTRB(16, 16, 16, 0),
                            sliver: SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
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
                              const SizedBox(width: 8),
                              IconButton(
                                onPressed: _addWarehouse,
                                icon: const Icon(Icons.add),
                                tooltip: 'إضافة مستودع',
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _searchController,
                            decoration: const InputDecoration(
                              hintText: 'ابحث ببداية الاسم أو الباركود…',
                              prefixIcon: Icon(Icons.search),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: _onSearchChanged,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'الأصناف',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                          if (_rows.isEmpty)
                            const SliverToBoxAdapter(
                              child: EmptyState(
                                message: 'لا توجد بيانات بعد',
                              ),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              sliver: SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    if (index >= _rows.length) {
                                      return const Padding(
                                        padding: EdgeInsets.all(16),
                                        child: Center(
                                          child:
                                              CircularProgressIndicator(),
                                        ),
                                      );
                                    }
                                    final row = _rows[index];
                                    final qty = rowDouble(row, [
                                      'qty_base',
                                      'qty',
                                      'stock',
                                    ]);
                                    final minStock = rowDouble(
                                      row,
                                      ['min_stock', 'minStock'],
                                    );
                                    final isLow =
                                        minStock > 0 && qty <= minStock;
                                    return ListTile(
                                      leading: Icon(
                                        Icons.inventory_2_outlined,
                                        color: isLow
                                            ? Colors.red
                                            : Theme.of(context)
                                                .colorScheme
                                                .primary,
                                      ),
                                      title: Text(rowStr(row, ['name'])),
                                      subtitle: Text(
                                        rowStr(row, ['category']),
                                      ),
                                      trailing: Text(
                                        '$qty ${rowStr(row, ['base_unit'])}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color:
                                              isLow ? Colors.red : null,
                                        ),
                                      ),
                                    );
                                  },
                                  childCount: _rows.length +
                                      (_loadingMore ? 1 : 0),
                                ),
                              ),
                            ),
                          SliverPadding(
                            padding:
                                const EdgeInsets.fromLTRB(16, 24, 16, 16),
                            sliver: SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'دفعات قاربت على الانتهاء',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 8),
                                  if (_expiring.isEmpty)
                                    const EmptyState(
                                      message: 'لا توجد بيانات بعد',
                                      icon: Icons.event_outlined,
                                    )
                                  else
                                    ..._expiring.map(
                                      (row) => ListTile(
                                        leading: const Icon(
                                          Icons.event_outlined,
                                          color: Colors.orange,
                                        ),
                                        title: Text(
                                          rowStr(row, ['item_name', 'name']),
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
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }
}
