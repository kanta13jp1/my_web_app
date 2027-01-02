import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/models/board_meeting.dart';
import 'package:my_web_app/services/emergency_meeting_pdca_service.dart';

void main() {
  group('EmergencyMeetingPdcaMetrics', () {
    test('toJson returns expected metrics keys and values', () {
      final metrics = EmergencyMeetingPdcaMetrics(
        continuationCompletedCount: 2,
        continuationTotalCount: 3,
        continuationCompletionRatePercent: 67,
        continuationPriorityDeclaredCount: 1,
        continuationQuickStartCount: 4,
        continuationFocusSprint25Count: 2,
        continuationTimeBlockReservedCount: 2,
        continuationProgressLogCount: 1,
        abstinenceViolationCount: 1,
        abstinenceNoViolationDays: 4,
        abstinenceRuleCompletedCount: 2,
        abstinenceRuleTotalCount: 3,
        abstinenceRuleCompletionRatePercent: 67,
        abstinenceRecoveredWithin10mCount: 3,
        abstinenceRecoveryWindowMissedCount: 1,
        deepWorkSessionCount: 5,
        weeklyPriorityReviewCount: 2,
        accountabilityShareCount: 1,
        abstinenceRecoveryActionCount: 2,
        reminderEnabled: true,
        deterrenceLockEnabledCount: 2,
        deterrenceStrictModeBlockCount: 4,
        deterrenceDisableAttemptBlockedCount: 3,
        deterrenceLockCoveragePercent: 67,
        abstinenceRecoveryReminderScheduledCount: 2,
        abstinenceRecoveryDueAt: DateTime.parse('2026-02-26T09:10:00.000Z'),
        activeDeterrenceLocks: const <String>[
          'SNS lock',
          'Timebox lock',
        ],
        lastReviewAt: DateTime.parse('2026-02-26T09:00:00.000Z'),
      );

      final json = metrics.toJson();

      expect(json['continuation_completed_count'], 2);
      expect(json['continuation_total_count'], 3);
      expect(json['continuation_completion_rate_percent'], 67);
      expect(json['continuation_priority_declared_count'], 1);
      expect(json['continuation_quick_start_count'], 4);
      expect(json['continuation_focus_sprint_25_count'], 2);
      expect(json['continuation_time_block_reserved_count'], 2);
      expect(json['continuation_progress_log_count'], 1);
      expect(json['abstinence_violation_count'], 1);
      expect(json['abstinence_no_violation_days'], 4);
      expect(json['abstinence_rule_completed_count'], 2);
      expect(json['abstinence_rule_total_count'], 3);
      expect(json['abstinence_rule_completion_rate_percent'], 67);
      expect(json['abstinence_recovered_within_10m_count'], 3);
      expect(json['abstinence_recovery_window_missed_count'], 1);
      expect(json['deep_work_session_count'], 5);
      expect(json['weekly_priority_review_count'], 2);
      expect(json['accountability_share_count'], 1);
      expect(json['abstinence_recovery_action_count'], 2);
      expect(json['reminder_enabled'], isTrue);
      expect(json['deterrence_lock_enabled_count'], 2);
      expect(json['deterrence_strict_mode_block_count'], 4);
      expect(json['deterrence_disable_attempt_blocked_count'], 3);
      expect(json['deterrence_lock_coverage_percent'], 67);
      expect(json['abstinence_recovery_reminder_scheduled_count'], 2);
      expect(json['abstinence_recovery_due_at'], '2026-02-26T09:10:00.000Z');
      expect(
        json['active_deterrence_locks'],
        containsAll(<String>['SNS lock', 'Timebox lock']),
      );
      expect(json['last_review_at'], '2026-02-26T09:00:00.000Z');
    });
  });

  group('EmergencyMeetingCodexFormatter', () {
    test('formatForCodex contains valid JSON payload with next metrics', () {
      final now = DateTime.parse('2026-02-26T08:19:36.162Z');
      final log = BoardMeetingLog(
        id: 'meeting-1',
        userId: 'user-1',
        topic: 'Emergency meeting',
        conclusion: 'Share progress as top priority this week.',
        messages: <BoardMessage>[
          BoardMessage(
            id: 'm-1',
            speakerName: 'AI CFO',
            role: 'CFO',
            content: 'Optimize subscriptions.',
            timestamp: now,
          ),
          BoardMessage(
            id: 'm-2',
            speakerName: 'AI CMO',
            role: 'CMO',
            content: 'Fix weekly review cadence.',
            timestamp: now,
          ),
        ],
        createdAt: now,
      );
      final metrics = EmergencyMeetingPdcaMetrics(
        continuationCompletedCount: 1,
        continuationTotalCount: 3,
        continuationCompletionRatePercent: 33,
        continuationPriorityDeclaredCount: 1,
        continuationQuickStartCount: 2,
        continuationFocusSprint25Count: 1,
        continuationTimeBlockReservedCount: 1,
        continuationProgressLogCount: 2,
        abstinenceViolationCount: 2,
        abstinenceNoViolationDays: 0,
        abstinenceRuleCompletedCount: 1,
        abstinenceRuleTotalCount: 3,
        abstinenceRuleCompletionRatePercent: 33,
        abstinenceRecoveredWithin10mCount: 2,
        abstinenceRecoveryWindowMissedCount: 3,
        deepWorkSessionCount: 2,
        weeklyPriorityReviewCount: 1,
        accountabilityShareCount: 4,
        abstinenceRecoveryActionCount: 3,
        reminderEnabled: false,
        deterrenceLockEnabledCount: 1,
        deterrenceStrictModeBlockCount: 5,
        deterrenceDisableAttemptBlockedCount: 2,
        deterrenceLockCoveragePercent: 33,
        abstinenceRecoveryReminderScheduledCount: 1,
        abstinenceRecoveryDueAt: now.add(const Duration(minutes: 10)),
        activeDeterrenceLocks: const <String>['Subscription lock'],
        lastReviewAt: now,
      );

      final text = EmergencyMeetingCodexFormatter.formatForCodex(
        log: log,
        focusLabel: 'Balanced',
        model: 'gemma-3n-e2b-it',
        continuationPlan: const <String>['Action 1', 'Action 2', 'Action 3'],
        abstinenceRules: const <String>['Rule 1', 'Rule 2', 'Rule 3'],
        riskAlert: 'Decision risk',
        metrics: metrics,
      );

      expect(text, contains('--- Meeting Result JSON ---'));

      final jsonStart = text.indexOf('{');
      final jsonEnd = text.lastIndexOf('}');
      final payload = jsonDecode(text.substring(jsonStart, jsonEnd + 1))
          as Map<String, dynamic>;

      expect(payload['meeting_id'], 'meeting-1');
      expect(payload['focus'], 'Balanced');
      expect(payload['model'], 'gemma-3n-e2b-it');
      expect(payload['continuation_plan'], hasLength(3));
      expect(payload['abstinence_rules'], hasLength(3));
      expect(payload['next_meeting_metrics'], isA<Map<String, dynamic>>());

      final nextMetrics =
          payload['next_meeting_metrics'] as Map<String, dynamic>;
      expect(nextMetrics['continuation_completion_rate_percent'], 33);
      expect(nextMetrics['continuation_priority_declared_count'], 1);
      expect(nextMetrics['continuation_quick_start_count'], 2);
      expect(nextMetrics['continuation_focus_sprint_25_count'], 1);
      expect(nextMetrics['continuation_time_block_reserved_count'], 1);
      expect(nextMetrics['continuation_progress_log_count'], 2);
      expect(nextMetrics['abstinence_violation_count'], 2);
      expect(nextMetrics['abstinence_rule_completion_rate_percent'], 33);
      expect(nextMetrics['abstinence_recovered_within_10m_count'], 2);
      expect(nextMetrics['abstinence_recovery_window_missed_count'], 3);
      expect(nextMetrics['deep_work_session_count'], 2);
      expect(nextMetrics['weekly_priority_review_count'], 1);
      expect(nextMetrics['accountability_share_count'], 4);
      expect(nextMetrics['abstinence_recovery_action_count'], 3);
      expect(nextMetrics['deterrence_lock_enabled_count'], 1);
      expect(nextMetrics['deterrence_strict_mode_block_count'], 5);
      expect(nextMetrics['deterrence_disable_attempt_blocked_count'], 2);
      expect(nextMetrics['deterrence_lock_coverage_percent'], 33);
      expect(nextMetrics['abstinence_recovery_reminder_scheduled_count'], 1);
      expect(
        nextMetrics['abstinence_recovery_due_at'],
        '2026-02-26T08:29:36.162Z',
      );
      expect(
        nextMetrics['active_deterrence_locks'],
        contains('Subscription lock'),
      );
    });
  });

  group('EmergencyMeetingPdcaGuardrails', () {
    const guardrails = EmergencyMeetingPdcaGuardrails();

    test('currentPriorityContinuationIndex falls back to next pending action',
        () {
      expect(
        guardrails.currentPriorityContinuationIndex(
          selectedIndex: 1,
          continuationChecks: const <bool>[true, true, false],
        ),
        2,
      );
      expect(
        guardrails.currentPriorityContinuationIndex(
          selectedIndex: -1,
          continuationChecks: const <bool>[true, false, false],
        ),
        1,
      );
    });

    test('deterrenceReadinessPercent combines reminder lock and recovery state',
        () {
      expect(
        guardrails.deterrenceReadinessPercent(
          reminderEnabled: true,
          activeLockCount: 1,
          hasPendingRecoveryWindow: false,
        ),
        100,
      );
      expect(
        guardrails.deterrenceReadinessPercent(
          reminderEnabled: false,
          activeLockCount: 0,
          hasPendingRecoveryWindow: true,
        ),
        0,
      );
    });

    test('shouldBlockDeterrenceRelaxation prevents empty deterrence state', () {
      expect(
        guardrails.shouldBlockDeterrenceRelaxation(
          hasPendingRecoveryWindow: true,
          nextImpulsePurchase: false,
          nextNewProjects: true,
          nextSubscriptionAdditions: false,
          nextReminderEnabled: true,
        ),
        isTrue,
      );
      expect(
        guardrails.shouldBlockDeterrenceRelaxation(
          hasPendingRecoveryWindow: false,
          nextImpulsePurchase: false,
          nextNewProjects: false,
          nextSubscriptionAdditions: false,
          nextReminderEnabled: false,
        ),
        isTrue,
      );
      expect(
        guardrails.shouldBlockDeterrenceRelaxation(
          hasPendingRecoveryWindow: false,
          nextImpulsePurchase: true,
          nextNewProjects: false,
          nextSubscriptionAdditions: false,
          nextReminderEnabled: false,
        ),
        isFalse,
      );
    });
  });

  group('EmergencyMeetingBiReportService', () {
    const metrics = EmergencyMeetingPdcaMetrics(
      continuationCompletedCount: 1,
      continuationTotalCount: 4,
      continuationCompletionRatePercent: 25,
      continuationPriorityDeclaredCount: 0,
      continuationQuickStartCount: 0,
      continuationFocusSprint25Count: 0,
      continuationTimeBlockReservedCount: 0,
      continuationProgressLogCount: 1,
      abstinenceViolationCount: 2,
      abstinenceNoViolationDays: 1,
      abstinenceRuleCompletedCount: 1,
      abstinenceRuleTotalCount: 3,
      abstinenceRuleCompletionRatePercent: 33,
      abstinenceRecoveredWithin10mCount: 0,
      abstinenceRecoveryWindowMissedCount: 2,
      deepWorkSessionCount: 2,
      weeklyPriorityReviewCount: 0,
      accountabilityShareCount: 0,
      abstinenceRecoveryActionCount: 1,
      reminderEnabled: false,
      deterrenceLockEnabledCount: 0,
      deterrenceStrictModeBlockCount: 1,
      deterrenceDisableAttemptBlockedCount: 0,
      deterrenceLockCoveragePercent: 0,
      abstinenceRecoveryReminderScheduledCount: 0,
      activeDeterrenceLocks: <String>[],
    );

    const context = EmergencyMeetingReportContext(
      userId: 'user-42',
      noteCount: 12,
      subscriptionCount: 4,
      points: 320,
      level: 3,
      currentStreak: 5,
      danshariCount: 7,
      focusLabel: '継続実行を最優先',
      focusInstruction: '重要案件の着手、時間確保、進捗ログを最優先で見直します。',
      metrics: metrics,
      startupContext: '### CFO\n固定費を見直す',
    );

    test('buildPrompt includes BI context and startup prompt', () {
      final service = EmergencyMeetingBiReportService();

      final prompt = service.buildPrompt(context);

      expect(prompt, contains('緊急役員会議 BI レポート生成システム'));
      expect(prompt, contains('notes: 12'));
      expect(prompt, contains('subscriptions: 4'));
      expect(prompt, contains('label: 継続実行を最優先'));
      expect(prompt, contains('### CFO'));
      expect(prompt, contains('"continuation_completion_rate_percent": 25'));
      expect(prompt, contains('"continuation_priority_declared_count": 0'));
      expect(prompt, contains('"deterrence_disable_attempt_blocked_count": 0'));
    });

    test('normalizeReport fills missing roles and fallback plans safely', () {
      final service = EmergencyMeetingBiReportService();
      final now = DateTime.parse('2026-03-22T10:00:00.000Z');

      final report = service.normalizeReport(
        rawResult: <String, dynamic>{
          'messages': <Map<String, dynamic>>[
            <String, dynamic>{
              'speakerName': 'AI CFO',
              'role': 'CFO',
              'content': 'サブスクは4件です。固定費を見直します。',
            },
          ],
        },
        context: context,
        generatedAt: now,
      );

      expect(report.messages, hasLength(4));
      expect(
        report.messages.map((message) => message.role),
        containsAll(<String>['CFO', 'CKO', 'CHRO', 'CEO']),
      );
      expect(report.messages.first.timestamp, now);
      expect(report.conclusion, contains('継続実行を最優先'));
      expect(report.continuationPlan, hasLength(3));
      expect(report.abstinenceRules, hasLength(3));
      expect(report.riskAlert, isNotEmpty);
      expect(report.decodeNotice, isNotNull);
      expect(
        report.nextMeetingMetrics['continuation_completion_rate_percent'],
        25,
      );
      expect(report.nextMeetingMetrics['abstinence_violation_count'], 2);
    });

    test(
        'buildContinuationPlan prioritizes focus selection and 25 minute sprint',
        () {
      final service = EmergencyMeetingBiReportService();

      final plan = service.buildContinuationPlan(context);

      expect(
        plan,
        <String>[
          '今日中に最重要タスクを1件だけ決め、25分で初手まで進める。',
          '次の48時間のカレンダーに、継続案件の固定ブロックを最低1枠入れる。',
          '会議の結論を1人に共有し、完了条件と期限を先に宣言する。',
        ],
      );
    });

    group('normalizeReport never shows raw JSON', () {
      final now = DateTime.parse('2027-01-02T08:13:00.000Z');
      final nestedMessages = <Map<String, dynamic>>[
        <String, dynamic>{
          'speaker_name': 'AI CFO',
          'role': 'CFO',
          'content': 'サブスクは4件です。',
        },
        <String, dynamic>{
          'speaker_name': 'AI CKO',
          'role': 'CKO',
          'content': 'ノートは12件です。',
        },
        <String, dynamic>{
          'speaker_name': 'AI CHRO',
          'role': 'CHRO',
          'content': 'ストリークは5日です。',
        },
        <String, dynamic>{
          'speaker_name': 'AI CEO',
          'role': 'CEO',
          'content': '48時間以内に最重要案件へ着手します。',
        },
      ];

      Map<String, dynamic> rawWithCeoContent(String ceoContent) {
        return <String, dynamic>{
          'messages': <Map<String, dynamic>>[
            nestedMessages[0],
            nestedMessages[1],
            nestedMessages[2],
            <String, dynamic>{
              'speaker_name': 'AI CEO',
              'role': 'CEO',
              'content': ceoContent,
            },
          ],
          'conclusion': '今日は最重要タスクを1件だけ進める。',
        };
      }

      void expectHumanText(String text) {
        expect(text, isNotEmpty);
        expect(text, isNot(contains('speaker_name')));
        expect(text, isNot(contains('messages')));
        expect(text, isNot(contains('{')));
        expect(text, isNot(contains('```')));
      }

      BoardMessage ceoOf(EmergencyMeetingAiReport report) {
        return report.messages.singleWhere((message) => message.role == 'CEO');
      }

      test('CEO content with messages array JSON is reduced to CEO text', () {
        final service = EmergencyMeetingBiReportService();

        final report = service.normalizeReport(
          rawResult: rawWithCeoContent(
            jsonEncode(<String, dynamic>{'messages': nestedMessages}),
          ),
          context: context,
          generatedAt: now,
        );

        final ceo = ceoOf(report);
        expectHumanText(ceo.content);
        expect(ceo.content, '48時間以内に最重要案件へ着手します。');
        expect(report.messages.first.content, 'サブスクは4件です。');
        for (final message in report.messages) {
          expectHumanText(message.content);
        }
      });

      test('CEO content JSON prefers nested conclusion', () {
        final service = EmergencyMeetingBiReportService();

        final report = service.normalizeReport(
          rawResult: rawWithCeoContent(
            jsonEncode(<String, dynamic>{
              'messages': nestedMessages,
              'conclusion': '固定費を1件削り、25分だけ着手する。',
            }),
          ),
          context: context,
          generatedAt: now,
        );

        final ceo = ceoOf(report);
        expectHumanText(ceo.content);
        expect(ceo.content, '固定費を1件削り、25分だけ着手する。');
      });

      test('code-fenced JSON content is also reduced to human text', () {
        final service = EmergencyMeetingBiReportService();
        final fenced = '```json\n'
            '${jsonEncode(<String, dynamic>{'messages': nestedMessages})}\n'
            '```';

        final report = service.normalizeReport(
          rawResult: rawWithCeoContent(fenced),
          context: context,
          generatedAt: now,
        );

        final ceo = ceoOf(report);
        expectHumanText(ceo.content);
        expect(ceo.content, '48時間以内に最重要案件へ着手します。');
      });

      test('truncated JSON content never leaks raw JSON', () {
        final service = EmergencyMeetingBiReportService();
        const truncated =
            '{"messages": [{"speaker_name": "AI CEO", "role": "CEO", '
            '"content": "途中まで着手します。"}, {"speaker_name": "AI CFO", '
            '"role": "CFO", "content": "サブスク';

        final report = service.normalizeReport(
          rawResult: rawWithCeoContent(truncated),
          context: context,
          generatedAt: now,
        );

        final ceo = ceoOf(report);
        expectHumanText(ceo.content);
        expect(ceo.content, '途中まで着手します。');
      });

      test('CEO content JSON without any text falls back to template', () {
        final service = EmergencyMeetingBiReportService();

        final report = service.normalizeReport(
          rawResult: rawWithCeoContent(
            jsonEncode(<String, dynamic>{'messages': <dynamic>[]}),
          ),
          context: context,
          generatedAt: now,
        );

        final ceo = ceoOf(report);
        expectHumanText(ceo.content);
        expect(ceo.id, 'fallback-ceo');
        expect(report.decodeNotice, isNotNull);
      });

      test('JSON conclusion and risk_alert are not shown raw', () {
        final service = EmergencyMeetingBiReportService();

        final report = service.normalizeReport(
          rawResult: <String, dynamic>{
            'messages': nestedMessages,
            'conclusion': jsonEncode(<String, dynamic>{
              'messages': nestedMessages,
              'conclusion': '今日中に最重要タスクへ25分着手する。',
            }),
            'risk_alert': '```json\n'
                '{"risk_alert": "先送りが固定化するリスクがあります。"}\n'
                '```',
            'continuation_plan': <dynamic>[
              '{"content": "カレンダーに固定ブロックを入れる。"}',
              '進捗ログを1回残す。',
            ],
          },
          context: context,
          generatedAt: now,
        );

        expectHumanText(report.conclusion);
        expect(report.conclusion, '今日中に最重要タスクへ25分着手する。');
        expectHumanText(report.riskAlert);
        expect(report.riskAlert, '先送りが固定化するリスクがあります。');
        expect(
          report.continuationPlan,
          <String>['カレンダーに固定ブロックを入れる。', '進捗ログを1回残す。'],
        );
      });

      test('JSON conclusion with messages only uses CEO content', () {
        final service = EmergencyMeetingBiReportService();

        final report = service.normalizeReport(
          rawResult: <String, dynamic>{
            'messages': nestedMessages,
            'conclusion': jsonEncode(<String, dynamic>{
              'messages': nestedMessages,
            }),
          },
          context: context,
          generatedAt: now,
        );

        expectHumanText(report.conclusion);
        expect(report.conclusion, '48時間以内に最重要案件へ着手します。');
      });

      test('unknown role JSON message does not overwrite CEO card', () {
        final service = EmergencyMeetingBiReportService();
        final rawPayload = jsonEncode(<String, dynamic>{
          'messages': nestedMessages,
          'conclusion': '全体JSONの結論',
        });

        final report = service.normalizeReport(
          rawResult: <String, dynamic>{
            'messages': <Map<String, dynamic>>[
              ...nestedMessages,
              <String, dynamic>{'role': 'Moderator', 'content': rawPayload},
              <String, dynamic>{'content': rawPayload},
            ],
            'conclusion': '今日は最重要タスクを1件だけ進める。',
          },
          context: context,
          generatedAt: now,
        );

        final ceo = ceoOf(report);
        expect(ceo.content, '48時間以内に最重要案件へ着手します。');
        expect(ceo.speakerName, 'AI CEO');
        expect(report.messages, hasLength(4));
        for (final message in report.messages) {
          expectHumanText(message.content);
        }
      });

      test('unknown role plain text is kept outside required roles', () {
        final service = EmergencyMeetingBiReportService();

        final report = service.normalizeReport(
          rawResult: <String, dynamic>{
            'messages': <Map<String, dynamic>>[
              ...nestedMessages,
              <String, dynamic>{
                'role': 'Moderator',
                'content': '議事進行からの補足です。',
              },
            ],
            'conclusion': '今日は最重要タスクを1件だけ進める。',
          },
          context: context,
          generatedAt: now,
        );

        expect(ceoOf(report).content, '48時間以内に最重要案件へ着手します。');
        expect(report.messages, hasLength(5));
        expect(report.messages.last.role, 'Moderator');
        expect(report.messages.last.content, '議事進行からの補足です。');
      });

      test('normal Japanese text stays exactly unchanged', () {
        final service = EmergencyMeetingBiReportService();
        const ceoText = '[優先] 48時間以内に {最重要案件} へ着手します。「messages」は見直し済みです。';
        const conclusion = '【結論】今日は最重要タスクを1件だけ進める。';
        const riskAlert = '[警告] 先送りが固定化するリスクがあります。';
        const plan = <String>['[1] 25分だけ着手する。', '進捗ログを残す。', '共有する。'];
        const rules = <String>['SNSを開かない。', '{夜} は課金しない。', '10分以内に戻る。'];

        final report = service.normalizeReport(
          rawResult: <String, dynamic>{
            'messages': <Map<String, dynamic>>[
              nestedMessages[0],
              nestedMessages[1],
              nestedMessages[2],
              <String, dynamic>{
                'speaker_name': 'AI CEO',
                'role': 'CEO',
                'content': ceoText,
              },
            ],
            'conclusion': conclusion,
            'risk_alert': riskAlert,
            'continuation_plan': plan,
            'abstinence_rules': rules,
          },
          context: context,
          generatedAt: now,
        );

        expect(
          report.messages.map((message) => message.content).toList(),
          <String>[
            'サブスクは4件です。',
            'ノートは12件です。',
            'ストリークは5日です。',
            ceoText,
          ],
        );
        expect(report.conclusion, conclusion);
        expect(report.riskAlert, riskAlert);
        expect(report.continuationPlan, plan);
        expect(report.abstinenceRules, rules);
        expect(report.decodeNotice, isNull);
      });
    });
  });
}
