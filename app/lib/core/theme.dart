// نظام التصميم الموحد للنظام المحاسبي — المرحلة 3.
//
// كل الألوان والتباعدات مركزية هنا؛ لا ألوان مثبّتة في الشاشات.
// ملاحظة: هذه الألوان مقترحة (أخضر زراعي عميق + عاجي + ذهبي مطفي)
// وبانتظار تأكيد المستخدم — أي تغيير لون يتم من هذا الملف فقط.
import 'package:flutter/material.dart';

/// ألوان الهوية المقترحة (بانتظار تأكيد المستخدم).
class AppColors {
  const AppColors._();

  /// أخضر زراعي عميق — اللون الأساسي.
  static const Color primary = Color(0xFF1B4332);

  /// أخضر أفتح — للتمييز الثانوي.
  static const Color primaryLight = Color(0xFF2D6A4F);

  /// عاجي — خلفية الصفحات.
  static const Color ivory = Color(0xFFFAF6EF);

  /// أبيض — خلفية البطاقات والأسطح.
  static const Color surface = Color(0xFFFFFFFF);

  /// ذهبي مطفي — لمسات التمييز.
  static const Color gold = Color(0xFFC9A227);

  /// ذهبي فاتح — خلفيات تنبيه دافئة.
  static const Color goldLight = Color(0xFFE7D27A);

  /// لون النص الأساسي.
  static const Color ink = Color(0xFF1F2937);

  /// نص ثانوي باهت.
  static const Color muted = Color(0xFF6B7280);

  /// خطر / نقص / رصيد مدين.
  static const Color danger = Color(0xFFB91C1C);

  /// خلفية فاتحة للتنبيهات الحمراء.
  static const Color dangerLight = Color(0xFFFDECEC);

  /// نجاح / رصيد دائن.
  static const Color success = Color(0xFF15803D);

  /// حدود البطاقات والفواصل.
  static const Color border = Color(0xFFE5E0D5);
}

/// التباعدات الموحدة (بالبكسل).
class AppSpacing {
  const AppSpacing._();

  /// حشوة الصفحة.
  static const double page = 16.0;

  /// الفاصل بين الأقسام.
  static const double section = 24.0;

  /// حشوة البطاقة والفاصل المتوسط.
  static const double card = 12.0;

  /// فاصل صغير بين العناصر.
  static const double gap = 8.0;

  /// نصف قطر الزوايا الموحد.
  static const double radius = 12.0;
}

/// عنوان قسم موحد: نص titleMedium + فاصل.
/// يستخدم في كل الشاشات بدل العناوين المتباينة.
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: AppSpacing.gap),
        const Divider(height: 1),
      ],
    );
  }
}

/// الثيم الموحد للتطبيق.
class AppTheme {
  const AppTheme._();

  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: AppColors.primary,
      onPrimary: AppColors.surface,
      secondary: AppColors.primaryLight,
      onSecondary: AppColors.surface,
      tertiary: AppColors.gold,
      surface: AppColors.surface,
      onSurface: AppColors.ink,
      error: AppColors.danger,
      onError: AppColors.surface,
      outline: AppColors.border,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.ivory,
      fontFamily: null,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.ivory,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: AppColors.ink,
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          side: const BorderSide(color: AppColors.border),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: const DividerThemeData(color: AppColors.border),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
        filled: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.card,
          vertical: AppSpacing.card,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.page,
            vertical: AppSpacing.card,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.primary),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.page,
            vertical: AppSpacing.card,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.primary),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.surface,
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: AppColors.ivory,
        selectedIconTheme: IconThemeData(color: AppColors.primary),
        selectedLabelTextStyle: TextStyle(color: AppColors.primary),
        unselectedIconTheme: IconThemeData(color: AppColors.muted),
        unselectedLabelTextStyle: TextStyle(color: AppColors.muted),
        indicatorColor: AppColors.goldLight,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: AppColors.surface,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.muted,
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: AppColors.ivory,
        side: BorderSide(color: AppColors.border),
      ),
      textTheme: const TextTheme(
        titleLarge: TextStyle(
          color: AppColors.ink,
          fontSize: 22,
          fontWeight: FontWeight.bold,
        ),
        titleMedium: TextStyle(
          color: AppColors.ink,
          fontSize: 17,
          fontWeight: FontWeight.bold,
        ),
        titleSmall: TextStyle(
          color: AppColors.ink,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: TextStyle(color: AppColors.ink, fontSize: 16),
        bodyMedium: TextStyle(color: AppColors.ink, fontSize: 14),
        bodySmall: TextStyle(color: AppColors.muted, fontSize: 12),
        labelLarge: TextStyle(color: AppColors.ink, fontSize: 14),
      ),
    );
  }
}
