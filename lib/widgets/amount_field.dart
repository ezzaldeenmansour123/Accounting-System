import 'package:flutter/material.dart';

import '../core/money.dart';

/// A text field for money amounts. The user types a decimal amount
/// (for example 12.50) and [onMinorChanged] receives the value in minor
/// units via [Money.toMinor].
class AmountField extends StatefulWidget {
  const AmountField({
    super.key,
    required this.label,
    this.initialMinor = 0,
    required this.onMinorChanged,
    this.validator,
    this.enabled = true,
  });

  final String label;
  final int initialMinor;
  final ValueChanged<int> onMinorChanged;
  final FormFieldValidator<String>? validator;
  final bool enabled;

  @override
  State<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<AmountField> {
  late final TextEditingController _controller;

  static String _minorToText(int minor) {
    if (minor == 0) {
      return '';
    }
    final value = minor / 100;
    if (value.truncateToDouble() == value) {
      return value.toInt().toString();
    }
    return value.toString();
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _minorToText(widget.initialMinor));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: _controller,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
      ),
      validator: widget.validator,
      onChanged: (text) {
        final value = double.tryParse(text.trim()) ?? 0;
        widget.onMinorChanged(Money.toMinor(value));
      },
    );
  }
}
