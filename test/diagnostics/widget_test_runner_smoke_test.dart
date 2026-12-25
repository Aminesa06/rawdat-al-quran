import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('minimal widget test runner smoke test', (tester) async {
    // ignore: avoid_print
    print('[widget-smoke] TEST BODY STARTED');

    expect(1 + 1, 2);

    // ignore: avoid_print
    print('[widget-smoke] TEST BODY COMPLETED');
  });
}
