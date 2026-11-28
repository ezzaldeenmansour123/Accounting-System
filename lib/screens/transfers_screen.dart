import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';

/// Inter-warehouse transfers: list + creation form.
/// The UI refuses a transfer whose source and destination are the same.
class TransfersScreen extends StatefulWidget {
  const TransfersScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends State<TransfersScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _transfers = [];
  List<Map<String, Object?>> _warehouses = [];
  List<Map<String, Object?>> _items = [];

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
      final transfers = await widget.service.listTransfers();
      final warehouses = await widget.service.listWarehouses();
      final items = await widget.service.listItems();
      if (!mounted) {
        return;
      }
      setState(() {
        _transfers = transfers;
        _warehouses = warehouses;
        _items = items;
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

  String _warehouseName(int? warehouseId) {
    for (final warehouse in _warehouses) {
      if (rowId(warehouse) == warehouseId) {
        return rowStr(warehouse, ['name']);
      }
    }
    return 'مستودع $warehouseId';
  }

  String _itemName(int? itemId) {
    for (final item in _items) {
      if (rowId(item) == itemId) {
        return rowStr(item, ['name']);
      }
    }
    return 'صنف $itemId';
  }

  Future<void> _showTransferDialog() async {
    if (_warehouses.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يلزم مستودعان على الأقل لإجراء تحويل'),
        ),
      );
      return;
    }
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('لا توجد أصناف بعد')),
      );
      return;
    }
    var fromId = rowId(_warehouses.first);
    var toId = rowId(_warehouses[1]);
    var itemId = rowId(_items.first);
    var qty = 1.0;
    var transportMinor = 0;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تحويل جديد'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: fromId,
                  decoration: const InputDecoration(
                    labelText: 'من المستودع',
                    border: OutlineInputBorder(),
                  ),
                  items: _warehouses.map((warehouse) {
                    return DropdownMenuItem<int>(
                      value: rowId(warehouse),
                      child: Text(rowStr(warehouse, ['name'])),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => fromId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: toId,
                  decoration: const InputDecoration(
                    labelText: 'إلى المستودع',
                    border: OutlineInputBorder(),
                  ),
                  items: _warehouses.map((warehouse) {
                    return DropdownMenuItem<int>(
                      value: rowId(warehouse),
                      child: Text(rowStr(warehouse, ['name'])),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => toId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: itemId,
                  decoration: const InputDecoration(
                    labelText: 'الصنف',
                    border: OutlineInputBorder(),
                  ),
                  items: _items.map((item) {
                    return DropdownMenuItem<int>(
                      value: rowId(item),
                      child: Text(rowStr(item, ['name'])),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => itemId = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: '1',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'الكمية (بوحدة الأساس)',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (text) {
                    qty = double.tryParse(text.trim()) ?? 0;
                  },
                ),
                const SizedBox(height: 12),
                AmountField(
                  label: 'تكلفة النقل',
                  onMinorChanged: (value) => transportMinor = value,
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
                if (fromId == null || toId == null || itemId == null) {
                  return;
                }
                if (fromId == toId) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'مستودع المصدر والوجهة يجب أن يكونا مختلفين',
                      ),
                    ),
                  );
                  return;
                }
                if (qty <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('أدخل كمية أكبر من صفر'),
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
      await widget.service.createTransfer(
        fromWarehouseId: fromId!,
        toWarehouseId: toId!,
        itemId: itemId!,
        qtyBase: qty,
        transportCostMinor: transportMinor,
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
    return Scaffold(
      appBar: AppBar(title: const Text('التحويلات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showTransferDialog,
        icon: const Icon(Icons.add),
        label: const Text('تحويل جديد'),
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
              : _transfers.isEmpty
                  ? const EmptyState(message: 'لا توجد بيانات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        itemCount: _transfers.length,
                        itemBuilder: (context, index) {
                          final transfer = _transfers[index];
                          final fromId = rowId(transfer, 'from_warehouse_id');
                          final toId = rowId(transfer, 'to_warehouse_id');
                          return ListTile(
                            leading: const Icon(Icons.swap_horiz),
                            title: Text(
                              _itemName(rowId(transfer, 'item_id')),
                            ),
                            subtitle: Text(
                              '${_warehouseName(fromId)} إلى ${_warehouseName(toId)} — ${rowStr(transfer, ['date', 'created_at'])}',
                            ),
                            trailing: Text(
                              rowDouble(transfer, [
                                'qty_base',
                                'qty',
                              ]).toString(),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
