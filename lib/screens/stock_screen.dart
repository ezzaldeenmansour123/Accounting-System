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
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _warehouses = [];
  List<Map<String, Object?>> _items = [];
  List<Map<String, Object?>> _expiring = [];
  final Map<int, double> _qtyByItem = {};
  int? _warehouseId;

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
      final warehouses = await widget.service.listWarehouses();
      final items = await widget.service.listItems();
      final expiring = await widget.service.expiringBatches();
      final selectedId = _warehouseId ?? rowId(warehouses.firstOrNull ?? {});
      final qtyByItem = <int, double>{};
      if (selectedId != null) {
        for (final item in items) {
          final id = rowId(item);
          if (id == null) {
            continue;
          }
          qtyByItem[id] =
              await widget.service.stockOf(id, selectedId);
        }
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _warehouses = warehouses;
        _items = items;
        _expiring = expiring;
        _qtyByItem.clear();
        _qtyByItem.addAll(qtyByItem);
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

  Future<void> _onWarehouseChanged(int? warehouseId) async {
    if (warehouseId == null) {
      return;
    }
    setState(() {
      _warehouseId = warehouseId;
      _loading = true;
    });
    try {
      final qtyByItem = <int, double>{};
      for (final item in _items) {
        final id = rowId(item);
        if (id == null) {
          continue;
        }
        qtyByItem[id] = await widget.service.stockOf(id, warehouseId);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _qtyByItem.clear();
        _qtyByItem.addAll(qtyByItem);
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
                      child: ListView(
                        padding: const EdgeInsets.all(16),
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
                          const SizedBox(height: 16),
                          Text(
                            'الأصناف',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          if (_items.isEmpty)
                            const EmptyState(
                              message: 'لا توجد بيانات بعد',
                            )
                          else
                            ..._items.map((item) {
                              final id = rowId(item);
                              final qty =
                                  id == null ? 0.0 : (_qtyByItem[id] ?? 0);
                              final minStock = rowDouble(
                                item,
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
                                title: Text(rowStr(item, ['name'])),
                                subtitle: Text(
                                  rowStr(item, ['category']),
                                ),
                                trailing: Text(
                                  '$qty ${rowStr(item, ['base_unit'])}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isLow ? Colors.red : null,
                                  ),
                                ),
                              );
                            }),
                          const SizedBox(height: 24),
                          Text(
                            'دفعات قاربت على الانتهاء',
                            style: Theme.of(context).textTheme.titleMedium,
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
                                  rowStr(row, ['expiry_date', 'expiry']),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
    );
  }
}
