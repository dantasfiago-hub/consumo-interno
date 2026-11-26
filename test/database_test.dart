import 'dart:convert';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:consumo_interno/infrastructure/local/database.dart';
import 'package:consumo_interno/domain/models.dart';

void main() {
  late LocalDatabase db;
  const p = Product(id: 'p', code: '0001', description: 'Arroz', unit: 'UN');
  Consumption sample() => Consumption(
    id: 'c',
    date: '2026-09-30',
    createdAt: '2026-09-30T00:00:00Z',
    operatorName: 'Ana',
    sector: 'Padaria',
    note: '',
    items: [
      const ConsumptionItem(
        id: 'i',
        productId: 'p',
        code: '0001',
        description: 'Arroz',
        unit: 'UN',
        amount: 3000,
        totalCents: 1350,
      ),
    ],
  );
  setUp(() => db = LocalDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());
  test(
    'Consulta pagina antes de decodificar e mantém ordem e isolamento por setor',
    () async {
      await db.transaction(() async {
        for (var i = 0; i < 120; i++) {
          await db.acceptRemote('consumption', {
            ...sample().toJson(),
            'id': 'c${i.toString().padLeft(3, '0')}',
            'sector': i.isEven ? 'Horti _ Fruti' : 'Cozinha',
          });
        }
        await db.acceptRemote('consumption', {
          ...sample().toJson(),
          'id': 'assigned',
          'sector': 'Cozinha',
          '_sector_id': 'hortifruti',
        });
      });
      final all = await db.consumptions(
        sectorId: 'hortifruti',
        search: 'arroz',
      );
      expect(all, hasLength(61));
      expect(all.every((c) => c.sectorId == 'hortifruti'), isTrue);
      final first = await db.consumptions(
        sectorId: 'hortifruti',
        search: 'arroz',
        limit: 50,
      );
      final last = await db.consumptions(
        sectorId: 'hortifruti',
        search: 'arroz',
        limit: 50,
        offset: 50,
      );
      expect(first, hasLength(50));
      expect(last, hasLength(11));
      expect([...first, ...last].map((c) => c.id), all.map((c) => c.id));
      expect(first.first.id, 'c118');
      expect((await db.consumptions(limit: 1)).single.id, 'c119');
      final kitchen = await db.consumptions(
        sectorId: 'cozinha',
        search: 'arroz',
      );
      expect(kitchen, hasLength(60));
      expect(kitchen.every((c) => c.sectorId == 'cozinha'), isTrue);
      await expectLater(db.consumptions(limit: 0), throwsArgumentError);
      await expectLater(db.consumptions(offset: -1), throwsArgumentError);
      await expectLater(
        db.consumptions(sectorId: 'invalido'),
        throwsArgumentError,
      );
    },
  );
  test(
    'Atualização do SQLite v2 preserva registros e cria índice de histórico',
    () async {
      await db.close();
      db = LocalDatabase(
        NativeDatabase.memory(
          setup: (database) {
            database.execute(
              'CREATE TABLE records(kind TEXT NOT NULL,id TEXT NOT NULL,code TEXT,body TEXT NOT NULL,PRIMARY KEY(kind,id))',
            );
            database.execute(
              'CREATE TABLE incoming(kind TEXT NOT NULL,id TEXT NOT NULL,code TEXT,body TEXT NOT NULL,PRIMARY KEY(kind,id))',
            );
            database
                .execute('INSERT INTO records(kind,id,body) VALUES(?,?,?)', [
                  'consumption',
                  'legacy-v2',
                  jsonEncode(sample().toJson()..['id'] = 'legacy-v2'),
                ]);
            database.execute('PRAGMA user_version=2');
          },
        ),
      );
      expect(
        (await db.consumptions(search: 'arroz', limit: 50)).single.id,
        'legacy-v2',
      );
      final indexes = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type='index' AND name='consumption_history'",
          )
          .get();
      expect(indexes, hasLength(1));
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        4,
      );
      expect(
        (await db
                .customSelect(
                  "SELECT search_text FROM records WHERE kind='consumption' AND id='legacy-v2'",
                )
                .getSingle())
            .read<String>('search_text'),
        contains('arroz'),
      );
    },
  );
  test('Busca do SQLite v3 é preenchida em lotes durante a migração', () async {
    await db.close();
    db = LocalDatabase(
      NativeDatabase.memory(
        setup: (database) {
          database.execute(
            'CREATE TABLE records(kind TEXT NOT NULL,id TEXT NOT NULL,code TEXT,body TEXT NOT NULL,PRIMARY KEY(kind,id))',
          );
          database.execute(
            'CREATE TABLE incoming(kind TEXT NOT NULL,id TEXT NOT NULL,code TEXT,body TEXT NOT NULL,PRIMARY KEY(kind,id))',
          );
          database.execute('INSERT INTO records(kind,id,body) VALUES(?,?,?)', [
            'consumption',
            'legacy-v3',
            jsonEncode(sample().toJson()..['id'] = 'legacy-v3'),
          ]);
          database.execute('PRAGMA user_version=3');
        },
      ),
    );
    expect(
      (await db.consumptions(
        search: 'ARROZ',
        limit: 10,
      )).map((c) => c.id).toList(),
      ['legacy-v3'],
    );
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      4,
    );
    expect(
      (await db
              .customSelect(
                "SELECT search_text FROM records WHERE kind='consumption' AND id='legacy-v3'",
              )
              .getSingle())
          .read<String>('search_text'),
      contains('arroz'),
    );
  });
  test('Busca paginada em 20 mil registros mantém resultado limitado', () async {
    for (var start = 0; start < 20000; start += 500) {
      await db.batch((batch) {
        final end = (start + 500).clamp(0, 20000);
        for (var i = start; i < end; i++) {
          final id = 'large-${i.toString().padLeft(5, '0')}';
          final body = {
            'id': id,
            'date': '2026-09-30',
            'created_at': '2026-09-30T00:00:00Z',
            'operator': 'Ana',
            'sector': 'Padaria',
            'note': '',
            'status': 'confirmed',
            'version': 1,
            'items': [
              {
                'id': 'item-$i',
                'product_id': 'product-$i',
                'code': '0001',
                'description': i == 19999 ? 'Marcador raro' : 'Arroz',
                'unit': 'UN',
                'amount': 1000,
                'total_cents': 100,
              },
            ],
          };
          batch.customStatement(
            'INSERT INTO records(kind,id,body,search_text) VALUES(?,?,?,?)',
            [
              'consumption',
              id,
              jsonEncode(body),
              id == 'large-19999'
                  ? '2026-09-30 30/09/2026 ana padaria arroz marcador raro 0001'
                  : '2026-09-30 30/09/2026 ana padaria arroz 0001',
            ],
          );
        }
      });
    }
    final watch = Stopwatch()..start();
    final result = await db.consumptions(search: 'marcador raro', limit: 51);
    watch.stop();
    expect(result.map((c) => c.id), ['large-19999']);
    expect(result.length, lessThanOrEqualTo(51));
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
  test('Busca ignora acentos e cobre data, operador, setor e código', () async {
    final body = sample().toJson()
      ..['id'] = 'searchable'
      ..['date'] = '2026-09-30'
      ..['operator'] = 'André'
      ..['sector'] = 'Horti Fruti'
      ..['_sector_id'] = 'hortifruti'
      ..['items'] = [
        sample().items.single.toJson()
          ..['code'] = '00042'
          ..['description'] = 'Açúcar',
      ];
    await db.acceptRemote('consumption', body);

    for (final term in [
      'acucar',
      'ANDRE',
      'horti fruti',
      '30/09/2026',
      '00042',
    ]) {
      expect(
        (await db.consumptions(search: term, limit: 10)).single.id,
        'searchable',
        reason: 'Termo de busca: $term',
      );
    }
    expect(await db.consumptions(search: '%', limit: 10), isEmpty);
  });
  test(
    'Produto e fila são gravados atomicamente; código não duplica',
    () async {
      await db.saveProduct(p);
      expect((await db.pending()).length, 1);
      await expectLater(
        db.saveProduct(
          const Product(
            id: 'p2',
            code: '0001',
            description: 'Outro',
            unit: 'KG',
          ),
        ),
        throwsA(anything),
      );
      expect((await db.products()).length, 1);
      expect((await db.pending()).length, 1);
    },
  );
  test('Consumo preserva total e o cancelamento mantém os itens', () async {
    await db.saveProduct(p);
    await db.saveConsumption(sample());
    await db.cancelConsumption(sample(), 'Registro incorreto');
    final c = (await db.consumptions()).single;
    expect(c.status, 'cancelled');
    expect(c.totalCents, 1350);
    expect(c.version, 2);
    expect((await db.pending()).length, 3);
    await expectLater(
      db.cancelConsumption(sample(), 'Outra justificativa'),
      throwsStateError,
    );
  });
  test('Recebimento remoto não sobrescreve alteração pendente', () async {
    await db.saveProduct(p);
    await db.acceptRemote('product', p.toJson()..['description'] = 'Mudou');
    expect((await db.products()).single.description, 'Arroz');
    await db.acknowledge((await db.pending()).single['op_id']);
    await db.acceptRemote('product', p.toJson()..['description'] = 'Mudou');
    expect((await db.products()).single.description, 'Mudou');
  });
  test(
    'Backup restaura fotos, totais e IDs de operações sem duplicação',
    () async {
      await db.saveProduct(p);
      await db.saveConsumption(sample());
      final backup = await db.backup();
      final other = LocalDatabase(NativeDatabase.memory());
      try {
        await other.restore(backup, confirmUnauthenticated: () async => true);
        expect((await other.consumptions()).single.totalCents, 1350);
        expect(
          (await other.pending()).map((o) => o['op_id']).toList(),
          (await db.pending()).map((o) => o['op_id']).toList(),
        );
        await expectLater(
          other.restore(backup, confirmUnauthenticated: () async => true),
          throwsStateError,
        );
        expect(jsonDecode(backup)['format'], 1);
      } finally {
        await other.close();
      }
    },
  );
  test('Falha em um item impede lançamento e operação parcial', () async {
    await db.saveProduct(p);
    final bad = Consumption.fromJson(
      sample().toJson()
        ..['items'] = [sample().items.single.toJson()..['amount'] = 1500],
    );
    await expectLater(db.saveConsumption(bad), throwsFormatException);
    expect(await db.consumptions(), isEmpty);
    expect((await db.pending()).length, 1);
  });
  test('Arquivo SQLite mantém foto e pendência após reiniciar', () async {
    final directory = await Directory.systemTemp.createTemp('consumo_test_');
    final file = File('${directory.path}/dados.sqlite');
    final photo = base64Encode([255, 216, 255, 217]);
    final first = LocalDatabase(NativeDatabase(file));
    await first.saveProduct(
      Product(
        id: 'photo',
        code: '002',
        description: 'Com foto',
        unit: 'KG',
        photo: photo,
      ),
    );
    final operation = (await first.pending()).single['op_id'];
    await first.close();
    final second = LocalDatabase(NativeDatabase(file));
    try {
      expect((await second.products()).single.photo, photo);
      expect((await second.pending()).single['op_id'], operation);
    } finally {
      await second.close();
      await directory.delete(recursive: true);
    }
  });
  test('Resolução arquiva conteúdo local antes de adotar a nuvem', () async {
    await db.setSetting('role', 'admin');
    await db.saveProduct(p);
    final remote = p.toJson()..['description'] = 'Arroz atualizado';
    await db.resolveWithRemote('product', 'p', remote);
    expect(await db.pending(), isEmpty);
    expect((await db.products()).single.description, 'Arroz atualizado');
    final backup = jsonDecode(await db.backup());
    final archive = jsonDecode(backup['archives'].single['body']);
    expect(archive['local']['description'], 'Arroz');
    expect(archive['operations'].length, 1);
  });
  test(
    'Sincronização aplica troca de códigos de várias páginas atomicamente',
    () async {
      await db.saveProduct(p);
      const other = Product(
        id: 'p2',
        code: '0002',
        description: 'Café',
        unit: 'UN',
      );
      await db.saveProduct(other);
      for (final op in await db.pending()) {
        await db.acknowledge(op['op_id']);
      }
      await db.stageRemote([
        {
          'kind': 'product',
          'id': 'p2',
          'created_by': 'admin',
          'body': other.toJson()
            ..['code'] = '0001'
            ..['version'] = 2,
        },
      ]);
      await db.stageRemote([
        {
          'kind': 'product',
          'id': 'p',
          'created_by': 'admin',
          'body': p.toJson()
            ..['code'] = '0002'
            ..['version'] = 2,
        },
      ]);
      await db.commitIncoming('12');
      expect((await db.products()).firstWhere((p) => p.id == 'p').code, '0002');
      expect(
        (await db.products()).firstWhere((p) => p.id == 'p2').code,
        '0001',
      );
      expect(await db.setting('entity_cursor'), '12');
    },
  );
  test('Falha no merge mantém registros e cursor sem avançar', () async {
    await db.saveProduct(p);
    const other = Product(
      id: 'p2',
      code: '0002',
      description: 'Café',
      unit: 'UN',
    );
    await db.saveProduct(other);
    await db.acknowledge((await db.pending()).last['op_id']);
    await db.setSetting('entity_cursor', '4');
    await db.stageRemote([
      {
        'kind': 'product',
        'id': 'p2',
        'created_by': 'admin',
        'body': other.toJson()
          ..['code'] = '0001'
          ..['version'] = 2,
      },
    ]);
    await expectLater(db.commitIncoming('5'), throwsA(anything));
    expect((await db.products()).firstWhere((p) => p.id == 'p2').code, '0002');
    expect(await db.setting('entity_cursor'), '4');
  });
}
