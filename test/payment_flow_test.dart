import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ipay_money_flutter_sdk/ipay_money_flutter_sdk.dart';

/// A fake i-pay.money: records the requests and answers from [handler].
class _FakeServer {
  _FakeServer(this.handler);

  final Future<http.Response> Function(http.Request request) handler;
  final requests = <http.Request>[];

  IpayApi get api => IpayApi(
    client: MockClient((request) {
      requests.add(request);
      return handler(request);
    }),
  );

  List<http.Request> get payments =>
      requests.where((r) => r.method == 'POST').toList();

  List<String> get transactionIds =>
      payments
          .map((r) => (jsonDecode(r.body) as Map)['transaction_id'] as String)
          .toList();
}

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

Future<List<Map<String, dynamic>>> _pay(
  WidgetTester tester,
  _FakeServer server, {
  PaymentType type = PaymentType.mobile,
}) async {
  final results = <Map<String, dynamic>>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder:
            (context) => Scaffold(
              body: TextButton(
                onPressed: () {
                  (IpayPayments(
                    amount: '1500',
                    authorization: 'test-key',
                    msisdn: '90123456',
                    name: 'Awa Test',
                    paymentType: type,
                    country: Country.ne,
                    currency: 'XOF',
                    targetEnvironment: TargetEnvironment.sandbox,
                    timeOut: 10,
                    referencePrefix: 'shop',
                    pan: '4111111111111111',
                    exp: '12/30',
                    cvv: '123',
                  )..api = server.api).ipayPayment(
                    context: context,
                    callback:
                        (result) => results.add(
                          jsonDecode(result) as Map<String, dynamic>,
                        ),
                  );
                },
                child: const Text('Payer'),
              ),
            ),
      ),
    ),
  );
  await tester.tap(find.text('Payer'));
  await tester.pump();
  await tester.pump();
  return results;
}

/// Lets the status polling run for [seconds].
Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a paid order reports success with its references', (
    tester,
  ) async {
    var enquiries = 0;
    final server = _FakeServer((request) async {
      if (request.method == 'POST') {
        return _json({'reference': 'R1', 'public_reference': 'PUB1'});
      }
      enquiries++;
      return _json({'status': enquiries < 2 ? 'pending' : 'succeeded'});
    });

    final results = await _pay(tester, server);
    await _wait(tester, 5);

    expect(server.payments, hasLength(1));
    expect(results, [
      {
        'status': 'success',
        'transaction_id': server.transactionIds.single,
        'reference': 'R1',
        'public_reference': 'PUB1',
      },
    ]);
    expect(server.transactionIds.single, matches(r'^shop-[a-zA-Z0-9]{20}$'));
  });

  testWidgets('an unknown status is shown and reported as a failure', (
    tester,
  ) async {
    final server = _FakeServer((request) async {
      if (request.method == 'POST') return _json({'reference': 'R1'});
      return _json({'status': 'cancelled'});
    });

    final results = await _pay(tester, server);
    await _wait(tester, 2);

    expect(find.text('Paiement effectué avec succès'), findsNothing);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    expect(results.single['status'], 'failed');
    expect(results.single['reference'], 'R1');
  });

  testWidgets('a failed request is not sent again by itself', (tester) async {
    final server = _FakeServer(
      (_) async => http.Response('<html>Bad Gateway</html>', 502),
    );

    final results = await _pay(tester, server);
    await _wait(tester, 30);

    expect(server.payments, hasLength(1));
    await tester.tap(find.text('Retour'));
    await tester.pumpAndSettle();
    expect(results.single['status'], 'failed');
    expect(results.single['transaction_id'], server.transactionIds.single);
  });

  testWidgets('retrying after a network error keeps the transaction id', (
    tester,
  ) async {
    var attempts = 0;
    final server = _FakeServer((request) async {
      if (request.method == 'POST') {
        attempts++;
        if (attempts == 1) throw http.ClientException('offline');
        return _json({'reference': 'R1'});
      }
      return _json({'status': 'succeeded'});
    });

    final results = await _pay(tester, server);
    await _wait(tester, 1);
    expect(find.text('Réessayer'), findsOneWidget);

    await tester.tap(find.text('Réessayer'));
    await _wait(tester, 4);

    expect(server.payments, hasLength(2));
    expect(server.transactionIds.toSet(), hasLength(1));
    expect(results.single['status'], 'success');
  });

  testWidgets('a card payment without 3-D Secure still reports its outcome', (
    tester,
  ) async {
    final server = _FakeServer((request) async {
      if (request.method == 'POST') {
        return _json({'state': 'CAPTURED', 'reference': 'R1'});
      }
      return _json({'status': 'failed'});
    });

    final results = await _pay(tester, server, type: PaymentType.card);
    await _wait(tester, 2);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    expect(results.single['status'], 'failed');
    expect(results.single['reference'], 'R1');
  });
}
