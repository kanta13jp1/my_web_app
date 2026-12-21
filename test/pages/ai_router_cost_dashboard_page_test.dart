import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/ai_router_cost_dashboard_page.dart';
import 'package:my_web_app/services/ai_router_cost_dashboard_service.dart';

void main() {
  testWidgets('renders recommendation and saves selected provider', (
    tester,
  ) async {
    var saved = false;
    var savedRoi = false;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final service = AiRouterCostDashboardService(
      invoker: (body) async {
        if (body['action'] == 'ai_router.preference.set') {
          saved = true;
          expect(body['task'], 'summary');
          expect(body['provider'], 'openai');
          expect(body['model'], 'gpt-4o-mini');
          return {
            'success': true,
            'preference': {
              'task': 'summary',
              'provider': 'openai',
              'model': 'gpt-4o-mini',
              'is_enabled': true,
            },
          };
        }
        if (body['action'] == 'ai_roi.parameter.set') {
          savedRoi = true;
          expect(body['feature_key'], 'summary');
          expect(body['minutes_saved_per_success'], 45);
          return {
            'success': true,
            'parameters': {
              'feature_key': 'summary',
              'minutes_saved_per_success': 45,
              'hourly_value_usd': 60,
              'direct_cost_saving_usd_per_success': 0,
              'avoided_loss_usd_per_success': 0,
              'value_created_usd_per_success': 0,
            },
          };
        }
        return {
          'success': true,
          'generated_at': '2026-07-07T00:00:00Z',
          'overall': {
            'total_requests': 2,
            'total_cost_usd': 0.08,
            'candidate_count': 1,
          },
          'quota': {'alert_tools': []},
          'roi': {
            'currency': 'USD',
            'overall': {
              'request_count': 2,
              'success_count': 2,
              'api_cost_usd': 0.08,
              'direct_cost_reduction_usd': 60,
              'avoided_loss_usd': 0,
              'value_created_usd': 0,
              'total_benefit_usd': 60,
              'net_benefit_usd': 59.92,
              'roi_pct': 74900,
            },
            'features': [
              {
                'feature_key': 'summary',
                'request_count': 2,
                'success_count': 2,
                'api_cost_usd': 0.08,
                'direct_cost_reduction_usd': 60,
                'avoided_loss_usd': 0,
                'value_created_usd': 0,
                'total_benefit_usd': 60,
                'net_benefit_usd': 59.92,
                'roi_pct': 74900,
                'parameters': {
                  'feature_key': 'summary',
                  'minutes_saved_per_success': 30,
                  'hourly_value_usd': 60,
                  'direct_cost_saving_usd_per_success': 0,
                  'avoided_loss_usd_per_success': 0,
                  'value_created_usd_per_success': 0,
                },
              },
            ],
            'daily_trend': [
              {
                'usage_date': '2026-07-07',
                'request_count': 2,
                'success_count': 2,
                'api_cost_usd': 0.08,
                'direct_cost_reduction_usd': 60,
                'avoided_loss_usd': 0,
                'value_created_usd': 0,
                'total_benefit_usd': 60,
                'net_benefit_usd': 59.92,
                'roi_pct': 74900,
              },
            ],
          },
          'tasks': [
            {
              'task': 'summary',
              'label': 'Summary',
              'total_requests': 2,
              'recommendation': {
                'task': 'summary',
                'provider': 'openai',
                'model': 'gpt-4o-mini',
                'request_count': 2,
                'success_rate_pct': 100,
                'total_cost_usd': 0.08,
                'avg_cost_usd': 0.04,
                'score': 98,
              },
              'candidates': [
                {
                  'task': 'summary',
                  'provider': 'openai',
                  'model': 'gpt-4o-mini',
                  'request_count': 2,
                  'success_rate_pct': 100,
                  'total_cost_usd': 0.08,
                  'avg_cost_usd': 0.04,
                  'score': 98,
                },
              ],
            },
          ],
        };
      },
    );

    await tester.pumpWidget(
      MaterialApp(home: AiRouterCostDashboardPage(service: service)),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI Router Cost'), findsOneWidget);
    expect(find.text('AI feature ROI'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(
      find.byTooltip('Edit ROI assumptions for summary'),
      findsOneWidget,
    );
    await tester
        .ensureVisible(find.byTooltip('Edit ROI assumptions for summary'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit ROI assumptions for summary'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Minutes saved per successful use'),
      '45',
    );
    await tester.tap(find.text('Save assumptions'));
    await tester.pumpAndSettle();

    expect(savedRoi, isTrue);

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.textContaining('openai / gpt-4o-mini'), findsWidgets);
    await tester.ensureVisible(find.byTooltip('Apply').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Apply').last);
    await tester.pumpAndSettle();

    expect(saved, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'guest can use JevInputCostCard without calling admin-hub and sees login CTA',
    (tester) async {
      var invokeCount = 0;
      final service = AiRouterCostDashboardService(
        invoker: (_) async {
          invokeCount++;
          throw StateError('must not call admin-hub when signed out');
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          routes: <String, WidgetBuilder>{
            '/login': (_) => const Scaffold(body: Text('Login Route')),
          },
          home: AiRouterCostDashboardPage(
            service: service,
            isAuthenticatedOverride: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(invokeCount, 0);
      expect(find.text('入力を減らした場合の判断費用を比較'), findsOneWidget);
      expect(
        find.byKey(const Key('ai_router_cost_guest_banner')),
        findsOneWidget,
      );
      expect(find.text('No AI router telemetry yet'), findsNothing);

      await tester.ensureVisible(find.text('概算費用を比較'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('概算費用を比較'));
      await tester.pumpAndSettle();

      expect(find.textContaining('変更前 USD 0.016254'), findsOneWidget);
      expect(find.textContaining('変更後 USD 0.242004'), findsOneWidget);

      final loginButton =
          find.byKey(const Key('ai_router_cost_guest_login_button'));
      await tester.ensureVisible(loginButton);
      await tester.pumpAndSettle();
      await tester.tap(loginButton);
      await tester.pumpAndSettle();

      expect(find.text('Login Route'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
