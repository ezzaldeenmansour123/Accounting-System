import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/accounting_service.dart';
import '../core/permissions.dart';
import '../widgets/data_helpers.dart';
import '../widgets/empty_state.dart';
import '../core/theme.dart';

/// Users and roles: list, add user (name + role + PIN),
/// change role, reset PIN. Requires 'users.manage'.
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key, required this.service});

  final AccountingService service;

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _users = [];

  static const List<(String, String)> _roles = [
    ('admin', 'مدير'),
    ('accountant', 'محاسب'),
    ('cashier', 'أمين صندوق'),
    ('viewer', 'مشاهد'),
  ];

  String _roleLabel(String role) {
    for (final (value, label) in _roles) {
      if (value == role) {
        return label;
      }
    }
    return role;
  }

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
      final users = await widget.service.listUsers();
      if (!mounted) {
        return;
      }
      setState(() {
        _users = users;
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

  String? _pinValidator(String? value) {
    final pin = value ?? '';
    if (pin.length < 4 || pin.length > 6) {
      return 'الرقم السري من 4 إلى 6 أرقام';
    }
    if (int.tryParse(pin) == null) {
      return 'أرقام فقط';
    }
    return null;
  }

  Future<void> _showAddDialog() async {
    final nameController = TextEditingController();
    final pinController = TextEditingController();
    var role = 'cashier';
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إضافة مستخدم'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'الاسم',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      value == null || value.trim().isEmpty
                          ? 'أدخل الاسم'
                          : null,
                ),
                const SizedBox(height: AppSpacing.card),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(
                    labelText: 'الدور',
                    border: OutlineInputBorder(),
                  ),
                  items: _roles
                      .map(
                        (r) => DropdownMenuItem<String>(
                          value: r.$1,
                          child: Text(r.$2),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      role = value;
                    }
                  },
                ),
                const SizedBox(height: AppSpacing.card),
                TextFormField(
                  controller: pinController,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'الرقم السري (4–6 أرقام)',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                  validator: _pinValidator,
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
    final name = nameController.text.trim();
    final pin = pinController.text;
    nameController.dispose();
    pinController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.createUser(
        name: name,
        role: role,
        pin: pin,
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

  Future<void> _changeRole(Map<String, Object?> user) async {
    final userId = rowId(user);
    if (userId == null) {
      return;
    }
    var role = rowStr(user, ['role'], 'viewer');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('تغيير دور ${rowStr(user, ['name'])}'),
        content: DropdownButtonFormField<String>(
          initialValue: _roles.any((r) => r.$1 == role) ? role : 'viewer',
          decoration: const InputDecoration(
            labelText: 'الدور',
            border: OutlineInputBorder(),
          ),
          items: _roles
              .map(
                (r) => DropdownMenuItem<String>(
                  value: r.$1,
                  child: Text(r.$2),
                ),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) {
              role = value;
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (saved != true) {
      return;
    }
    try {
      await widget.service.updateUserRole(userId, role);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _resetPin(Map<String, Object?> user) async {
    final userId = rowId(user);
    if (userId == null) {
      return;
    }
    final pinController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('إعادة تعيين الرقم السري لـ ${rowStr(user, ['name'])}'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: pinController,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'الرقم السري الجديد (4–6 أرقام)',
              border: OutlineInputBorder(),
              counterText: '',
            ),
            validator: _pinValidator,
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
    final pin = pinController.text;
    pinController.dispose();
    if (saved != true) {
      return;
    }
    try {
      await widget.service.setUserPin(userId, pin);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت إعادة تعيين الرقم السري')),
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
    if (!appSession.can('users.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('المستخدمون والصلاحيات')),
        body: const EmptyState(
          message: 'لا تملك صلاحية',
          icon: Icons.lock_outlined,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('المستخدمون والصلاحيات')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add),
        label: const Text('إضافة مستخدم'),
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
              : _users.isEmpty
                  ? const EmptyState(message: 'لا توجد بيانات بعد')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        itemCount: _users.length,
                        itemBuilder: (context, index) {
                          final user = _users[index];
                          return ListTile(
                            leading: const Icon(Icons.person_outlined),
                            title: Text(rowStr(user, ['name'])),
                            subtitle: Text(
                              _roleLabel(rowStr(user, ['role'])),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'role') {
                                  _changeRole(user);
                                } else if (action == 'pin') {
                                  _resetPin(user);
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'role',
                                  child: Text('تغيير الدور'),
                                ),
                                PopupMenuItem(
                                  value: 'pin',
                                  child: Text('إعادة تعيين الرقم السري'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
