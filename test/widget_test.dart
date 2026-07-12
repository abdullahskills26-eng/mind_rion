import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mind_rion/main.dart';

void main() {
  testWidgets('Mindrion app renders its restoring screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: MindrionApp()));
    await tester.pump();
    expect(find.text('Mindrion'), findsOneWidget);
  });
}
