import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/widgets/blog_reading_theme.dart';
import 'package:my_web_app/widgets/landing_page_content.dart';

void main() {
  test('blog trial route lands on the LP trial section with blog UTM', () {
    final uri = Uri.parse(blogTrialRoute);
    expect(uri.path, '/');
    expect(LandingPage.shouldFocusTrialForUri(uri), isTrue);
    expect(LandingPage.analyticsEnabledForUri(uri), isTrue);
    expect(uri.queryParameters['utm_source'], 'blog');
    expect(uri.queryParameters['utm_medium'], 'cta');
    expect(uri.queryParameters['utm_campaign'], 'blog_trial');
  });
}
