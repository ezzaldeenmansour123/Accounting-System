import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/amount_field.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../widgets/search_picker.dart';
import '../core/theme.dart';

/// Inter-warehouse transfers: list + creation form.
/// The UI refuses a transfer whose source and destination are the same.
class TransfersScreen extends StatefulWidget {
  const TransfersScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<TransfersScreen> createState() => _TransfersScreenState();
}

class _TransfersScreenState extends State<TransfersScreen> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _transfers = [];
  List<Map<String, Object?>> _warehouses = [];
  final ScrollController _scrollController = ScrollController();
  bool _hasMore = true;

  @override
  void initState() {
    super.initState();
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
      final transfers = await widget.service.listTransfers(
        limit: _pageSize,
      );
      final warehouses = await widget.service.listWarehouses();
      if (!mounted) {
        return;
      }
      setState(() {
        _transfers = transfers;
        _warehouses = warehouses;
        _hasMore = transfers.length == _pageSize;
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
      final page = await widget.service.listTransfers(
        limit: _pageSize,
        offset: _transfers.length,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _transfers = <Map<String, Object?>>[..._transfers, ...page];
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

  String _warehouseName(int? warehouseId) {
    for (final warehouse in _warehouses) {
      if (rowId(warehouse) == warehouseId) {
        return rowStr(warehouse, ['name']);
      }
    }
    return 'مستودع $warehouseId';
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
    var fromId = rowId(_warehouses.first);
    var toId = rowId(_warehouses[1]);
    int? itemId;
    var itemName = 'اضغط لاختيار الصنف';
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
                const SizedBox(height: AppSpacing.card),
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
                const SizedBox(height: AppSpacing.card),
                InkWell(
                  onTap: () async {
                    final picked = await SearchPicker.show(
                      context: context,
                      title: 'اختر الصنف',
                      searchHint: 'ابحث ببداية الاسم أو الباركود…',
                      search: (query) => widget.service.listItems(
                        limit: 30,
                        query: query,
                      ),
                    );
                    if (picked != null) {
                      setDialogState(() {
                        itemId = rowId(picked);
                        itemName = rowStr(picked, ['name']);
                      });
                    }
                  },
                  borderRadius: BorderRadius.circular(4),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'الصنف',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.search),
                    ),
                    child: Text(itemName),
                  ),
                ),
                const SizedBox(height: AppSpacing.card),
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
                const SizedBox(height: AppSpacing.card),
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
                      const SizedBox(height: AppSpacing.card),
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
                        controller: _scrollController,
                        itemCount: _transfers.length +
                            (_loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _transfers.length) {
                            return const Padding(
                              padding: EdgeInsets.all(AppSpacing.page),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final transfer = _transfers[index];
                          final fromId = rowId(transfer, 'from_warehouse_id');
                          final toId = rowId(transfer, 'to_warehouse_id');
                          return ListTile(
                            leading: const Icon(Icons.swap_horiz),
                            title: Text(
                              rowStr(
                                transfer,
                                ['item_name', 'name'],
                                'صنف ${rowId(transfer, 'item_id') ?? ''}',
                              ),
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
