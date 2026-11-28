// الصلاحيات والأدوار والجلسة — Dart خالص، بلا أي اعتماد على Flutter.
// سلاسل الصلاحيات هنا مطابقة حرفياً لما يُزرع في جدول roles
// (العقد في مهمة المرحلة 2)؛ أي تغيير فيها يجب أن يطابق البذرة.

/// مستخدم مسجَّل دخوله (بلا أي بيانات سرية — لا PIN ولا تجزئة).
class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.role,
  });

  /// رقم المستخدم في جدول users.
  final int id;

  /// اسم المستخدم.
  final String name;

  /// الدور: admin أو accountant أو cashier أو viewer.
  final String role;
}

/// صلاحيات كل دور. '*' تعني كل الصلاحيات (المدير فقط).
/// المفاتيح الصالحة هي الواردة هنا، إضافة إلى items.manage
/// وusers.manage وsettings.manage (للمدير فقط عبر '*').
const Map<String, Set<String>> rolePermissions =
    <String, Set<String>>{
  'admin': <String>{'*'},
  'accountant': <String>{
    'sales.view',
    'sales.create',
    'sales.return',
    'purchases.view',
    'purchases.create',
    'purchases.return',
    'items.view',
    'stock.view',
    'stock.transfer',
    'customers.view',
    'customers.manage',
    'customers.collect',
    'suppliers.view',
    'suppliers.manage',
    'suppliers.pay',
    'cash.view',
    'cash.manage',
    'cash.transfer',
    'cheques.view',
    'cheques.manage',
    'collections.view',
    'collections.collect',
    'aging.view',
    'reports.view',
    'expenses.view',
    'expenses.manage',
  },
  'cashier': <String>{
    'sales.view',
    'sales.create',
    'customers.view',
    'customers.collect',
    'cash.view',
    'expenses.view',
  },
  'viewer': <String>{
    'sales.view',
    'purchases.view',
    'items.view',
    'stock.view',
    'customers.view',
    'suppliers.view',
    'cash.view',
    'cheques.view',
    'collections.view',
    'aging.view',
    'reports.view',
    'expenses.view',
  },
};

/// صلاحيات دور [role]؛ مجموعة فارغة للأدوار غير المعروفة (بلا رمي).
Set<String> permissionsForRole(String role) {
  return rolePermissions[role] ?? <String>{};
}

/// هل يملك الدور [role] الصلاحية [permission]؟ '*' تعني الكل.
bool roleCan(String role, String permission) {
  final Set<String> permissions = permissionsForRole(role);
  return permissions.contains('*') || permissions.contains(permission);
}

/// جلسة المستخدم الحالي في التطبيق.
class AppSession {
  AppUser? currentUser;

  bool get isLoggedIn => currentUser != null;

  bool get isAdmin => currentUser?.role == 'admin';

  bool can(String permission) =>
      currentUser == null ? false : roleCan(currentUser!.role, permission);

  void login(AppUser user) {
    currentUser = user;
  }

  void logout() {
    currentUser = null;
  }
}

/// الجلسة الوحيدة التي تستخدمها الواجهات.
final AppSession appSession = AppSession();
