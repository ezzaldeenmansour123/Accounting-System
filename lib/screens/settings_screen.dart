import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../core/accounting_service.dart';
import '../core/backup.dart';
import '../core/database.dart';
import '../core/permissions.dart';
import 'users_screen.dart';
import '../core/theme.dart';

/// Settings: company name, base currency, exchange rates,
/// backup export / import, and the About section.
///
/// Import replaces the current data: the user confirms first, then
/// [BackupService.importFrom] closes the database, replaces its file
/// and reopens it, and [onDatabaseChanged] rebuilds the service in
/// the app root.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.service,
    required this.database,
    required this.onDatabaseChanged,
  });

  final AccountingService service;
  final AppDatabase database;
  final VoidCallback onDatabaseChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _loading = true;
  String? _error;
  final _companyController = TextEditingController();
  String _baseCurrency = 'SAR';
  final _yerRateController = TextEditingController();
  final _usdRateController = TextEditingController();
  final _taxRateController = TextEditingController();
  final _openingCapitalController = TextEditingController();
  int _decimalPlaces = 2;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _companyController.dispose();
    _yerRateController.dispose();
    _usdRateController.dispose();
    _taxRateController.dispose();
    _openingCapitalController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final company = await widget.service.getSetting('company_name');
      final base = await widget.service.getBaseCurrency();
      final yer = await widget.service.getExchangeRate('YER');
      final usd = await widget.service.getExchangeRate('USD');
      final taxRate = await widget.service.getTaxRate();
      final decimals = await widget.service.getDecimalPlaces();
      final openingCapital =
          await widget.service.getOpeningCapitalMinor();
      if (!mounted) {
        return;
      }
      setState(() {
        _companyController.text = company?.toString() ?? '';
        _baseCurrency = base.toString();
        _yerRateController.text = _formatRate(yer);
        _usdRateController.text = _formatRate(usd);
        _taxRateController.text = taxRate.toString();
        _decimalPlaces = decimals;
        _openingCapitalController.text = openingCapital.toString();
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

  static String _formatRate(Object? value) {
    if (value is num) {
      final rate = value.toDouble();
      if (rate.truncateToDouble() == rate) {
        return rate.toInt().toString();
      }
      return rate.toString();
    }
    return value?.toString() ?? '';
  }

  Future<void> _saveCompanyName() async {
    try {
      await widget.service.setSetting(
        'company_name',
        _companyController.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ اسم الشركة')),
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

  Future<void> _onBaseCurrencyChanged(String? currency) async {
    if (currency == null) {
      return;
    }
    try {
      await widget.service.setSetting('base_currency', currency);
      if (!mounted) {
        return;
      }
      setState(() {
        _baseCurrency = currency;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تغيير العملة الأساسية')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _saveRate(String currency, String text) async {
    final rate = double.tryParse(text.trim());
    if (rate == null || rate <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل سعر صرف صحيحاً أكبر من صفر')),
      );
      return;
    }
    try {
      await widget.service.setExchangeRate(currency, rate);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ سعر الصرف')),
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

  Future<void> _saveTaxRate() async {
    final rate = double.tryParse(_taxRateController.text.trim());
    if (rate == null || rate < 0 || rate > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل نسبة ضريبة بين 0 و 100')),
      );
      return;
    }
    try {
      await widget.service.setTaxRate(rate);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ نسبة الضريبة')),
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

  Future<void> _onDecimalPlacesChanged(int? value) async {
    if (value == null) {
      return;
    }
    try {
      await widget.service.setDecimalPlaces(value);
      if (!mounted) {
        return;
      }
      setState(() {
        _decimalPlaces = value;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ عدد المنازل العشرية')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _saveOpeningCapital() async {
    final value = int.tryParse(_openingCapitalController.text.trim());
    if (value == null || value < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أدخل رأس المال الافتتاحي بالوحدات الصغرى (عدد صحيح)'),
        ),
      );
      return;
    }
    try {
      await widget.service.setOpeningCapitalMinor(value);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ رأس المال الافتتاحي')),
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

  Future<void> _exportBackup() async {
    setState(() {
      _busy = true;
    });
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = await BackupService(
        widget.database,
      ).exportToDirectory(dir);
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تم إنشاء النسخة الاحتياطية'),
          content: Text('حُفظت النسخة في:\n${file.path}'),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('حسناً'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _importBackup() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['db'],
    );
    final path = result?.files.single.path;
    if (path == null) {
      return;
    }
    if (!mounted) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('استيراد نسخة احتياطية'),
        content: const Text(
          'سيتم استبدال جميع البيانات الحالية ببيانات النسخة الاحتياطية المختارة. هل أنت متأكد؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('استيراد'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    setState(() {
      _busy = true;
    });
    try {
      // importFrom closes the database, replaces its file and reopens
      // it internally; no manual close/open here.
      await BackupService(widget.database).importFrom(File(path));
      widget.onDatabaseChanged();
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم استيراد النسخة الاحتياطية')),
      );
      await _load();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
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
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.page),
                  children: [
                    Text(
                      'بيانات الشركة',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _companyController,
                            decoration: const InputDecoration(
                              labelText: 'اسم الشركة',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.gap),
                        FilledButton(
                          onPressed: _saveCompanyName,
                          child: const Text('حفظ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.section),
                    Text(
                      'العملة',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.card),
                    DropdownButtonFormField<String>(
                      initialValue: _baseCurrency,
                      decoration: const InputDecoration(
                        labelText: 'العملة الأساسية',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'SAR',
                          child: Text('ريال سعودي (SAR)'),
                        ),
                        DropdownMenuItem(
                          value: 'YER',
                          child: Text('ريال يمني (YER)'),
                        ),
                        DropdownMenuItem(
                          value: 'USD',
                          child: Text('دولار (USD)'),
                        ),
                      ],
                      onChanged: _onBaseCurrencyChanged,
                    ),
                    const SizedBox(height: AppSpacing.card),
                    const Text(
                      'أسعار الصرف الافتراضية أولية — تحقق منها قبل الاعتماد عليها في الفواتير.',
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _yerRateController,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'سعر صرف الريال اليمني (YER)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.gap),
                        FilledButton(
                          onPressed: () => _saveRate(
                            'YER',
                            _yerRateController.text,
                          ),
                          child: const Text('حفظ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _usdRateController,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'سعر صرف الدولار (USD)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.gap),
                        FilledButton(
                          onPressed: () => _saveRate(
                            'USD',
                            _usdRateController.text,
                          ),
                          child: const Text('حفظ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.section),
                    Text(
                      'الضريبة والعرض',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _taxRateController,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'نسبة الضريبة % (0–100)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.gap),
                        FilledButton(
                          onPressed: _saveTaxRate,
                          child: const Text('حفظ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.card),
                    DropdownButtonFormField<int>(
                      initialValue: _decimalPlaces,
                      decoration: const InputDecoration(
                        labelText: 'عدد المنازل العشرية في العرض',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('0')),
                        DropdownMenuItem(value: 1, child: Text('1')),
                        DropdownMenuItem(value: 2, child: Text('2')),
                        DropdownMenuItem(value: 3, child: Text('3')),
                        DropdownMenuItem(value: 4, child: Text('4')),
                      ],
                      onChanged: _onDecimalPlacesChanged,
                    ),
                    const SizedBox(height: AppSpacing.section),
                    Text(
                      'رأس المال',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _openingCapitalController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText:
                                  'رأس المال الافتتاحي (بالوحدات الصغرى)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.gap),
                        FilledButton(
                          onPressed: _saveOpeningCapital,
                          child: const Text('حفظ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.section),
                    Text(
                      'النسخ الاحتياطي',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.card),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _exportBackup,
                            icon: const Icon(Icons.backup_outlined),
                            label: const Text('تصدير نسخة احتياطية'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.gap),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _busy ? null : _importBackup,
                            icon: const Icon(Icons.restore_outlined),
                            label: const Text('استيراد نسخة'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.section),
                    if (appSession.can('users.manage')) ...[
                      Text(
                        'المستخدمون والصلاحيات',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.card),
                      ListTile(
                        leading: const Icon(Icons.manage_accounts_outlined),
                        title: const Text('المستخدمون والصلاحيات'),
                        subtitle: const Text('إضافة مستخدمين وتغيير الأدوار'),
                        trailing: const Icon(Icons.chevron_left),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (context) => UsersScreen(
                                service: widget.service,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: AppSpacing.section),
                    ],
                    Text(
                      'حول التطبيق',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.gap),
                    const Text(
                      'النظام المحاسبي — المرحلة 1: الأصناف والوحدات والدفعات، العملاء والموردون، فواتير البيع والشراء والمرتجعات، الدفعات، التحويلات بين المستودعات، عرض المخزون، النسخ الاحتياطي، والإعدادات. المرحلة 2: الصندوق والبنوك والشيكات والتحصيل وأعمار الديون والمستخدمون والصلاحيات. المرحلة 3: إعادة التصميم والتقارير المالية والضريبة والتصدير. يعمل دون إنترنت.',
                    ),
                    const SizedBox(height: AppSpacing.card),
                    const Text(
                      'برمجة عز الدين منصور',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: AppSpacing.gap),
                    const SelectableText('الاسم: عز الدين منصور'),
                    const SelectableText(
                      'البريد: Ezzaldeenmansour22@gmail.com',
                    ),
                    const SelectableText('الهاتف: 770642229'),
                    const SelectableText(
                      'GitHub: github.com/ezzaldeenmansour123',
                    ),
                  ],
                ),
    );
  }
}
