import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/services/asset_debt_discipline_reconciliation_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const store = AssetDebtDisciplineReconciliationStore();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('saves and loads reconciled account IDs per month', () async {
    await store.saveAll(<String, Set<String>>{
      '2026-12': <String>{'jibun_bank_card_loan', 'acom'},
      '2026-11': <String>{'mobit'},
    });

    final restored = await store.loadAll();
    expect(
      restored['2026-12'],
      equals(<String>{'jibun_bank_card_loan', 'acom'}),
    );
    expect(restored['2026-11'], equals(<String>{'mobit'}));
  });

  test('decodes mirror values safely while ignoring malformed entries', () {
    final decoded = AssetDebtDisciplineReconciliationStore.decodeMirrorValue(
      <String, dynamic>{
        '2026-12': <dynamic>['acom', '', 123, 'mobit'],
        '': <String>['ignored'],
        '2026-11': 'invalid',
      },
    );

    expect(decoded.keys, equals(<String>['2026-12']));
    expect(decoded['2026-12'], equals(<String>{'acom', 'mobit'}));
  });
}
