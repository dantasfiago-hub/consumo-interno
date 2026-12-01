import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:consumo_interno/core/formatting/search.dart';
import 'package:consumo_interno/core/widgets/common.dart';
import 'package:consumo_interno/features/consumption/domain/consumption.dart';
import 'package:consumo_interno/features/exports/domain/export.dart';

void main() {
  test('Busca ignora acentos e maiúsculas', () {
    expect(normalizeSearch('Maçã Verde'), 'maca verde');
    expect(normalizeSearch('PÃO DE QUEIJO'), 'pao de queijo');
    expect(normalizeSearch('maca'), 'maca');
    expect(
      normalizeSearch('1001 Maçã').contains(normalizeSearch('MACA')),
      true,
    );
  });

  test('Mensagens de erro não exibem prefixos técnicos', () {
    expect(
      friendlyError(StateError('Produto indisponível.')),
      'Produto indisponível.',
    );
    expect(
      friendlyError(const FormatException('Valor inválido.')),
      'Valor inválido.',
    );
    expect(friendlyError(Exception('Falhou')), 'Falhou');
    expect(friendlyError(TimeoutException('x')), contains('Tempo esgotado'));
  });

  Consumption sample(String sector, int total) => Consumption(
    id: 'c1',
    date: '2026-10-05',
    createdAt: '2026-10-05T12:00:00Z',
    operatorName: sector,
    sector: sector,
    note: '',
    items: [
      ConsumptionItem(
        id: 'i1',
        productId: 'p1',
        code: '000125',
        description: 'Produto',
        unit: 'UN',
        amount: 3000,
        totalCents: total,
      ),
    ],
  );

  test('Cozinha e Padaria aceitam item sem valor; Horti Fruti exige valor', () {
    validateConsumption(sample('cozinha', 0));
    validateConsumption(sample('padaria', 0));
    validateConsumption(sample('cozinha', 250));
    validateConsumption(sample('hortifruti', 250));
    expect(
      () => validateConsumption(sample('hortifruti', 0)),
      throwsFormatException,
    );
    expect(
      () => validateConsumption(sample('padaria', -1)),
      throwsFormatException,
    );
  });

  test(
    'Preço unitário é zero quando não há valor e continua exigindo quantidade',
    () {
      expect(unitPrice4(BigInt.zero, BigInt.from(3000)), BigInt.zero);
      expect(() => unitPrice4(BigInt.zero, BigInt.zero), throwsFormatException);
      expect(
        () => unitPrice4(BigInt.from(-1), BigInt.one),
        throwsFormatException,
      );
    },
  );
}
