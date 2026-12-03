import 'package:aiui/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the placeholder shell renders', (WidgetTester tester) async {
    await tester.pumpWidget(const AiuiApp());

    expect(find.byType(AiuiPlaceholderPage), findsOneWidget);
    expect(find.text('aiui'), findsNWidgets(2));
  });
}
