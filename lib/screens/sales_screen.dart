import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../core/money.dart';
import '../widgets/invoice_form.dart';
import '../widgets/return_dialog.dart';
import '../widgets/money_text.dart';

/// Sales invoices list + new invoice + return flow.
///
/// Note: the service has no method to list an invoice's lines, so a
/// return is entered manually (item, unit, quantity, price) instead of
/// being prefilled from the original lines.
class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _invoices = [];
  String _baseCurrency = 'SAR';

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
      final invoices = await widget.service.listSalesInvoices();
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _invoices = invoices;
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

  Future<void> _openNewInvoice() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => InvoiceForm(
          service: widget.service,
          isPurchase: false,
          onSubmit: (data) => widget.service.createSalesInvoice(
            customerId: data.partyId,
            warehouseId: data.warehouseId,
            currency: data.currency,
            exchangeRate: data.exchangeRate,
            lines: data.lines,
            discountMinor: data.discountMinor,
            paidMinor: data.paidMinor,
            transportCostMinor: data.transportCostMinor,
            notes: data.notes,
          ),
        ),
      ),
    );
    if (created == true) {
      await _load();
    }
  }

  Future<void> _showReturnDialog(Map<String, Object?> invoice) async {
    final invoiceId = rowId(invoice);
    if (invoiceId == null) {
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => ReturnDialog(
        service: widget.service,
        invoiceId: invoiceId,
        isPurchase: false,
      ),
    );
    if (saved == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المبيعات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewInvoice,
        icon: const Icon(Icons.add),
        label: const Text('فاتورة بيع جديدة'),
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
              : _invoices.isEmpty
                  ? const EmptyState(message: 'لا توجد بيانات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        itemCount: _invoices.length,
                        itemBuilder: (context, index) {
                          final invoice = _invoices[index];
                          final customerId = rowId(
                            invoice,
                            'customer_id',
                          );
                          final customerName = rowStr(
                            invoice,
                            ['customer_name', 'customer', 'party_name'],
                          );
                          final currency = rowStr(
                            invoice,
                            ['currency'],
                            _baseCurrency,
                          );
                          return ListTile(
                            leading: const Icon(Icons.receipt_long_outlined),
                            title: Text(
                              'فاتورة #${rowId(invoice) ?? ''}',
                            ),
                            subtitle: Text(
                              '${customerId == null ? 'نقدي' : customerName.isEmpty ? 'عميل #$customerId' : customerName} — ${rowStr(invoice, ['date', 'created_at'])}',
                            ),
                            trailing: MoneyText(
                              minor: rowInt(invoice, [
                                'total_minor',
                                'total',
                              ]),
                              currency: currency,
                            ),
                            onTap: () => showDialog<void>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: Text(
                                  'فاتورة #${rowId(invoice) ?? ''}',
                                ),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'الإجمالي: ${Money.format(rowInt(invoice, ['total_minor', 'total']), currency)}',
                                    ),
                                    Text(
                                      'المدفوع: ${Money.format(rowInt(invoice, ['paid_minor', 'paid']), currency)}',
                                    ),
                                    Text(
                                      'العملة: $currency',
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                    child: const Text('إغلاق'),
                                  ),
                                  FilledButton(
                                    onPressed: () {
                                      Navigator.of(context).pop();
                                      _showReturnDialog(invoice);
                                    },
                                    child: const Text('مرتجع'),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
