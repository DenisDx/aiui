import 'package:aiui/main.dart';
import 'package:aiui/presentation/chat_demo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the shell shows the prepared chat demo', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AiuiApp());
    await tester.pump();

    expect(find.byType(ChatPreparedDemoPage), findsOneWidget);
    expect(find.text('aiui chat demo'), findsOneWidget);
  });
}
