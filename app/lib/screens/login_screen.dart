import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/accounting_service.dart';
import '../core/permissions.dart';
import '../widgets/data_helpers.dart';
import '../widgets/search_picker.dart';
import '../core/theme.dart';

/// Login gate.
///
/// Two modes, decided on init by [AccountingService.anyUserHasPin]:
/// * no PIN set yet (first run) — set a PIN for the seeded admin user
///   and log in as them automatically;
/// * PIN set — pick a user, enter the PIN on a numeric keypad.
///
/// No fake data and no hardcoded PIN anywhere.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.service,
    required this.onLoggedIn,
  });

  final AccountingService service;
  final VoidCallback onLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _loading = true;
  String? _error;
  bool _firstRun = false;
  List<Map<String, Object?>> _users = [];
  Map<String, Object?>? _selectedUser;
  String _pin = '';
  String? _pinError;
  bool _verifying = false;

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
      final hasPin = await widget.service.anyUserHasPin();
      final users = await widget.service.listUsers();
      if (!mounted) {
        return;
      }
      setState(() {
        _firstRun = !hasPin;
        _users = users;
        _selectedUser = users.isEmpty ? null : users.first;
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

  Map<String, Object?>? get _adminUser {
    for (final user in _users) {
      if (rowStr(user, ['role']) == 'admin') {
        return user;
      }
    }
    return _users.isEmpty ? null : _users.first;
  }

  void _onDigit(String digit) {
    if (_pin.length >= 6 || _verifying) {
      return;
    }
    setState(() {
      _pin += digit;
      _pinError = null;
    });
  }

  void _onBackspace() {
    if (_pin.isEmpty || _verifying) {
      return;
    }
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _pinError = null;
    });
  }

  Future<void> _verify() async {
    final userId = rowId(_selectedUser ?? <String, Object?>{});
    if (userId == null) {
      setState(() => _pinError = 'اختر المستخدم أولاً');
      return;
    }
    if (_pin.length < 4) {
      setState(() => _pinError = 'الرقم السري من 4 إلى 6 أرقام');
      return;
    }
    setState(() {
      _verifying = true;
      _pinError = null;
    });
    try {
      final user = await widget.service.verifyUserPin(
        userId: userId,
        pin: _pin,
      );
      if (!mounted) {
        return;
      }
      if (user == null) {
        setState(() {
          _verifying = false;
          _pin = '';
          _pinError = 'رقم سري غير صحيح';
        });
        return;
      }
      appSession.login(user);
      widget.service.setActor(user.name);
      widget.onLoggedIn();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _verifying = false;
        _pin = '';
        _pinError = e.toString();
      });
    }
  }

  Future<void> _pickUser() async {
    final picked = await SearchPicker.show(
      context: context,
      title: 'اختر المستخدم',
      searchHint: 'ابحث بالاسم…',
      search: (query) async {
        final q = query.trim();
        if (q.isEmpty) {
          return _users;
        }
        return _users
            .where((u) => rowStr(u, ['name']).startsWith(q))
            .toList();
      },
      subtitleKeys: const ['role'],
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedUser = picked;
        _pin = '';
        _pinError = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('النظام المحاسبي')),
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
              : _firstRun
                  ? _FirstRunSetup(
                      service: widget.service,
                      adminUser: _adminUser,
                      onLoggedIn: (user) {
                        appSession.login(user);
                        widget.service.setActor(user.name);
                        widget.onLoggedIn();
                      },
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(AppSpacing.section),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.account_circle_outlined,
                            size: 72,
                            color: AppColors.primary,
                          ),
                          const SizedBox(height: AppSpacing.page),
                          Text(
                            'تسجيل الدخول',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: AppSpacing.section),
                          InkWell(
                            onTap: _pickUser,
                            borderRadius: BorderRadius.circular(4),
                            child: InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'المستخدم',
                                border: OutlineInputBorder(),
                                suffixIcon: Icon(Icons.search),
                              ),
                              child: Text(
                                _selectedUser == null
                                    ? 'اختر المستخدم'
                                    : '${rowStr(_selectedUser!, ['name'])} — ${rowStr(_selectedUser!, ['role'])}',
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.section),
                          _PinDots(pinLength: _pin.length),
                          if (_pinError != null) ...[
                            const SizedBox(height: AppSpacing.card),
                            Text(
                              _pinError!,
                              style: const TextStyle(color: AppColors.danger),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.section),
                          _PinKeypad(
                            onDigit: _onDigit,
                            onBackspace: _onBackspace,
                            enabled: !_verifying,
                          ),
                          const SizedBox(height: AppSpacing.section),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed:
                                  _verifying || _pin.length < 4 ? null : _verify,
                              child: _verifying
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('دخول'),
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }
}

