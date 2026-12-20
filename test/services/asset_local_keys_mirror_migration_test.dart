import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/contact_log.dart';
import 'package:my_web_app/services/asset_auto_transfer_service.dart';
import 'package:my_web_app/services/asset_creditor_contact_service.dart';
import 'package:my_web_app/services/asset_debt_danger_service.dart';
import 'package:my_web_app/services/asset_payment_reminder_service.dart';
import 'package:my_web_app/services/asset_safety_settings_store.dart';
import 'package:my_web_app/services/asset_spending_value_classification_service.dart';
import 'package:my_web_app/services/asset_subscription_audit_store.dart';
import 'package:my_web_app/services/asset_tax_deduction_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// #7027: ローカルのみだった資産キー (医療費控除・返済停止口座ほか) の
/// サーバミラー移行テスト。#6850 の two-client シナリオと同じく、サーバは
/// `asset_pref_mirror` の value (jsonb Map) として模擬し、端末切替は
/// SharedPreferences のモック初期値差し替えで表現する。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('medical expense entries mirror (#7027)', () {
    MedicalExpenseEntry entry(
      String id,
      double amount, {
      String memo = '',
      int day = 14,
    }) {
      return MedicalExpenseEntry(
        id: id,
        date: DateTime(2026, 3, day),
        category: MedicalExpenseCategory.hospital,
        amount: amount,
        memo: memo,
      );
    }

    test('save -> mirror encode -> decode restores identical entries',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final entries = <MedicalExpenseEntry>[
        entry('m1', 12000, memo: '歯科'),
        entry('m2', 3400, day: 10),
      ];
      await AssetMedicalExpenseStore.save(entries);
      final loaded = await AssetMedicalExpenseStore.load();
      expect(loaded.map((e) => e.id), <String>['m1', 'm2']);

      // 端末A -> サーバ (mirror value) -> 端末B 復元。
      final serverValue = AssetMedicalExpenseStore.encodeMirrorValue(loaded);
      final restored = AssetMedicalExpenseStore.decodeMirrorValue(
        serverValue,
      );
      expect(restored.map((e) => e.id), <String>['m1', 'm2']);
      expect(restored.first.amount, 12000);
      expect(restored.first.memo, '歯科');
      expect(restored.first.category, MedicalExpenseCategory.hospital);
    });

    test('empty / malformed mirror value decodes to empty', () {
      expect(AssetMedicalExpenseStore.decodeMirrorValue(null), isEmpty);
      expect(AssetMedicalExpenseStore.decodeMirrorValue('x'), isEmpty);
      expect(
        AssetMedicalExpenseStore.decodeMirrorValue(<String, dynamic>{}),
        isEmpty,
      );
    });

    test('union merge keeps server-only entries and local wins conflicts', () {
      final merged = AssetMedicalExpenseStore.mergeEntries(
        local: <MedicalExpenseEntry>[entry('m1', 100, memo: 'local')],
        remote: <MedicalExpenseEntry>[
          entry('m1', 999, memo: 'remote'),
          entry('m2', 200),
        ],
      );
      expect(merged.map((e) => e.id).toSet(), <String>{'m1', 'm2'});
      expect(
        merged.firstWhere((e) => e.id == 'm1').memo,
        'local',
        reason: '同一 id の競合はローカル優先 (非破壊マージ)',
      );
    });

    test('tombstoned ids are not resurrected by union merge', () {
      final merged = AssetMedicalExpenseStore.mergeEntries(
        local: const <MedicalExpenseEntry>[],
        remote: <MedicalExpenseEntry>[entry('m1', 100), entry('m2', 200)],
        excludedIds: const <String>{'m1'},
      );
      expect(merged.map((e) => e.id), <String>['m2']);
    });
  });

  group('creditor contact logs mirror (#7027)', () {
    CreditorContactLog log(String id, DateTime at) {
      return CreditorContactLog(
        id: id,
        accountId: 'acc-1',
        accountName: 'カードA',
        contactedAt: at,
        channel: CreditorContactChannel.phone,
        templateKind: CreditorContactTemplateKind.changeDueDate,
        agreedSummary: '支払日変更で合意',
      );
    }

    test('store save -> mirror round-trip -> replaceAll restore', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const store = AssetContactLogStore();
      final prefs = await SharedPreferences.getInstance();
      await store.saveLog(log('c1', DateTime(2026, 3, 1)), prefs: prefs);
      await store.saveLog(log('c2', DateTime(2026, 3, 5)), prefs: prefs);
      final loaded = await store.loadLogs(prefs: prefs);
      expect(loaded.map((l) => l.id), <String>['c2', 'c1']);

      final serverValue = AssetContactLogStore.encodeMirrorValue(loaded);
      final restored = AssetContactLogStore.decodeMirrorValue(serverValue);
      expect(restored.map((l) => l.id), <String>['c2', 'c1']);
      expect(restored.first.agreedSummary, '支払日変更で合意');

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefsB = await SharedPreferences.getInstance();
      await store.replaceAll(restored, prefs: prefsB);
      final loadedB = await store.loadLogs(prefs: prefsB);
      expect(loadedB.map((l) => l.id), <String>['c2', 'c1']);
    });

    test('union merge across clients does not drop either side', () {
      final merged = AssetContactLogStore.mergeLogs(
        local: <CreditorContactLog>[log('c1', DateTime(2026, 3, 1))],
        remote: <CreditorContactLog>[log('c2', DateTime(2026, 3, 2))],
      );
      expect(merged.map((l) => l.id).toSet(), <String>{'c1', 'c2'});
      expect(AssetContactLogStore.decodeMirrorValue(null), isEmpty);
    });
  });

  group('spending value mirror (#7027)', () {
    test('overrides round-trip and union merge (local wins)', () {
      final value = AssetSpendingValueOverrideStore.encodeOverridesMirrorValue(
        <String, SpendingValueCategory>{
          'fp-1': SpendingValueCategory.waste,
          'fp-2': SpendingValueCategory.investment,
        },
      );
      final restored =
          AssetSpendingValueOverrideStore.decodeOverridesMirrorValue(value);
      expect(restored['fp-1'], SpendingValueCategory.waste);
      expect(restored['fp-2'], SpendingValueCategory.investment);

      final merged = AssetSpendingValueOverrideStore.mergeOverrides(
        local: <String, SpendingValueCategory>{
          'fp-1': SpendingValueCategory.consumption,
        },
        remote: restored,
      );
      expect(merged['fp-1'], SpendingValueCategory.consumption);
      expect(merged['fp-2'], SpendingValueCategory.investment);
      expect(
        AssetSpendingValueOverrideStore.decodeOverridesMirrorValue(null),
        isEmpty,
      );
    });

    AssetSpendingValueCustomEntry custom(String id) {
      return AssetSpendingValueCustomEntry(
        id: id,
        date: DateTime(2026, 3, 10),
        amount: 1500,
        description: '書籍',
        category: SpendingValueCategory.investment,
      );
    }

    test('custom entries round-trip, union merge, tombstone exclusion', () {
      final value =
          AssetSpendingValueOverrideStore.encodeCustomEntriesMirrorValue(
        <AssetSpendingValueCustomEntry>[custom('e1')],
      );
      final restored =
          AssetSpendingValueOverrideStore.decodeCustomEntriesMirrorValue(value);
      expect(restored.map((e) => e.id), <String>['e1']);
      expect(restored.single.amount, 1500);

      final merged = AssetSpendingValueOverrideStore.mergeCustomEntries(
        local: <AssetSpendingValueCustomEntry>[custom('e2')],
        remote: restored,
        excludedIds: const <String>{'e1'},
      );
      expect(merged.map((e) => e.id), <String>['e2']);
      expect(
        AssetSpendingValueOverrideStore.decodeCustomEntriesMirrorValue(null),
        isEmpty,
      );
    });
  });

  group('settings mirrors (#7027)', () {
    test('auto transfer settings round-trip; malformed -> null', () {
      const settings = AutoTransferSettings(
        enabled: true,
        executionMode: AutoTransferExecutionMode.autoCreateTask,
        notifyOnExecution: false,
        extraSafetyBuffer: 8000,
      );
      final restored = AssetAutoTransferStore.decodeSettingsMirrorValue(
        AssetAutoTransferStore.encodeSettingsMirrorValue(settings),
      );
      expect(restored, isNotNull);
      expect(restored!.enabled, isTrue);
      expect(
        restored.executionMode,
        AutoTransferExecutionMode.autoCreateTask,
      );
      expect(restored.notifyOnExecution, isFalse);
      expect(restored.extraSafetyBuffer, 8000);
      expect(AssetAutoTransferStore.decodeSettingsMirrorValue(null), isNull);
    });

    test('auto transfer isSettingsConfigured tracks local key presence',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(await AssetAutoTransferStore.isSettingsConfigured(), isFalse);
      await AssetAutoTransferStore.saveSettings(
        const AutoTransferSettings(enabled: true),
      );
      expect(await AssetAutoTransferStore.isSettingsConfigured(), isTrue);
    });

    test('debt danger settings round-trip; malformed -> null', () {
      const settings = DebtDangerSettings(
        repaymentToIncomeThreshold: 0.4,
        stagnantMonthsThreshold: 4,
        bannerDismissed: true,
      );
      final restored = AssetDebtDangerSettingsStore.decodeMirrorValue(
        AssetDebtDangerSettingsStore.encodeMirrorValue(settings),
      );
      expect(restored, isNotNull);
      expect(restored!.repaymentToIncomeThreshold, 0.4);
      expect(restored.stagnantMonthsThreshold, 4);
      expect(restored.bannerDismissed, isTrue);
      expect(AssetDebtDangerSettingsStore.decodeMirrorValue(null), isNull);
    });

    test('debt danger isConfigured tracks local key presence', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(await AssetDebtDangerSettingsStore.isConfigured(), isFalse);
      await AssetDebtDangerSettingsStore.save(
        const DebtDangerSettings(bannerDismissed: true),
      );
      expect(await AssetDebtDangerSettingsStore.isConfigured(), isTrue);
    });

    test('payment reminder settings round-trip; malformed -> null', () {
      const settings = AssetPaymentReminderSettings(
        enabled: false,
        daysBefore: <int>[5, 1],
        pushEnabled: false,
        emailDigestEnabled: true,
        customLateFeeAnnualRates: <String, double>{'acc-1': 0.146},
      );
      final restored = AssetPaymentReminderStore.decodeSettingsMirrorValue(
        AssetPaymentReminderStore.encodeSettingsMirrorValue(settings),
      );
      expect(restored, isNotNull);
      expect(restored!.enabled, isFalse);
      expect(restored.daysBefore, <int>[5, 1]);
      expect(restored.pushEnabled, isFalse);
      expect(restored.customLateFeeAnnualRates['acc-1'], 0.146);
      expect(
        AssetPaymentReminderStore.decodeSettingsMirrorValue(null),
        isNull,
      );
    });

    test('payment reminder isSettingsConfigured tracks local key presence',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(
        await AssetPaymentReminderStore.isSettingsConfigured(),
        isFalse,
      );
      await AssetPaymentReminderStore.saveSettings(
        const AssetPaymentReminderSettings(enabled: false),
      );
      expect(await AssetPaymentReminderStore.isSettingsConfigured(), isTrue);
    });
  });

  group('safety scalars and id sets mirror (#7027)', () {
    test('amount / enabled round-trip; malformed -> null', () {
      expect(
        AssetSafetySettingsMirror.decodeAmountMirrorValue(
          AssetSafetySettingsMirror.encodeAmountMirrorValue(30000),
        ),
        30000,
      );
      expect(
        AssetSafetySettingsMirror.decodeEnabledMirrorValue(
          AssetSafetySettingsMirror.encodeEnabledMirrorValue(true),
        ),
        isTrue,
      );
      expect(AssetSafetySettingsMirror.decodeAmountMirrorValue(null), isNull);
      expect(
        AssetSafetySettingsMirror.decodeEnabledMirrorValue('yes'),
        isNull,
      );
    });

    test('id sets round-trip and union merge (suspended / lump-sum)', () {
      final value = AssetSafetySettingsMirror.encodeIdsMirrorValue(
        <String>{'acc-2', 'acc-1'},
      );
      final restored = AssetSafetySettingsMirror.decodeIdsMirrorValue(value);
      expect(restored, <String>{'acc-1', 'acc-2'});
      final merged = AssetSafetySettingsMirror.mergeIds(
        local: <String>{'acc-1'},
        remote: <String>{'acc-3'},
      );
      expect(merged, <String>{'acc-1', 'acc-3'});
      expect(AssetSafetySettingsMirror.decodeIdsMirrorValue(null), isEmpty);
    });
  });

  group('subscription audit unconfirmed (already mirrored, regression)', () {
    test('v2 payload round-trip preserves unconfirmed tombstones', () {
      final checked = <String, DateTime>{
        'src-1': DateTime.utc(2026, 3, 1, 9),
      };
      final unconfirmed = <String, DateTime>{
        'src-2': DateTime.utc(2026, 3, 2, 9),
      };
      final payload = AssetSubscriptionAuditStore.encodeMirrorPayload(
        checked,
        unconfirmed,
      );
      final restored = AssetSubscriptionAuditStore.decodeMirrorPayload(
        payload,
      );
      expect(restored.checked, checked);
      expect(restored.unconfirmed, unconfirmed);
      // 取り消しが確認より後の source は「確認済み」に数えない。
      final effective = AssetSubscriptionAuditStore.effectiveCheckedAt(
        restored.checked,
        <String, DateTime>{
          'src-1': DateTime.utc(2026, 3, 3, 9),
        },
      );
      expect(effective, isEmpty);
    });
  });

  group('two-client scenario (#7027)', () {
    test(
        'client A medical entries restore on empty client B; '
        'client B deletion does not resurrect on client A', () async {
      // 端末A: 2件保存してサーバへミラー。
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final a1 = MedicalExpenseEntry(
        id: 'm1',
        date: DateTime(2026, 3, 14),
        category: MedicalExpenseCategory.pharmacy,
        amount: 2400,
      );
      final a2 = MedicalExpenseEntry(
        id: 'm2',
        date: DateTime(2026, 3, 15),
        category: MedicalExpenseCategory.hospital,
        amount: 9800,
      );
      await AssetMedicalExpenseStore.save(<MedicalExpenseEntry>[a1, a2]);
      var serverValue = AssetMedicalExpenseStore.encodeMirrorValue(
        await AssetMedicalExpenseStore.load(),
      );

      // 端末B: ローカル空から復元し、同内容になる。
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final restoredB = AssetMedicalExpenseStore.decodeMirrorValue(
        serverValue,
      );
      await AssetMedicalExpenseStore.save(restoredB);
      final loadedB = await AssetMedicalExpenseStore.load();
      expect(loadedB.map((e) => e.id).toSet(), <String>{'m1', 'm2'});

      // 端末B: m1 を削除 (トゥームストーン記録) し、m3 を追加してミラー。
      final afterDeleteB = AssetMedicalExpenseStore.mergeEntries(
        local: loadedB.where((e) => e.id != 'm1').toList(),
        remote: AssetMedicalExpenseStore.decodeMirrorValue(serverValue),
        excludedIds: const <String>{'m1'},
      );
      expect(afterDeleteB.map((e) => e.id), <String>['m2']);
      serverValue = AssetMedicalExpenseStore.encodeMirrorValue(
        <MedicalExpenseEntry>[
          ...afterDeleteB,
          MedicalExpenseEntry(
            id: 'm3',
            date: DateTime(2026, 3, 16),
            category: MedicalExpenseCategory.transport,
            amount: 640,
          ),
        ],
      );

      // 端末A: サーバと和集合マージしても削除済み m1 は復活せず、
      // 端末B の追加 m3 を取り込む。
      final mergedA = AssetMedicalExpenseStore.mergeEntries(
        local: await AssetMedicalExpenseStore.load(),
        remote: AssetMedicalExpenseStore.decodeMirrorValue(serverValue),
        excludedIds: const <String>{'m1'},
      );
      expect(mergedA.map((e) => e.id).toSet(), <String>{'m2', 'm3'});
    });
  });
}
