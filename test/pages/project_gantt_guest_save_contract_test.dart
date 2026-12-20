import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'ProjectGanttPage prompts login instead of silent no-op for guests',
    () {
      final source = File(
        'lib/pages/project_gantt_page.dart',
      ).readAsStringSync();

      final helperStart = source.indexOf('void _showProjectLoginPrompt()');
      final saveStart = source.indexOf('Future<void> _saveProject()');
      final updateStart = source.indexOf('Future<void> _updateProjectStatus(');
      final moveStart = source.indexOf('void _queueWbsTaskOwnerMove(');

      expect(helperStart, greaterThanOrEqualTo(0));
      expect(saveStart, greaterThan(helperStart));
      expect(updateStart, greaterThan(saveStart));
      expect(moveStart, greaterThan(updateStart));

      final helperBody = source.substring(helperStart, saveStart);
      expect(helperBody, contains("pushNamed('/login')"));
      expect(helperBody, contains('ログインが必要です'));

      final saveBody = source.substring(saveStart, updateStart);
      expect(saveBody, contains('if (user == null)'));
      expect(saveBody, contains('_showProjectLoginPrompt();'));

      final updateBody = source.substring(updateStart, moveStart);
      expect(updateBody, contains('_supabase.auth.currentUser == null'));
      expect(updateBody, contains('_showProjectLoginPrompt();'));
    },
  );
}
