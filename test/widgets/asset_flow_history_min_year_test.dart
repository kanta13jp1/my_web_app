import 'package:flutter_test/flutter_test.dart';
import 'package:my_web_app/pages/asset_management_page.dart';

void main() {
  group('assetFlowHistoryMinYear', () {
    test('is 2000 so old receipts can be recorded', () {
      expect(assetFlowHistoryMinYear, 2000);
    });

    test('2015-02-01 is within the selectable range', () {
      final firstDate = DateTime(assetFlowHistoryMinYear, 1, 1);
      final receiptDate = DateTime(2015, 2, 1);
      expect(receiptDate.isBefore(firstDate), isFalse);
    });
  });
}
