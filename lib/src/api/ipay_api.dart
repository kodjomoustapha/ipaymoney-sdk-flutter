import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:ipay_money_flutter_sdk/src/models/payment.dart';
import 'package:ipay_money_flutter_sdk/src/utils/exceptions.dart';
import 'package:ipay_money_flutter_sdk/src/utils/utils.dart';

const _apiBaseUrl = 'https://i-pay.money/api/v1';

/// The i-pay.money calls the SDK makes.
///
/// Each method sends exactly one request: nothing is retried behind the
/// caller's back, so a payment is never initiated twice by accident.
class IpayApi {
  IpayApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// Starts a payment.
  ///
  /// [Payment.transactionId] must already be set: the caller makes it once,
  /// before the first attempt, and sends the same one on every retry.
  Future<Map<String, dynamic>> initiatePayment(Payment payment) async {
    final transactionId = payment.transactionId;
    if (transactionId == null || transactionId.isEmpty) {
      throw ArgumentError.value(
        transactionId,
        'payment.transactionId',
        'must be set before initiating a payment',
      );
    }
    final isCard = payment.paymentType == PaymentType.card;
    final response = await _client.post(
      Uri.parse(
        isCard
            ? '$_apiBaseUrl/payments/bank_card_payment'
            : '$_apiBaseUrl/payments',
      ),
      headers: _headers(
        authorization: payment.authorization!,
        targetEnvironment: payment.targetEnvironment!.name,
        paymentType: ipayPaymentType(payment.paymentType!),
      ),
      body: json.encode({
        "customer_name": payment.name,
        "currency": payment.currency ?? "XOF",
        "country": payment.country!.name.toUpperCase(),
        "amount": payment.amount,
        "transaction_id": transactionId,
        "msisdn":
            '${countryPrefixes[payment.country] ?? '227'}${payment.msisdn}',
        if (payment.paymentType == PaymentType.boa) "payment_option": "sta",
        if (isCard) ...{
          "payment_option": "card",
          "pan": payment.pan,
          "exp": payment.exp,
          "cvv": payment.cvv,
        },
        if (payment.paymentType == PaymentType.myNita)
          "payment_option": "nita_online",
      }),
    );
    return _decode('initiatePayment', response);
  }

  /// Sends the device information of a card payment waiting for 3-D Secure
  /// and returns the URL of the challenge page.
  Future<Uri> threeDsChallengeUrl({
    required String authorization,
    required TargetEnvironment targetEnvironment,
    required String orderReference,
    required String reference,
    required String paymentReference,
  }) async {
    final response = await _client.post(
      Uri.parse('$_apiBaseUrl/payments/send_device_information'),
      headers: _headers(
        authorization: authorization,
        targetEnvironment: targetEnvironment.name,
        paymentType: 'card',
      ),
      body: json.encode({
        "reference": reference,
        "order_reference": orderReference,
        "payment_reference": paymentReference,
      }),
    );
    final body = _decode('threeDsChallengeUrl', response);
    // Encoded by Uri: the base64 value may hold '+', '/' and '='.
    return Uri.parse('${body['term_url_get']}').replace(
      queryParameters: {
        'acs_url': '${body['acs_url']}',
        'base64_encoded_cqeq': '${body['base64_encoded_cqeq']}',
        'challenge_notification_url': '${body['notification_url']}',
      },
    );
  }

  /// Reads the state of the payment [Payment.reference].
  Future<Map<String, dynamic>> paymentEnquiry(Payment payment) async {
    final response = await _client.get(
      Uri.parse('$_apiBaseUrl/payments/${payment.reference}'),
      headers: _headers(
        authorization: payment.authorization!,
        targetEnvironment: payment.targetEnvironment!.name,
        paymentType: ipayPaymentType(payment.paymentType!),
      ),
    );
    return _decode('paymentEnquiry', response);
  }

  Map<String, String> _headers({
    required String authorization,
    required String targetEnvironment,
    required String paymentType,
  }) => {
    'Ipay-Target-Environment': targetEnvironment,
    'Ipay-Payment-Type': paymentType,
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $authorization',
  };

  /// Returns the JSON body of a 200, or throws [IpayPaymentException],
  /// also when the body is not JSON (an HTML gateway page, for instance).
  Map<String, dynamic> _decode(String call, http.Response response) {
    logger('$call(statusCode : ${response.statusCode}) : ${response.body}');
    Object? body;
    try {
      body = jsonDecode(response.body);
    } on FormatException {
      body = null;
    }
    if (response.statusCode == 200 && body is Map<String, dynamic>) {
      return body;
    }
    final message = body is Map<String, dynamic> ? body['message'] : null;
    throw IpayPaymentException(
      message: message is String ? message : 'Erreur inconnue',
      statusCode: response.statusCode,
      reasonPhrase: response.reasonPhrase,
    );
  }
}

String ipayPaymentType(PaymentType paymentType) {
  switch (paymentType) {
    case PaymentType.boa:
      return "sta";
    case PaymentType.myNita:
      return "nita_online";
    default:
      return paymentType.name.toLowerCase();
  }
}
