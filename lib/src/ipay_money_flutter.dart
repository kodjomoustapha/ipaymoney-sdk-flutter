import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ipay_money_flutter_sdk/ipay_money_flutter_sdk.dart';
import 'package:ipay_money_flutter_sdk/src/utils/formaters.dart';
import 'package:ipay_money_flutter_sdk/src/utils/utils.dart';
import 'package:ipay_money_flutter_sdk/src/utils/validators.dart';
import 'package:ipay_money_flutter_sdk/src/widgets/payment_option_widget.dart';
import 'package:ipay_money_flutter_sdk/src/widgets/payment_type_info_widget.dart';
import 'package:webview_flutter/webview_flutter.dart';

class IpayPayments {
  /// the amount of the payment
  String amount;

  /// the authorization token for the payment
  String authorization;

  /// the country where the payment is being made
  Country country;

  /// the currency of the payment
  String currency;

  /// the msisdn (mobile phone number) of the payer
  String msisdn;

  /// the name of the payer
  String name;

  /// the timeout for the payment enquiry
  int timeOut;

  /// the target environment (live or sandbox) for the payment
  TargetEnvironment targetEnvironment;

  /// the type of payment (card , alIzza or mobile money)
  PaymentType paymentType;

  /// the card CVV for a card payment
  String cvv;

  /// the card expiration date for a card payment
  String exp;

  /// the card number for a card payment
  String pan;

  ///The reference sufix that let you track the type of the transaction.
  String referencePrefix;

  @Deprecated('Use transactionId instead')
  String? get transationId => transactionId;
  @Deprecated('Use transactionId instead')
  set transationId(String? value) => transactionId = value;

  String? transactionId;

  String? paymentSucceededMsg;

  String? paymentFailedMsg;

  /// Custom message displayed when payment times out
  String? paymentTimeoutMsg;

  /// Custom icon displayed when payment times out
  IconData? paymentTimeoutIcon;

  IpayPayments({
    required this.amount,
    required this.authorization,
    required this.msisdn,
    required this.name,
    required this.paymentType,
    required this.country,
    required this.currency,
    required this.targetEnvironment,
    this.timeOut = 60,
    this.cvv = '',
    this.exp = '',
    this.pan = '',
    this.referencePrefix = 'ipay',
    this.transactionId,
    this.paymentSucceededMsg,
    this.paymentFailedMsg,
    this.paymentTimeoutMsg,
    this.paymentTimeoutIcon,
  });

  /// The i-pay.money client. Leave it out: it is there for tests.
  @visibleForTesting
  IpayApi? api;

  Future<void> ipayPayment({
    required BuildContext context,
    required void Function(String) callback,
  }) async {
    final prefix = referencePrefix
        .replaceAll(' ', '')
        .replaceAll(RegExp(r'[^a-zA-Z0-9 .()\-\s]'), '-');
    final payment = Payment(
      cvv: cvv,
      pan: pan,
      exp: exp,
      amount: amount,
      authorization: authorization,
      country: country,
      currency: currency,
      msisdn: msisdn,
      name: name,
      targetEnvironment: targetEnvironment,
      paymentType: paymentType,
      timeOut: timeOut,
      referencePrefix: prefix,
      // Made once, here: a retry sends the same id, never a new payment.
      transactionId: transactionId ?? generateTransactionId(prefix),
    );

    final flow = IpayPaymentFlow(
      payment: payment,
      api: api ?? IpayApi(),
      callback: callback,
      paymentSucceededMsg: paymentSucceededMsg,
      paymentFailedMsg: paymentFailedMsg,
      paymentTimeoutMsg: paymentTimeoutMsg,
      paymentTimeoutIcon: paymentTimeoutIcon,
    );
    if (payment.paymentType == PaymentType.card) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => flow,
      );
    } else {
      await showModalBottomSheet(
        enableDrag: false,
        elevation: 5,
        isDismissible: false,
        backgroundColor: Colors.transparent,
        context: context,
        builder: (_) => flow,
      );
    }
  }
}

/// Starts the payment, then hands over to the card 3-D Secure page or to
/// the status screen.
class IpayPaymentFlow extends StatefulWidget {
  const IpayPaymentFlow({
    super.key,
    required this.payment,
    required this.api,
    required this.callback,
    this.paymentSucceededMsg,
    this.paymentFailedMsg,
    this.paymentTimeoutMsg,
    this.paymentTimeoutIcon,
  });

