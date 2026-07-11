import 'package:flutter_test/flutter_test.dart';
import 'package:mind_rion/main.dart';

void main() {
  testWidgets('Mindrion app renders auth screen', (WidgetTester tester) async {
    await tester.pumpWidget(const MindrionApp());
    expect(find.text('Mindrion'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
  });
}