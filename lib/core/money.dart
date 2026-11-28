// أدوات المال والكميات — Dart خالص، بلا أي اعتماد على Flutter.
// القاعدة: كل مبلغ يُخزَّن بوحدات العملة الصغرى (هللة/فلس) كعدد صحيح
// (المبلغ × 100)، وكل كمية بالوحدات الأساسية للصنف.

/// أدوات تحويل المبالغ وتنسيقها للعرض العربي.
class Money {
  const Money._();

  /// تحويل مبلغ عشري إلى وحدات صغرى (مثال: 12.5 → 1250).
  static int toMinor(double amount) => (amount * 100).round();

  /// تحويل وحدات صغرى إلى مبلغ عشري (مثال: 1250 → 12.5).
  static double fromMinor(int minor) => minor / 100.0;

  /// تحويل مبلغ بوحدات صغرى من عملته إلى العملة الأساسية باستخدام سعر
  /// الصرف (كم وحدة من العملة الأساسية تشتريها وحدة واحدة من العملة).
  static int toBaseMinor(int amountMinor, double exchangeRate) =>
      (amountMinor * exchangeRate).round();

  /// تنسيق مبلغ بالوحدات الصغرى، مثال: 125050 مع 'SAR' →
  /// "1,250.50 ر.س".
  static String format(int minor, String currency) {
    final String symbol;
    switch (currency) {
      case 'SAR':
        symbol = 'ر.س';
      case 'YER':
        symbol = 'ر.ي';
      case 'USD':
        symbol = r'$';
      default:
        symbol = currency;
    }
    final bool negative = minor < 0;
    final int abs = minor.abs();
    final int whole = abs ~/ 100;
    final int frac = abs % 100;
    final String wholeStr = _groupThousands(whole);
    final String fracStr = frac.toString().padLeft(2, '0');
    return '${negative ? '-' : ''}$wholeStr.$fracStr $symbol';
  }

  /// تنسيق كمية: 2.0 → "2"، و2.5 → "2.5"، و1.2345 → "1.234".
  static String formatQty(double qty) {
    if (qty == qty.truncateToDouble()) {
      return qty.truncate().toString();
    }
    final String fixed = qty.toStringAsFixed(3);
    return fixed
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }

  static String _groupThousands(int value) {
    final String digits = value.toString();
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        out.write(',');
      }
      out.write(digits[i]);
    }
    return out.toString();
  }
}
