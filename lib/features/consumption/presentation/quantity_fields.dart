import 'package:flutter/material.dart';

import '../../../core/formatting/sum_expression.dart';
import 'sum_number_field.dart';

/// Separate integer sums; persistence still uses thousandths of a unit/kg.
class QuantityFields extends StatefulWidget {
  final String unit;
  final TextEditingController whole, grams;
  final FocusNode? wholeFocusNode;
  const QuantityFields({
    super.key,
    required this.unit,
    required this.whole,
    required this.grams,
    this.wholeFocusNode,
  });

  @override
  State<QuantityFields> createState() => _QuantityFieldsState();
}

class _QuantityFieldsState extends State<QuantityFields> {
  final _kilogramsFocus = FocusNode();
  final _gramsFocus = FocusNode();
  String get unit => widget.unit;
  TextEditingController get whole => widget.whole;
  TextEditingController get grams => widget.grams;
  FocusNode get _wholeFocus => widget.wholeFocusNode ?? _kilogramsFocus;

  @override
  void initState() {
    super.initState();
    _kilogramsFocus.addListener(_onKilogramsFocusChanged);
    widget.wholeFocusNode?.addListener(_onKilogramsFocusChanged);
    _gramsFocus.addListener(_onGramsFocusChanged);
  }

  @override
  void didUpdateWidget(covariant QuantityFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.wholeFocusNode != widget.wholeFocusNode) {
      oldWidget.wholeFocusNode?.removeListener(_onKilogramsFocusChanged);
      widget.wholeFocusNode?.addListener(_onKilogramsFocusChanged);
    }
  }

  void _onKilogramsFocusChanged() {
    if (!_wholeFocus.hasFocus) _normalizeWeight();
  }

  void _onGramsFocusChanged() {
    if (!_gramsFocus.hasFocus) _normalizeWeight();
  }

  void _write(TextEditingController controller, int number) {
    final text = number.toString();
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _setWeight(int total) {
    _write(whole, total ~/ 1000);
    _write(grams, total % 1000);
  }

  void _normalizeWeight() {
    if (unit != 'KG') return;
    try {
      final g = parseSumScaled(
        grams.text.trim().isEmpty ? '0' : grams.text,
        0,
        allowZero: true,
      );
      if (g < 1000 && !RegExp(r'[,.]').hasMatch(whole.text)) return;
      final parts = normalizeSumWeightParts(whole.text, grams.text);
      _setWeight(parts.kilograms * 1000 + parts.grams);
    } on FormatException {
      // Keep incomplete/invalid expressions for correction.
    }
  }

  int? _weight() {
    try {
      final parts = normalizeSumWeightParts(whole.text, grams.text);
      return parts.kilograms * 1000 + parts.grams;
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    widget.wholeFocusNode?.removeListener(_onKilogramsFocusChanged);
    _kilogramsFocus.removeListener(_onKilogramsFocusChanged);
    _kilogramsFocus.dispose();
    _gramsFocus.removeListener(_onGramsFocusChanged);
    _gramsFocus.dispose();
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label,
    String id,
    int maximum,
    String suffix, {
    FocusNode? focusNode,
  }) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: controller,
    builder: (context, value, _) {
      final isKilograms = id == 'quantity-kg';
      final isGrams = id == 'quantity-grams';
      final decimals = isKilograms ? 3 : 0;
      final fieldMaximum = isKilograms ? 999999999999 : maximum;
      int? number;
      try {
        number = parseSumScaled(
          value.text.trim().isEmpty ? '0' : value.text,
          decimals,
          allowZero: true,
          maximum: fieldMaximum,
        );
      } on FormatException {
        // Do not discard an unfinished/invalid expression when stepping.
      }
      final weight = isGrams || isKilograms ? _weight() : null;
      void step(int delta) {
        if (isGrams || isKilograms) {
          // Read again: losing focus may already have normalized the fields.
          final current = _weight();
          final increment = isKilograms ? delta * 1000 : delta;
          if (current == null ||
              current + increment < 0 ||
              current + increment > 999999999999) {
            return;
          }
          _setWeight(current + increment);
          return;
        }
        if (number == null) return;
        final next = (number + delta).clamp(0, maximum).toString();
        controller.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            key: ValueKey('$id-minus'),
            tooltip: 'Diminuir $label',
            onPressed:
                (isKilograms
                    ? weight == null || weight < 1000
                    : isGrams
                    ? weight == null || weight <= 0
                    : number == null || number <= 0)
                ? null
                : () => step(-1),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Expanded(
            child: SumNumberField(
              key: ValueKey(id),
              controller: controller,
              label: label,
              decimals: decimals,
              maximum: fieldMaximum,
              focusNode: isGrams
                  ? _gramsFocus
                  : isKilograms
                  ? _wholeFocus
                  : focusNode,
              onSubmitted: isGrams || isKilograms
                  ? (_) => _normalizeWeight()
                  : null,
              format: (n) {
                if (isKilograms) {
                  final fraction = (n % 1000).toString().padLeft(3, '0');
                  final trimmedFraction = fraction.replaceFirst(
                    RegExp(r'0+$'),
                    '',
                  );
                  return '${n ~/ 1000}${trimmedFraction.isEmpty ? '' : ',$trimmedFraction'} kg';
                }
                if (!isGrams) return '$n $suffix';
                final parts = _weight();
                if (parts == null) {
                  return 'Complete o peso para ver o resultado.';
                }
                return '${parts ~/ 1000} kg e ${parts % 1000} g';
              },
            ),
          ),
          IconButton(
            key: ValueKey('$id-plus'),
            tooltip: 'Aumentar $label',
            onPressed: isGrams || isKilograms
                ? (weight == null || weight >= 999999999999
                      ? null
                      : () => step(1))
                : number == null || number >= maximum
                ? null
                : () => step(1),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([whole, grams]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _field(
          whole,
          unit == 'KG' ? 'Quilogramas (kg)' : 'Quantidade (UN)',
          unit == 'KG' ? 'quantity-kg' : 'quantity-units',
          999999999,
          unit == 'KG' ? 'kg' : 'UN',
          focusNode: widget.wholeFocusNode,
        ),
        if (unit == 'KG') ...[
          const SizedBox(height: 12),
          _field(grams, 'Gramas (g)', 'quantity-grams', 999999999999, 'g'),
          const SizedBox(height: 8),
          const Text(
            'Ex.: kg 2+1 e gramas 200+150 = 3 kg e 350 g. '
            'Também aceite kg com decimal, como 1,5 ou 1.5 (1 kg e 500 g). '
            'Use até três casas; acima de 999 g, o excedente também vira kg '
            'ao sair do campo. O resultado aparece enquanto você digita.',
          ),
        ],
      ],
    ),
  );
}
