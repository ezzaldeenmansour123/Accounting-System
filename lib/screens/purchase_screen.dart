import 'package:flutter/material.dart';

import '../core/accounting_service.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../core/money.dart';
import '../widgets/invoice_form.dart';
import '../widgets/money_text.dart';
import '../widgets/return_dialog.dart';
import '../core/theme.dart';

/// Purchase invoices list + new invoice + return flow.
///
/// The return dialog is shared with the sales screen; it enters the
/// return manually because the service exposes no listInvoiceLines
/// method to prefill the original lines.
class PurchaseScreen extends StatefulWidget {
  const PurchaseScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<PurchaseScreen> createState() => _PurchaseScreenState();
}

class _PurchaseScreenState extends State<PurchaseScreen> {
  static const int _pageSize = 50;

  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  List<Map<String, Object?>> _invoices = [];
  final ScrollController _scrollController = ScrollController();
  bool _hasMore = true;
  String _baseCurrency = 'SAR';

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
      final invoices = await widget.service.listPurchaseInvoices(
        limit: _pageSize,
      );
      final base = await widget.service.getBaseCurrency();
      if (!mounted) {
        return;
      }
      setState(() {
        _invoices = invoices;
        _hasMore = invoices.length == _pageSize;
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

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) {
      return;
    }
    setState(() {
      _loadingMore = true;
    });
    try {
      final page = await widget.service.listPurchaseInvoices(
        limit: _pageSize,
        offset: _invoices.length,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _invoices = <Map<String, Object?>>[..._invoices, ...page];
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

  Future<void> _openNewInvoice() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => InvoiceForm(
          service: widget.service,
          isPurchase: true,
          onSubmit: (data) => widget.service.createPurchaseInvoice(
            supplierId: data.partyId,
            warehouseId: data.warehouseId,
            currency: data.currency,
            exchangeRate: data.exchangeRate,
            lines: data.lines,
            discountMinor: data.discountMinor,
            paidMinor: data.paidMinor,
            transportCostMinor: data.transportCostMinor,
            notes: data.notes,
            batchExpiryDate: data.batchExpiryDate,
            cashAccountId: data.cashAccountId,
            dueDate: data.dueDate,
          ),
        ),
      ),
    );
    if (created == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('المشتريات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNewInvoice,
        icon: const Icon(Icons.add),
        label: const Text('فاتورة شراء جديدة'),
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
              : _invoices.isEmpty
                  ? const EmptyState(message: 'لا توجد بيانات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        controller: _scrollController,
                        itemCount: _invoices.length +
                            (_loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _invoices.length) {
                            return const Padding(
                              padding: EdgeInsets.all(AppSpacing.page),
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            );
                          }
                          final invoice = _invoices[index];
                          final supplierId = rowId(
                            invoice,
                            'supplier_id',
                          );
                          final supplierName = rowStr(
                            invoice,
                            ['supplier_name', 'supplier', 'party_name'],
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
                              '${supplierId == null ? 'بدون مورد' : supplierName.isEmpty ? 'مورد #$supplierId' : supplierName} — ${rowStr(invoice, ['date', 'created_at'])}',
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
                                    Text('العملة: $currency'),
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
        isPurchase: true,
      ),
    );
    if (saved == true) {
      await _load();
    }
  }
}