class _PinDots extends StatelessWidget {
  const _PinDots({required this.pinLength});

  final int pinLength;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(6, (index) {
        final filled = index < pinLength;
        return Container(
          width: 16,
          height: 16,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filled
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
            border: Border.all(
              color: Theme.of(context).colorScheme.primary,
              width: 2,
            ),
          ),
        );
      }),
    );
  }
}

class _PinKeypad extends StatelessWidget {
  const _PinKeypad({
    required this.onDigit,
    required this.onBackspace,
    required this.enabled,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    Widget key(String label, {VoidCallback? onTap, IconData? icon}) {
      return SizedBox(
        width: 72,
        height: 56,
        child: FilledButton.tonal(
          onPressed: enabled ? onTap : null,
          child: icon != null
              ? Icon(icon)
              : Text(label, style: const TextStyle(fontSize: 22)),
        ),
      );
    }

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('1', onTap: () => onDigit('1')),
            const SizedBox(width: AppSpacing.card),
            key('2', onTap: () => onDigit('2')),
            const SizedBox(width: AppSpacing.card),
            key('3', onTap: () => onDigit('3')),
          ],
        ),
        const SizedBox(height: AppSpacing.card),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('4', onTap: () => onDigit('4')),
            const SizedBox(width: AppSpacing.card),
            key('5', onTap: () => onDigit('5')),
            const SizedBox(width: AppSpacing.card),
            key('6', onTap: () => onDigit('6')),
          ],
        ),
        const SizedBox(height: AppSpacing.card),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('7', onTap: () => onDigit('7')),
            const SizedBox(width: AppSpacing.card),
            key('8', onTap: () => onDigit('8')),
            const SizedBox(width: AppSpacing.card),
            key('9', onTap: () => onDigit('9')),
          ],
        ),
        const SizedBox(height: AppSpacing.card),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 72),
            const SizedBox(width: AppSpacing.card),
            key('0', onTap: () => onDigit('0')),
            const SizedBox(width: AppSpacing.card),
            key(
              '',
              icon: Icons.backspace_outlined,
              onTap: onBackspace,
            ),
          ],
        ),
      ],
    );
  }
}

/// First-run setup: no PIN exists yet, so the seeded admin sets one.
class _FirstRunSetup extends StatefulWidget {
  const _FirstRunSetup({
    required this.service,
    required this.adminUser,
    required this.onLoggedIn,
  });

  final AccountingService service;
  final Map<String, Object?>? adminUser;
  final ValueChanged<AppUser> onLoggedIn;

  @override
  State<_FirstRunSetup> createState() => _FirstRunSetupState();
}

class _FirstRunSetupState extends State<_FirstRunSetup> {
  final _formKey = GlobalKey<FormState>();
  final _pinController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    _confirmController.dispose();
    super.dispose();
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

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_pinController.text != _confirmController.text) {
      setState(() => _error = 'الرقمان غير متطابقين');
      return;
    }
    final adminId = rowId(widget.adminUser ?? <String, Object?>{});
    if (adminId == null) {
      setState(() => _error = 'لا يوجد مستخدم مدير في النظام');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.setUserPin(adminId, _pinController.text);
      final user = await widget.service.verifyUserPin(
        userId: adminId,
        pin: _pinController.text,
      );
      if (!mounted) {
        return;
      }
      if (user == null) {
        setState(() {
          _saving = false;
          _error = 'تعذر تأكيد الرقم السري بعد حفظه';
        });
        return;
      }
      widget.onLoggedIn(user);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final adminName = widget.adminUser == null
        ? 'المدير'
        : rowStr(widget.adminUser!, ['name']);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.section),
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            const Icon(
              Icons.lock_outlined,
              size: 72,
              color: AppColors.primary,
            ),
            const SizedBox(height: AppSpacing.page),
            Text(
              'الإعداد الأول',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.gap),
            Text(
              'عيّن رقماً سرياً لحساب المدير ($adminName) — من 4 إلى 6 أرقام، وسيُطلب عند كل دخول.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.section),
            TextFormField(
              controller: _pinController,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'الرقم السري',
                border: OutlineInputBorder(),
                counterText: '',
              ),
              validator: _pinValidator,
            ),
            const SizedBox(height: AppSpacing.card),
            TextFormField(
              controller: _confirmController,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'تأكيد الرقم السري',
                border: OutlineInputBorder(),
                counterText: '',
              ),
              validator: _pinValidator,
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.card),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
            const SizedBox(height: AppSpacing.section),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('حفظ الرقم السري والدخول'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
