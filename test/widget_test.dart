import 'package:flutter_test/flutter_test.dart';

import 'package:foodsensor/main.dart';

void main() {
  testWidgets('Withings demo renders initial state', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('FoodSensor Demo'), findsOneWidget);
    expect(find.text('Withings にログイン'), findsOneWidget);
    expect(find.text('未接続'), findsOneWidget);
    expect(find.text('未取得'), findsOneWidget);
  });
}