  final Payment payment;
  final IpayApi api;
  final void Function(String) callback;
  final String? paymentSucceededMsg;
  final String? paymentFailedMsg;
  final String? paymentTimeoutMsg;
  final IconData? paymentTimeoutIcon;

  @override
  State<IpayPaymentFlow> createState() => _IpayPaymentFlowState();
}

class _IpayPaymentFlowState extends State<IpayPaymentFlow> {
  Object? _error;
  Map<String, dynamic>? _initiated;
  Uri? _challengeUrl;

  bool get _isCard => widget.payment.paymentType == PaymentType.card;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Sends one request per call: a retry is the user's choice, with the
  /// same transaction id.
  Future<void> _start() async {
    setState(() => _error = null);
    try {
      final initiated =
          _initiated ?? await widget.api.initiatePayment(widget.payment);
      if (!mounted) return;
      setState(() => _initiated = initiated);
      if (_isCard && initiated['state'] == 'AWAIT_3DS') {
        final url = await widget.api.threeDsChallengeUrl(
          authorization: widget.payment.authorization!,
          targetEnvironment: widget.payment.targetEnvironment!,
          orderReference: '${initiated['order_reference']}',
          reference: '${initiated['reference']}',
          paymentReference: '${initiated['payment_reference']}',
        );
        if (!mounted) return;
        setState(() => _challengeUrl = url);
      }
    } catch (error, stackTrace) {
      logger('IpayPaymentFlow: $error\n$stackTrace');
      if (mounted) setState(() => _error = error);
    }
  }

  void _giveUp() {
    widget.callback(
      ipayCallbackResult(
        'failed',
        transactionId: widget.payment.transactionId,
        reference: _initiated?['reference']?.toString(),
        publicReference: _initiated?['public_reference']?.toString(),
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return _noConnectionWidgetPlus(context, error, _start, _giveUp);
    }
    final initiated = _initiated;
    final waitingFor3ds =
        _isCard && initiated?['state'] == 'AWAIT_3DS' && _challengeUrl == null;
    if (initiated == null || waitingFor3ds) {
      return Column(
        mainAxisAlignment:
            _isCard ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: const [CircularProgressIndicator(color: primaryColor)],
      );
    }
    final reference = '${initiated['reference']}';
    final publicReference = initiated['public_reference']?.toString();
    final challengeUrl = _challengeUrl;
    if (challengeUrl != null) {
      return IpayVisaMasterCard(
        payment: widget.payment,
        api: widget.api,
        reference: reference,
        publicReference: publicReference ?? '',
        url: challengeUrl.toString(),
        callback: widget.callback,
      );
    }
    // Mobile money, wallets, and a card that needs no 3-D Secure: follow
    // the payment until it settles.
    return IpayConsumer(
      api: widget.api,
      callback: widget.callback,
      payment: widget.payment,
      reference: reference,
      publicReference: publicReference ?? '',
      paymentSucceededMsg: widget.paymentSucceededMsg,
      paymentFailedMsg: widget.paymentFailedMsg,
      paymentTimeoutMsg: widget.paymentTimeoutMsg,
      paymentTimeoutIcon: widget.paymentTimeoutIcon,
      nitaCode: initiated['meta_data']?['code'],
    );
  }
}

class IpayConsumer extends StatefulWidget {
  final IpayApi? api;
  final String reference;
  final Payment payment;
  final String publicReference;
  final String? paymentSucceededMsg;
  final String? paymentFailedMsg;
  final String? paymentTimeoutMsg;
  final IconData? paymentTimeoutIcon;
  final String? nitaCode;
  final void Function(String) callback;
  const IpayConsumer({
    this.api,
    required this.payment,
    required this.publicReference,
    required this.reference,
    required this.callback,
    required this.paymentSucceededMsg,
    required this.paymentFailedMsg,
    this.paymentTimeoutMsg,
    this.paymentTimeoutIcon,
    required this.nitaCode,
    super.key,
  });

