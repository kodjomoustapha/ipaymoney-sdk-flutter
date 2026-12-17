import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ipay_money_flutter_sdk/ipay_money_flutter_sdk.dart';
import 'package:ipay_money_flutter_sdk/src/utils/utils.dart';

const _payment = Payment(
  authorization: 'test-key',
  name: 'Awa Test',
  amount: '1500',
  country: Country.ne,
  msisdn: '90123456',
  currency: 'XOF',
  paymentType: PaymentType.mobile,
  targetEnvironment: TargetEnvironment.sandbox,
  transactionId: 'shop-abc123',
);

void main() {
  group('IpayApi.initiatePayment', () {
    test('sends the given transaction id, headers and phone prefix', () async {
      late http.Request sent;
      final api = IpayApi(
        client: MockClient((request) async {
          sent = request;
          return http.Response('{"reference":"R1"}', 200);
        }),
      );

      final result = await api.initiatePayment(_payment);

      expect(result, {'reference': 'R1'});
      expect(sent.method, 'POST');
      expect(sent.url.path, '/api/v1/payments');
      expect(sent.headers['Authorization'], 'Bearer test-key');
      expect(sent.headers['Ipay-Target-Environment'], 'sandbox');
      expect(sent.headers['Ipay-Payment-Type'], 'mobile');
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['transaction_id'], 'shop-abc123');
      expect(body['msisdn'], '22790123456');
      expect(body['country'], 'NE');
      expect(body.containsKey('pan'), isFalse);
    });

    test('sends the card fields to the card endpoint', () async {
      late http.Request sent;
      final api = IpayApi(
        client: MockClient((request) async {
          sent = request;
          return http.Response('{"state":"AWAIT_3DS"}', 200);
        }),
      );

      await api.initiatePayment(
        _payment.copyWith(
          paymentType: PaymentType.card,
          pan: '4111111111111111',
          exp: '12/30',
          cvv: '123',
        ),
      );

      expect(sent.url.path, '/api/v1/payments/bank_card_payment');
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['payment_option'], 'card');
      expect(body['pan'], '4111111111111111');
    });

    test('refuses a payment without a transaction id', () async {
      var calls = 0;
      final api = IpayApi(
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );

      await expectLater(
        api.initiatePayment(
          const Payment(
            authorization: 'test-key',
            country: Country.ne,
            paymentType: PaymentType.mobile,
            targetEnvironment: TargetEnvironment.sandbox,
          ),
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    });

    test('turns an HTML error page into an IpayPaymentException', () async {
      final api = IpayApi(
        client: MockClient(
          (_) async => http.Response('<html>Bad Gateway</html>', 502),
        ),
      );

      await expectLater(
        api.initiatePayment(_payment),
        throwsA(
          isA<IpayPaymentException>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.message, 'message', 'Erreur inconnue'),
        ),
      );
    });

    test('keeps the API error message', () async {
      final api = IpayApi(
        client: MockClient(
          (_) async => http.Response('{"message":"Solde insuffisant"}', 422),
        ),
      );

      await expectLater(
        api.initiatePayment(_payment),
        throwsA(
          isA<IpayPaymentException>().having(
            (e) => e.message,
            'message',
            'Solde insuffisant',
          ),
        ),
      );
    });
  });

  test('threeDsChallengeUrl encodes the base64 challenge', () async {
    final api = IpayApi(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'term_url_get': 'https://acs.example.test/term',
            'acs_url': 'https://acs.example.test/challenge?x=1',
            'base64_encoded_cqeq': 'ab+c/d==',
            'notification_url': 'https://shop.example.test/notify',
          }),
          200,
        ),
      ),
    );

    final url = await api.threeDsChallengeUrl(
      authorization: 'test-key',
      targetEnvironment: TargetEnvironment.sandbox,
      orderReference: 'O1',
      reference: 'R1',
      paymentReference: 'P1',
    );

    expect(url.queryParameters['base64_encoded_cqeq'], 'ab+c/d==');
    expect(
      url.queryParameters['acs_url'],
      'https://acs.example.test/challenge?x=1',
    );
    expect(url.toString(), contains('ab%2Bc%2Fd%3D%3D'));
  });

  group('getTransactionStatusEnum', () {
    test('only succeeded is a success', () {
      expect(
        getTransactionStatusEnum('succeeded'),
        TransactionStatus.succeeded,
      );
      expect(
        getTransactionStatusEnum('SUCCEEDED'),
        TransactionStatus.succeeded,
      );
      expect(getTransactionStatusEnum('pending'), TransactionStatus.pending);
      expect(
        getTransactionStatusEnum('initiated'),
        TransactionStatus.initiated,
      );
      expect(getTransactionStatusEnum('failed'), TransactionStatus.failed);
    });

    test('an unknown or missing status is a failure', () {
      for (final status in ['cancelled', 'expired', 'error', '', null]) {
        expect(
          getTransactionStatusEnum(status),
          TransactionStatus.failed,
          reason: '$status',
        );
      }
    });
  });

  test('generateTransactionId makes a 20 character suffix', () {
    final id = generateTransactionId('shop', random: Random(1));
    expect(id, matches(RegExp(r'^shop-[a-zA-Z0-9]{20}$')));
    expect(generateTransactionId('shop'), isNot(generateTransactionId('shop')));
  });
}
