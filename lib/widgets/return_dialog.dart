import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import 'amount_field.dart';
import 'data_helpers.dart';

/// Manual return entry: item, unit, quantity and price.
///
/// Prefilling from the original invoice lines is not possible because
/// the service exposes no listInvoiceLines method.
class ReturnDialog extends StatefulWidget {
  const ReturnDialog({
    super.key,
    required this.service,
    required this.invoiceId,
    required this.isPurchase,
  });

  final AccountingService service;
  final int invoiceId;
  final bool isPurchase;

  @override
  State<ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<ReturnDialog> {
  bool _loading = true;
  List<Map<String, Object?>> _items = [];
  List<Map<String, Object?>> _units = [];
  int? _itemId;
  String? _unit;
  double _qty = 1;
  int _priceMinor = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    try {
      final items = await widget.service.listItems();
      if (!mounted) {
        return;
      }
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _onItemChanged(int? itemId) async {
    if (itemId == null) {
      return;
    }
    try {
      final units = await widget.service.listItemUnits(itemId);
      if (!mounted) {
        return;
      }
      setState(() {
        _itemId = itemId;
        _units = units;
        _unit =
            units.isEmpty ? null : rowStr(units.first, ['unit', 'name']);
        _priceMinor = units.isEmpty
            ? 0
            : rowInt(
                units.first,
                widget.isPurchase
                    ? ['buy_price_minor', 'buy_price']
                    : ['sell_price_minor', 'sell_price'],
              );
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _save() async {
    if (_itemId == null || _unit == null || _qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اختر الصنف والوحدة وأدخل كمية أكبر من صفر'),
        ),
      );
      return;
    }
    setState(() {
      _saving = true;
    });
    try {
      if (widget.isPurchase) {
        await widget.service.purchaseReturn(
          invoiceId: widget.invoiceId,
          lines: [
            InvoiceLineInput(
              itemId: _itemId!,
              unit: _unit!,
              qty: _qty,
              unitPriceMinor: _priceMinor,
            ),
          ],
        );
      } else {
        await widget.service.salesReturn(
          invoiceId: widget.invoiceId,
          lines: [
            InvoiceLineInput(
              itemId: _itemId!,
              unit: _unit!,
              qty: _qty,
              unitPriceMinor: _priceMinor,
            ),
          ],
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('مرتجع'),
      content: _loading
          ? const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator()),
            )
          : SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: _itemId,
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
                    onChanged: _onItemChanged,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _unit,
                    decoration: const InputDecoration(
                      labelText: 'الوحدة',
                      border: OutlineInputBorder(),
                    ),
                    items: _units
                        .map((row) => rowStr(row, ['unit', 'name']))
                        .where((unit) => unit.isNotEmpty)
                        .map(
                          (unit) => DropdownMenuItem(
                            value: unit,
                            child: Text(unit),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() => _unit = value),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: '1',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'الكمية',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (text) {
                      _qty = double.tryParse(text.trim()) ?? 0;
                    },
                  ),
                  const SizedBox(height: 12),
                  AmountField(
                    key: ValueKey('return-price-$_itemId-$_unit'),
                    label: 'سعر الوحدة',
                    initialMinor: _priceMinor,
                    onMinorChanged: (value) => _priceMinor = value,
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
          onPressed: _saving ? null : _save,
          child: const Text('حفظ المرتجع'),
        ),
      ],
    );
  }
}