  @override
  State<IpayConsumer> createState() => _IpayConsumerState();
}

class _IpayConsumerState extends State<IpayConsumer>
    with SingleTickerProviderStateMixin {
  late final IpayApi _api = widget.api ?? IpayApi();
  late final Payment _payment = Payment(
    timeOut: widget.payment.timeOut,
    targetEnvironment: widget.payment.targetEnvironment,
    paymentType: widget.payment.paymentType,
    authorization: widget.payment.authorization,
    reference: widget.reference,
  );
  late TransactionStatus _transactionStatus = TransactionStatus.pending;
  Timer? _successTimer;
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _scaleAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.elasticOut,
    );
    _init();
  }

  @override
  void dispose() {
    _successTimer?.cancel();
    _animController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    if (!mounted) return;
    final status = await _checkStatus(_payment, _api, () => mounted);
    if (mounted) {
      setState(() {
        _transactionStatus = status;
      });
      _animController.forward();
      if (status == TransactionStatus.succeeded) {
        _successTimer = Timer(const Duration(seconds: 2), () {
          if (mounted) _finish('success');
        });
      }
    }
  }

  /// Gives the outcome to the integrator, with the references to check it
  /// server side, and closes the sheet.
  void _finish(String status) {
    _successTimer?.cancel();
    widget.callback(
      ipayCallbackResult(
        status,
        transactionId: widget.payment.transactionId,
        reference: widget.reference,
        publicReference: widget.publicReference,
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (mounted) {
          _finish('failed');
        }
      },
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(24),
          ),
        ),
        width: double.infinity,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: _buildContent(),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: IpayCertificationFlag(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    switch (_transactionStatus) {
      case TransactionStatus.succeeded:
        return _buildSuccessView();
      case TransactionStatus.failed:
        return _buildFailedView();
      case TransactionStatus.timeout:
        return _buildTimeoutView();
      case TransactionStatus.connectionError:
        return _buildConnectionErrorView();
      case TransactionStatus.pending:
      case TransactionStatus.initiated:
        return _buildPendingView();
    }
  }

  Widget _buildSuccessView() {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_rounded,
              color: primaryColor,
              size: 50,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            widget.paymentSucceededMsg ?? 'Paiement effectué avec succès',
            style: const TextStyle(
              color: Color(0xFF1A1A2E),
              fontWeight: FontWeight.w600,
              fontSize: 20,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Réf: ${widget.publicReference}',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFailedView() {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.close_rounded, color: Colors.red, size: 50),
          ),
          const SizedBox(height: 24),
          Text(
            widget.paymentFailedMsg ?? 'La transaction a échoué',
            style: const TextStyle(
              color: Color(0xFF1A1A2E),
              fontWeight: FontWeight.w600,
              fontSize: 20,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'Veuillez reprendre le paiement',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              onPressed: () {
                if (mounted) {
                  _finish('failed');
                }
              },
              child: const Text(
                'Fermer',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeoutView() {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              widget.paymentTimeoutIcon ?? Icons.timer_off_rounded,
              color: Colors.amber.shade700,
              size: 44,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            widget.paymentTimeoutMsg ?? 'Le délai de la transaction a expiré',
            style: const TextStyle(
              color: Color(0xFF1A1A2E),
              fontWeight: FontWeight.w600,
              fontSize: 20,
            ),
            textAlign: TextAlign.center,
          ),
          if (widget.paymentTimeoutMsg == null) ...[
            const SizedBox(height: 8),
            Text(
              'La transaction n\'a pas pu être confirmée dans le temps imparti.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ],
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
              onPressed: () {
                if (mounted) {
                  _finish('timeout');
                }
              },
              child: const Text(
                'Fermer',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionErrorView() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: Colors.orange.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.wifi_off_rounded,
            color: Colors.orange,
            size: 44,
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Connexion instable',
          style: TextStyle(
            color: Color(0xFF1A1A2E),
            fontWeight: FontWeight.w600,
            fontSize: 20,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Vérifiez votre connexion internet et réessayez.',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
            onPressed: () {
              setState(() {
                _transactionStatus = TransactionStatus.pending;
              });
              _animController.reset();
              _init();
            },
            child: const Text(
              'Réessayer',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () {
            if (mounted) {
              _finish('failed');
            }
          },
          child: Text(
            'Annuler',
            style: TextStyle(
              color: Colors.grey.shade600,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPendingView() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // Animated progress indicator
        SizedBox(
          width: 64,
          height: 64,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: primaryColor,
            backgroundColor: primaryColor.withValues(alpha: 0.15),
          ),
        ),
        const SizedBox(height: 28),
        const Text(
          'Transaction en cours',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 20,
            color: Color(0xFF1A1A2E),
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        // Payment type specific instructions
        _buildPaymentInstructions(),
        // Reference code for alizza/boa
        if (_payment.paymentType == PaymentType.alizza ||
            _payment.paymentType == PaymentType.boa) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                Text(
                  'Code de référence',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.publicReference,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 24,
                    letterSpacing: 1.5,
                    color: Color(0xFF1A1A2E),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
        // MyNita reference code
        if (_payment.paymentType == PaymentType.myNita &&
            widget.nitaCode != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                Text(
                  'Référence',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  widget.nitaCode!,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 22,
                    letterSpacing: 1,
                    color: Color(0xFF1A1A2E),
                  ),
                  textAlign: TextAlign.center,
                ),
                IconButton(
                  icon: const Icon(Icons.copy, size: 20),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: widget.nitaCode!));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Référence copiée dans le presse-papiers',
                          ),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPaymentInstructions() {
    final textStyle = TextStyle(
      color: Colors.grey.shade700,
      fontSize: 15,
      height: 1.5,
    );

    switch (_payment.paymentType) {
      case PaymentType.amanata:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Connectez-vous sur votre compte Amanata pour valider la transaction.',
            style: textStyle,
            textAlign: TextAlign.center,
          ),
        );
      case PaymentType.myNita:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text.rich(
            TextSpan(
              style: textStyle,
              children: const [
                TextSpan(text: 'Connectez-vous à votre compte '),
                TextSpan(
                  text: 'MyNita',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: ', allez dans '),
                TextSpan(
                  text: 'Services Paiement ',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: 'ensuite'),
                TextSpan(
                  text: ' En ligne',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: ' puis validez la transaction.'),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        );
      case PaymentType.mobile:
        if (widget.payment.country == Country.ne &&
            zamani2FirstNumbersList.any(
              (e) => widget.payment.msisdn!.startsWith(e),
            )) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text.rich(
              TextSpan(
                style: textStyle,
                children: const [
                  TextSpan(text: 'Tapez '),
                  TextSpan(
                    text: '#146#',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  ),
                  TextSpan(text: ' pour valider la transaction.'),
                ],
              ),
              textAlign: TextAlign.center,
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Validez le push que vous avez reçu sur votre téléphone.',
            style: textStyle,
            textAlign: TextAlign.center,
          ),
        );
      case PaymentType.alizza:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Rendez-vous dans un centre AL IZZA avec le code ci-dessous.',
            style: textStyle,
            textAlign: TextAlign.center,
          ),
        );
      case PaymentType.boa:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Rendez-vous dans un centre BOA avec le code ci-dessous.',
            style: textStyle,
            textAlign: TextAlign.center,
          ),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class IpayVisaMasterCard extends StatefulWidget {
  final IpayApi? api;
  final String url;
  final String reference;
  final Payment payment;
  final String publicReference;
  final void Function(String) callback;
  const IpayVisaMasterCard({
    this.api,
    required this.callback,
    super.key,
    required this.reference,
    required this.payment,
    required this.publicReference,
    required this.url,
  });

  @override
  State<IpayVisaMasterCard> createState() => _IpayVisaMasterCardState();
}

class _IpayVisaMasterCardState extends State<IpayVisaMasterCard> {
  late final IpayApi _api = widget.api ?? IpayApi();
  late WebViewController _controller;
  bool _checking = false;
  bool _done = false;
  late final Payment _payment = Payment(
    timeOut: widget.payment.timeOut,
    targetEnvironment: widget.payment.targetEnvironment,
    paymentType: widget.payment.paymentType,
    authorization: widget.payment.authorization,
    reference: widget.reference,
  );
  @override
  void initState() {
    _controller =
        WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(const Color(0x00000000))
          ..setNavigationDelegate(
            NavigationDelegate(
              onPageFinished: (data) async {
                if (!mounted || _checking || _done) return;
                if (data.startsWith(
                  'https://i-pay.money/api/sdk/v1/emv_challenges?reference=${widget.reference}',
                )) {
                  setState(() => _checking = true);
                  final status = await _checkStatus(
                    _payment,
                    _api,
                    () => mounted,
                  );
                  if (!mounted) return;
                  // Every outcome is reported, not only a success.
                  _finish(switch (status) {
                    TransactionStatus.succeeded => 'success',
                    TransactionStatus.timeout => 'timeout',
                    _ => 'failed',
                  });
                }
              },
            ),
          )
          ..loadRequest(Uri.parse(widget.url));
    super.initState();
  }

  void _finish(String status) {
    if (_done) return;
    _done = true;
    widget.callback(
      ipayCallbackResult(
        status,
        transactionId: widget.payment.transactionId,
        reference: widget.reference,
        publicReference: widget.publicReference,
      ),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) _finish('failed');
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              tooltip: 'Fermer',
              icon: const Icon(Icons.close),
              onPressed: () => _finish('failed'),
            ),
          ],
        ),
        body: SafeArea(
          child: Stack(
            children: [
              WebViewWidget(controller: _controller),
              if (_checking)
                const ColoredBox(
                  color: Colors.white70,
                  child: Center(
                    child: CircularProgressIndicator(color: primaryColor),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<TransactionStatus> _checkStatus(
  Payment payment,
  IpayApi api,
  bool Function() isActive,
) async {
  TransactionStatus status = TransactionStatus.pending;
  int timer = 0;
  int consecutiveRetries = 0;
  await Future.delayed(const Duration(milliseconds: 100));
  await Future.doWhile(() async {
    if (!isActive()) return false;
    await Future.delayed(const Duration(milliseconds: 800));
    if (!isActive()) return false;
    timer++;
    logger('_checkStatus timer : $timer');

    if (timer >= (payment.timeOut ?? 60)) {
      status = TransactionStatus.timeout;
      return false;
    }

    try {
      final value = await api.paymentEnquiry(payment);
      logger('_checkStatus status : ${value['status']}');
      status = getTransactionStatusEnum(value['status']?.toString());
      consecutiveRetries = 0;

      if (status != TransactionStatus.pending &&
          status != TransactionStatus.initiated) {
        return false;
      }
    } catch (error) {
      logger('_checkStatus error : $error');
      consecutiveRetries++;
      if (consecutiveRetries >= 3) {
        status = TransactionStatus.connectionError;
        return false;
      }
    }
    return true;
  });
  return status;
}

Widget _noConnectionWidget({String? message}) {
  return Column(
    children: [
      Text(
        message ??
            'Connexion internet non disponible ou instable veuillez réessayer.',
        style: const TextStyle(
          color: Colors.red,
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
        textAlign: TextAlign.center,
      ),

      Padding(
        padding: EdgeInsets.all(8.0),
        child: Icon(
          message == null
              ? Icons.signal_cellular_connected_no_internet_4_bar
              : Icons.error,
          color: Colors.red,
          size: 50,
        ),
      ),
    ],
  );
}

Widget _noConnectionWidgetPlus(
  BuildContext context,
  Object error,
  void Function()? onPressed,
  void Function() onGiveUp,
) {
  return Scaffold(
    body: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (error is IpayPaymentException) ...[
          _noConnectionWidget(
            message: 'Une erreur est survenue veuillez réessayer.',
          ),
        ] else
          _noConnectionWidget(),

        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (error is! IpayPaymentException)
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 30,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 3,
                    shadowColor: primaryColor.withValues(alpha: 0.3),
                  ),
                  onPressed: onPressed,
                  child: const Text(
                    'Réessayer',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: 14,
                    horizontal: 30,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 3,
                  shadowColor: primaryColor.withValues(alpha: 0.3),
                ),
                onPressed: onGiveUp,
                child: const Text(
                  'Retour',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class IpayCertificationFlag extends StatelessWidget {
  const IpayCertificationFlag({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text("Paiement sécurisé par", style: TextStyle(fontSize: 9)),
          const SizedBox(width: 10),
          Image.memory(base64Decode(ipayLogoBase64), height: 23),
          const SizedBox(width: 4),
          const Icon(Icons.lock, color: primaryColor, size: 15),
          Image.memory(base64Decode(pcidssLogoBase64), height: 23),
        ],
      ),
    );
  }
}

class IpayPaymentsWidget extends StatefulWidget {
  /// the amount of the payment if provided the amount TextFormField will disappear
  final String? amount;

  /// the authorization token for the payment
  final String authorization;

  /// the country where the payment is being made
  final Country country;

  /// the currency of the payment
  final String currency;

  /// the timeout for the payment enquiry
  final int timeOut;

  /// the target environment (live or sandbox) for the payment
  final TargetEnvironment targetEnvironment;

  ///The reference sufix that let you track the type of the transaction.
  final String referencePrefix;

  @Deprecated('Use transactionId instead')
  String? get transationId => transactionId;

  final String? transactionId;

  final String? paymentSucceededMsg;

  final String? paymentFailedMsg;

  /// Custom message displayed when payment times out
  final String? paymentTimeoutMsg;

  /// Custom icon displayed when payment times out
  final IconData? paymentTimeoutIcon;

  /// show or hide mobile money provider
  final bool showMobileMoneyProvider;

  /// show or hide Nita online provider
  final bool showNitaOnlineProvider;

  /// show or hide AmanaTa provider
  final bool showAmanaTaProvider;

  /// show or hide AlIzza provider
  final bool showAlIzzaProvider;

  /// show or hide Boa provider
  final bool showBoaProvider;

  /// show or hide Visa/MasterCard provider
  final bool showCardProvider;

  /// Callback function to handle payment status updates
  final void Function(String, BuildContext) callback;

  const IpayPaymentsWidget({
    this.amount,
    required this.authorization,
    required this.country,
    required this.currency,
    required this.targetEnvironment,
    required this.callback,
    this.timeOut = 60,
    this.referencePrefix = 'ipay',
    this.transactionId,
    this.paymentSucceededMsg,
    this.paymentFailedMsg,
    this.paymentTimeoutMsg,
    this.paymentTimeoutIcon,
    this.showMobileMoneyProvider = true,
    this.showNitaOnlineProvider = true,
    this.showAmanaTaProvider = true,
    this.showAlIzzaProvider = true,
    this.showBoaProvider = true,
    this.showCardProvider = true,
    super.key,
  });

  @override
  State<IpayPaymentsWidget> createState() => _IpayPaymentsWidgetState();
}

class _IpayPaymentsWidgetState extends State<IpayPaymentsWidget>
    with TickerProviderStateMixin {
  final _mycontrollerPhone = TextEditingController();
  late final _mycontrollerAmount = TextEditingController(text: widget.amount);
  final _mycontrollerName = TextEditingController();
  final _mycontrollerCvv = TextEditingController();
  final _mycontrollerExp = TextEditingController();
  final _mycontrollerPan = TextEditingController();
  PaymentType _paymentType = PaymentType.mobile;
  String? _errorText;
  bool _isLoading = false;
  bool _showForm = false;

  final Map<String, String?> _fieldErrors = {};

  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  List<Widget> _listWidget() {
    return [
      if (widget.showMobileMoneyProvider)
        PaymentOptionWidget(
          assets: IpayAssets.mobileMoneyAssets,
          label: "Mobile Money",
          onTap: () => _selectPaymentType(PaymentType.mobile),
        ),
      if (widget.showCardProvider)
        PaymentOptionWidget(
          assets: IpayAssets.bankCardAssets,
          label: "Carte Bancaire",
          onTap: () => _selectPaymentType(PaymentType.card),
        ),
      if (widget.showAlIzzaProvider)
        PaymentOptionWidget(
          assets: IpayAssets.alizzaAssets,
          label: "AlIzza money",
          onTap: () => _selectPaymentType(PaymentType.alizza),
        ),
      if (widget.showBoaProvider)
        PaymentOptionWidget(
          assets: IpayAssets.boaAssets,
          label: "Boa",
          onTap: () => _selectPaymentType(PaymentType.boa),
        ),
      if (widget.showAmanaTaProvider)
        PaymentOptionWidget(
          assets: IpayAssets.amanataAssets,
          label: "AmanaTa",
          onTap: () => _selectPaymentType(PaymentType.amanata),
        ),
      if (widget.showNitaOnlineProvider)
        PaymentOptionWidget(
          assets: IpayAssets.mynitaAssets,
          label: "Paiement En Ligne Nita",
          onTap: () => _selectPaymentType(PaymentType.myNita),
        ),
    ];
  }

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    _mycontrollerPhone.dispose();
    _mycontrollerAmount.dispose();
    _mycontrollerName.dispose();
    _mycontrollerCvv.dispose();
    _mycontrollerExp.dispose();
    _mycontrollerPan.dispose();
    super.dispose();
  }

  void _selectPaymentType(PaymentType type) {
    setState(() {
      _paymentType = type;
      _showForm = true;
      _clearValidationErrors();
    });
    _animationController.forward();
  }

  void _clearValidationErrors() {
    _fieldErrors.clear();
    _errorText = null;
  }

  void _validateField(String fieldName, String? value) {
    String? error;

    switch (fieldName) {
      case 'name':
        error = FormValidators.validateName(value);
        break;
      case 'amount':
        error = FormValidators.validateAmount(value);
        break;
      case 'phone':
        error = FormValidators.validatePhone(value);
        break;
      case 'cardNumber':
        error = FormValidators.validateCardNumber(value);
        break;
      case 'expiryDate':
        error = FormValidators.validateExpiryDate(value);
        break;
      case 'cvv':
        error = FormValidators.validateCVV(value);
        break;
    }

    setState(() {
      _fieldErrors[fieldName] = error;
    });
  }

  bool _validateAllFields() {
    bool isValid = true;

    _validateField('name', _mycontrollerName.text);
    if (_fieldErrors['name'] != null) isValid = false;

    _validateField('amount', _mycontrollerAmount.text);
    if (_fieldErrors['amount'] != null) isValid = false;

    _validateField('phone', _mycontrollerPhone.text);
    if (_fieldErrors['phone'] != null) isValid = false;

    if (_paymentType == PaymentType.card) {
      _validateField('cardNumber', _mycontrollerPan.text);
      if (_fieldErrors['cardNumber'] != null) isValid = false;

      _validateField('expiryDate', _mycontrollerExp.text);
      if (_fieldErrors['expiryDate'] != null) isValid = false;

      _validateField('cvv', _mycontrollerCvv.text);
      if (_fieldErrors['cvv'] != null) isValid = false;
    }

    return isValid;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      body: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.grey.withValues(alpha: 0.2),
                        spreadRadius: 2,
                        blurRadius: 9,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 20,
                    ),
                    child: Column(
                      children: [
                        if (!_showForm) ...[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Choisissez un mode de paiement',
                                style: TextStyle(
                                  fontSize: 25,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              GridView.builder(
                                shrinkWrap: true,
                                itemCount: _listWidget().length,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      childAspectRatio: 1.7,
                                      crossAxisSpacing: 15,
                                    ),
                                itemBuilder: (context, index) {
                                  return _listWidget()[index];
                                },
                              ),
                            ],
                          ),
                        ],
                        if (_showForm) ...[
                          const SizedBox(height: 20),
                          SlideTransition(
                            position: _slideAnimation,
                            child: FadeTransition(
                              opacity: _fadeAnimation,
                              child: _buildPaymentFormSection(),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              const IpayCertificationFlag(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentFormSection() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.1),
            blurRadius: 20,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () {
              _animationController.reverse().then((_) {
                setState(() {
                  _showForm = false;
                  _paymentType = PaymentType.mobile;
                  _clearForm();
                });
              });
            },
            child: const Row(
              children: [
                Icon(Icons.arrow_back, size: 20),
                SizedBox(width: 8),
                Text(
                  "Changer la methode de paiement",
                  style: TextStyle(
                    fontWeight: FontWeight.w400,
                    color: Colors.black87,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          PaymentTypeInfoWidget(paymentType: _paymentType),
          const SizedBox(height: 24),
          _customTextField(
            controller: _mycontrollerName,
            hintText: "Entrez votre nom complet",
            label: "Nom et Prénoms",
            keyboardType: TextInputType.name,
            fieldName: 'name',
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[a-zA-ZÀ-ÿ\s]')),
            ],
          ),
          if (widget.amount?.trim().isEmpty ?? true) ...[
            const SizedBox(height: 16),
            _customTextField(
              controller: _mycontrollerAmount,
              hintText: "Entrez le montant",
              label: "Montant",
              keyboardType: TextInputType.number,
              fieldName: 'amount',
              suffixText: "FCFA",
              inputFormatters: [AmountFormatter()],
            ),
          ],
          const SizedBox(height: 16),
          _customTextField(
            controller: _mycontrollerPhone,
            hintText: "XX XX XX XX",
            label:
                _paymentType == PaymentType.mobile
                    ? "Compte Mobile Money"
                    : _paymentType == PaymentType.amanata
                    ? "Compte Amanata"
                    : _paymentType == PaymentType.alizza
                    ? "Numéro AlIzza"
                    : _paymentType == PaymentType.boa
                    ? "Numéro BOA"
                    : "Numéro de téléphone",
            keyboardType: TextInputType.phone,
            fieldName: 'phone',
            maxLength: 11,
            inputFormatters: [PhoneNumberFormatter()],
          ),
          const SizedBox(height: 16),
          if (_paymentType == PaymentType.card) ...[
            _customTextField(
              controller: _mycontrollerPan,
              hintText: "0000 0000 0000 0000",
              label: "Numéro de la carte",
              keyboardType: TextInputType.number,
              fieldName: 'cardNumber',
              maxLength: 19,
              inputFormatters: [CardNumberFormatter()],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _customTextField(
                    controller: _mycontrollerExp,
                    hintText: "MM/AA",
                    label: "Expiration",
                    keyboardType: TextInputType.number,
                    fieldName: 'expiryDate',
                    maxLength: 5,
                    inputFormatters: [ExpiryDateFormatter()],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _customTextField(
                    controller: _mycontrollerCvv,
                    hintText: "123",
                    label: "CVV",
                    keyboardType: TextInputType.number,
                    fieldName: 'cvv',
                    maxLength: 3,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          if (_errorText != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorText!,
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          _buildSubmitButton(),
        ],
      ),
    );
  }

  Widget _customTextField({
    required TextEditingController controller,
    required String hintText,
    required String label,
    required String fieldName,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    int? maxLength,
    Widget? prefixWidget,
    String? suffixText,
  }) {
    final hasError = _fieldErrors[fieldName] != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: hasError ? Colors.red : Colors.black87,
          ),
        ),
        const SizedBox(height: 5),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color:
                  hasError
                      ? Colors.red.withValues(alpha: 0.5)
                      : Colors.grey.withValues(alpha: 0.2),
            ),
          ),
          child: TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            maxLength: maxLength,
            onChanged: (value) {
              setState(() => _errorText = null);
              _validateField(fieldName, value);
            },
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              isDense: true,
              hintText: hintText,
              hintStyle: TextStyle(
                color: Colors.grey[400],
                fontWeight: FontWeight.w400,
              ),
              prefixIcon: prefixWidget,
              suffixText: suffixText,
              suffixStyle: const TextStyle(
                color: primaryColor,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              counterText: "",
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 4),
          Text(
            _fieldErrors[fieldName]!,
            style: const TextStyle(
              color: Colors.red,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isLoading ? null : _handlePayment,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          elevation: 2,
        ),
        child:
            _isLoading
                ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
                : Text(
                  'Payer ${_mycontrollerAmount.text.isEmpty ? "0" : _mycontrollerAmount.text} Francs FCFA',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
      ),
    );
  }

  Future<void> _handlePayment() async {
    if (!_validateAllFields()) {
      setState(() {
        _errorText = "Veuillez corriger les erreurs dans le formulaire";
      });
      return;
    }

    final amount = _mycontrollerAmount.text.trim().replaceAll(' ', '');
    final name = _mycontrollerName.text.trim();
    final phone = _mycontrollerPhone.text.trim().replaceAll(' ', '');

    setState(() {
      _isLoading = true;
      _errorText = null;
    });

    try {
      await IpayPayments(
        timeOut: widget.timeOut,
        amount: amount,
        authorization: widget.authorization,
        country: widget.country,
        currency: widget.currency,
        exp: _mycontrollerExp.text,
        pan: _mycontrollerPan.text.replaceAll(' ', ''),
        cvv: _mycontrollerCvv.text,
        msisdn: phone,
        name: name,
        targetEnvironment: widget.targetEnvironment,
        paymentType: _paymentType,
        referencePrefix: widget.referencePrefix,
        transactionId: widget.transactionId,
        paymentSucceededMsg: widget.paymentSucceededMsg,
        paymentFailedMsg: widget.paymentFailedMsg,
        paymentTimeoutMsg: widget.paymentTimeoutMsg,
        paymentTimeoutIcon: widget.paymentTimeoutIcon,
      ).ipayPayment(
        context: context,
        callback: (str) {
          widget.callback.call(str, context);
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = "Une erreur est survenue : ${e.toString()}";
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _clearForm() {
    _mycontrollerPhone.clear();
    _mycontrollerName.clear();
    _mycontrollerCvv.clear();
    _mycontrollerExp.clear();
    _mycontrollerPan.clear();
    _mycontrollerAmount.clear();
    _clearValidationErrors();
  }
}
