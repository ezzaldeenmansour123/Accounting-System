// رقم التعريف الشخصي (PIN) — Dart خالص، بلا أي حزمة خارجية وبلا
// اعتماد على Flutter.
// التخزين: ملح عشوائي + تجزئة متكررة (FNV-1a 64-bit)؛ لا يُخزَّن
// الـ PIN نفسه أبداً، بل pin_hash وpin_salt فقط.

import 'dart:convert';
import 'dart:math';

/// عدد جولات التجزئة المتكررة.
const int pinHashRounds = 2000;

/// قناع 64 بت للحساب بعدّاد غير موقّع.
final BigInt _mask64 = (BigInt.one << 64) - BigInt.one;

/// أساس FNV-1a 64-bit.
final BigInt _fnvOffsetBasis =
    BigInt.parse('14695981039346656037');

/// عدد FNV-1a الأولي 64-bit.
final BigInt _fnvPrime = BigInt.parse('1099511628211');

/// جولة واحدة من FNV-1a 64-bit على بايتات [input]، تُرجع التجزئة
/// كسلسلة سداسية عشرية صغيرة (16 خانة).
String _fnv1a64Hex(List<int> input) {
  BigInt hash = _fnvOffsetBasis;
  for (final int byte in input) {
    hash = hash ^ BigInt.from(byte);
    hash = (hash * _fnvPrime) & _mask64;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

/// ملح عشوائي آمن تشفيرياً كسلسلة سداسية عشرية.
///
/// [length] هو عدد الخانات السداسية عشرية (الافتراضي 16 خانة =
/// 64 بت من العشوائية).
String generateSalt([int length = 16]) {
  if (length <= 0) {
    throw ArgumentError('Salt length must be positive');
  }
  final Random random = Random.secure();
  final int byteCount = (length + 1) ~/ 2;
  final List<int> bytes =
      List<int>.generate(byteCount, (_) => random.nextInt(256));
  final String hex = bytes
      .map((int b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return hex.substring(0, length);
}

/// تجزئة [pin] مع [salt]: FNV-1a 64-bit على بايتات UTF-8 الخاصة
/// بـ (salt + pin)، مكررة [pinHashRounds] جولة، وفي كل جولة تُغذَّى
/// السلسلة السداسية عشرية الناتجة من الجولة السابقة.
/// الناتج سلسلة سداسية عشرية صغيرة (16 خانة)، حتمية لنفس المدخلات.
/// لا تفترض هذه الدالة أن الـ PIN صالح — التحقق من الصيغة مسؤولية
/// [validatePin]، ويستدعيها مكان الإدخال.
String hashPin(String pin, String salt) {
  String current = salt + pin;
  String hex = '';
  for (int round = 0; round < pinHashRounds; round++) {
    hex = _fnv1a64Hex(utf8.encode(current));
    current = hex;
  }
  return hex;
}

/// التحقق من [pin] مقابل [salt] و[hash] المخزّنين.
/// المقارنة ثابتة الزمن تقريباً (تمر على كل الخانات دائماً) حتى لا
/// يُسرَّب موضع أول اختلاف.
bool verifyPin(String pin, String salt, String hash) {
  final String computed = hashPin(pin, salt);
  if (computed.length != hash.length) {
    return false;
  }
  int diff = 0;
  for (int i = 0; i < computed.length; i++) {
    diff |= computed.codeUnitAt(i) ^ hash.codeUnitAt(i);
  }
  return diff == 0;
}

/// التحقق من صيغة الـ PIN: من 4 إلى 6 أرقام ASCII فقط.
/// يرمي [ArgumentError] عند أي صيغة أخرى.
void validatePin(String pin) {
  if (!RegExp(r'^[0-9]{4,6}$').hasMatch(pin)) {
    throw ArgumentError('PIN must be 4 to 6 ASCII digits');
  }
}
