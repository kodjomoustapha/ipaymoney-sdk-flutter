import 'package:flutter_test/flutter_test.dart';
import 'package:ipay_money_flutter_sdk/ipay_money_flutter_sdk.dart';

import 'package:ipay_money_flutter_sdk_example/main.dart';

void main() {
  testWidgets('the example shows the payment form', (tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();

    expect(find.byType(IpayPaymentsWidget), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
