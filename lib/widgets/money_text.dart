import 'package:flutter/material.dart';

import '../core/money.dart';

/// Shows an amount stored in minor units, formatted for [currency].
class MoneyText extends StatelessWidget {
  const MoneyText({
    super.key,
    required this.minor,
    required this.currency,
    this.style,
  });

  final int minor;
  final String currency;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(
      Money.format(minor, currency),
      style: style,
    );
  }
}
