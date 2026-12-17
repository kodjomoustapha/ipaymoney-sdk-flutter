import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ipay_money_flutter_sdk/ipay_money_flutter_sdk.dart';
import 'package:ipay_money_flutter_sdk/src/utils/formaters.dart';
import 'package:ipay_money_flutter_sdk/src/utils/utils.dart';
import 'package:ipay_money_flutter_sdk/src/utils/validators.dart';
import 'package:ipay_money_flutter_sdk/src/widgets/ipay_ui.dart';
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

  Widget _errorView(Object error) {
    if (error is IpayPaymentException) {
      final apiMessage = error.message == 'Erreur inconnue'
          ? null
          : error.message;
      return IpayStatusView(
        icon: Icons.error_outline_rounded,
        color: IpayStyle.error,
        title: 'Paiement impossible',
        message:
            apiMessage ??
            'Une erreur est survenue. Veuillez réessayer plus tard.',
        primaryLabel: 'Fermer',
        onPrimary: _giveUp,
      );
    }
    return IpayStatusView(
      icon: Icons.wifi_off_rounded,
      color: IpayStyle.warning,
      title: 'Connexion instable',
      message: 'Vérifiez votre connexion internet et réessayez.',
      primaryLabel: 'Réessayer',
      onPrimary: _start,
      secondaryLabel: 'Annuler',
      onSecondary: _giveUp,
    );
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
    final initiated = _initiated;
    final waitingFor3ds =
        _isCard && initiated?['state'] == 'AWAIT_3DS' && _challengeUrl == null;
    if (error != null || initiated == null || waitingFor3ds) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && mounted) _giveUp();
        },
        child: IpaySurface(
          dialog: _isCard,
          child: error != null ? _errorView(error) : const _StartingView(),
        ),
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
      child: IpaySurface(
        dialog: widget.payment.paymentType == PaymentType.card,
        child: _buildContent(),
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
    final reference = widget.publicReference.isNotEmpty
        ? widget.publicReference
        : widget.reference;
    return ScaleTransition(
      scale: _scaleAnimation,
      child: IpayStatusView(
        icon: Icons.check_rounded,
        color: primaryDarkColor,
        title: widget.paymentSucceededMsg ?? 'Paiement effectué avec succès',
        message: 'Référence : $reference',
      ),
    );
  }

  Widget _buildFailedView() {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: IpayStatusView(
        icon: Icons.close_rounded,
        color: IpayStyle.error,
        title: widget.paymentFailedMsg ?? 'La transaction a échoué',
        message: 'Aucun montant n\'a été confirmé. Vous pouvez reprendre le paiement.',
        primaryLabel: 'Fermer',
        onPrimary: () => _finish('failed'),
      ),
    );
  }

  Widget _buildTimeoutView() {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: IpayStatusView(
        icon: widget.paymentTimeoutIcon ?? Icons.timer_off_rounded,
        color: IpayStyle.warning,
        title:
            widget.paymentTimeoutMsg ?? 'Le délai de la transaction a expiré',
        message: widget.paymentTimeoutMsg == null
            ? 'La transaction n\'a pas pu être confirmée dans le temps imparti.'
            : null,
        primaryLabel: 'Fermer',
        onPrimary: () => _finish('timeout'),
      ),
    );
  }

  Widget _buildConnectionErrorView() {
    return IpayStatusView(
      icon: Icons.wifi_off_rounded,
      color: IpayStyle.warning,
      title: 'Connexion instable',
      message: 'Vérifiez votre connexion internet et réessayez.',
      primaryLabel: 'Réessayer',
      onPrimary: () {
        setState(() {
          _transactionStatus = TransactionStatus.pending;
        });
        _animController.reset();
        _init();
      },
      secondaryLabel: 'Annuler',
      onSecondary: () => _finish('failed'),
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
        Semantics(
          header: true,
          child: const Text(
            'Transaction en cours',
            style: IpayStyle.title,
            textAlign: TextAlign.center,
          ),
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
                    color: IpayStyle.muted,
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
                    color: IpayStyle.ink,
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
                    color: IpayStyle.muted,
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
                    color: IpayStyle.ink,
                  ),
                  textAlign: TextAlign.center,
                ),
                IconButton(
                  tooltip: 'Copier la référence',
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
    const textStyle = TextStyle(
      color: IpayStyle.muted,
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
    _controller = WebViewController()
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
              final status = await _checkStatus(_payment, _api, () => mounted);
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
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          foregroundColor: IpayStyle.ink,
          elevation: 0,
          automaticallyImplyLeading: false,
          title: const Text(
            'Vérification 3-D Secure',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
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

/// Shown while the payment is being created.
class _StartingView extends StatelessWidget {
  const _StartingView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
            'Initialisation du paiement',
            style: IpayStyle.title,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Veuillez patienter quelques secondes.',
            style: IpayStyle.body,
            textAlign: TextAlign.center,
          ),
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
      for (final (type, shown) in [
        (PaymentType.mobile, widget.showMobileMoneyProvider),
        (PaymentType.card, widget.showCardProvider),
        (PaymentType.alizza, widget.showAlIzzaProvider),
        (PaymentType.boa, widget.showBoaProvider),
        (PaymentType.amanata, widget.showAmanaTaProvider),
        (PaymentType.myNita, widget.showNitaOnlineProvider),
      ])
        if (shown)
          PaymentOptionWidget(
            assets: IpayAssets.getAssetsByPaymentType(type),
            label: IpayAssets.getPaymentTypeLabel(type),
            onTap: () => _selectPaymentType(type),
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
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(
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
    final options = _listWidget();
    return Scaffold(
      backgroundColor: IpayStyle.page,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(
                        IpayStyle.radiusSurface,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: IpayStyle.ink.withValues(alpha: 0.06),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: _showForm
                        ? SlideTransition(
                            position: _slideAnimation,
                            child: FadeTransition(
                              opacity: _fadeAnimation,
                              child: _buildPaymentFormSection(),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                header: true,
                                child: const Text(
                                  'Choisissez un moyen de paiement',
                                  style: IpayStyle.title,
                                ),
                              ),
                              const SizedBox(height: 16),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: options.length,
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      // Grows with the user's text size.
                                      mainAxisExtent:
                                          66 +
                                          MediaQuery.textScalerOf(context)
                                              .scale(20),
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                    ),
                                itemBuilder: (context, index) => options[index],
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 12),
                  const IpayCertificationFlag(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentFormSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () {
              _animationController.reverse().then((_) {
                setState(() {
                  _showForm = false;
                  _paymentType = PaymentType.mobile;
                  _clearForm();
                });
              });
            },
            style: TextButton.styleFrom(
              foregroundColor: IpayStyle.muted,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(IpayStyle.radiusSmall),
              ),
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            label: const Text(
              'Changer de moyen de paiement',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ),
        const SizedBox(height: 16),
        PaymentTypeInfoWidget(paymentType: _paymentType),
        const SizedBox(height: 24),
        _customTextField(
          controller: _mycontrollerName,
          hintText: "Entrez votre nom complet",
          label: "Nom et prénoms",
          keyboardType: TextInputType.name,
          fieldName: 'name',
          autofillHints: const [AutofillHints.name],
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
          label: _paymentType == PaymentType.mobile
              ? "Compte Mobile Money"
              : _paymentType == PaymentType.amanata
              ? "Compte AmanaTa"
              : _paymentType == PaymentType.alizza
              ? "Numéro AlIzza"
              : _paymentType == PaymentType.boa
              ? "Numéro BOA"
              : "Numéro de téléphone",
          keyboardType: TextInputType.phone,
          fieldName: 'phone',
          maxLength: 11,
          autofillHints: const [AutofillHints.telephoneNumberNational],
          inputFormatters: [PhoneNumberFormatter()],
        ),
        if (_paymentType == PaymentType.card) ...[
          const SizedBox(height: 16),
          _customTextField(
            controller: _mycontrollerPan,
            hintText: "0000 0000 0000 0000",
            label: "Numéro de la carte",
            keyboardType: TextInputType.number,
            fieldName: 'cardNumber',
            maxLength: 19,
            autofillHints: const [AutofillHints.creditCardNumber],
            inputFormatters: [CardNumberFormatter()],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _customTextField(
                  controller: _mycontrollerExp,
                  hintText: "MM/AA",
                  label: "Expiration",
                  keyboardType: TextInputType.number,
                  fieldName: 'expiryDate',
                  maxLength: 5,
                  autofillHints: const [AutofillHints.creditCardExpirationDate],
                  inputFormatters: [ExpiryDateFormatter()],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _customTextField(
                  controller: _mycontrollerCvv,
                  hintText: "123",
                  label: "CVV",
                  keyboardType: TextInputType.number,
                  fieldName: 'cvv',
                  maxLength: 3,
                  obscureText: true,
                  autofillHints: const [AutofillHints.creditCardSecurityCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
              ),
            ],
          ),
        ],
        if (_errorText != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: IpayStyle.error.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(IpayStyle.radiusSmall),
              border: Border.all(color: IpayStyle.error.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: IpayStyle.error,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _errorText!,
                    style: const TextStyle(
                      color: IpayStyle.error,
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
    bool obscureText = false,
    Iterable<String>? autofillHints,
  }) {
    final error = _fieldErrors[fieldName];
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(IpayStyle.radiusSmall),
          borderSide: BorderSide(color: color, width: width),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: error != null ? IpayStyle.error : IpayStyle.ink,
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          maxLength: maxLength,
          obscureText: obscureText,
          autofillHints: autofillHints,
          enableSuggestions: !obscureText,
          autocorrect: false,
          onChanged: (value) {
            setState(() => _errorText = null);
            _validateField(fieldName, value);
          },
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w500,
            color: IpayStyle.ink,
          ),
          cursorColor: IpayStyle.ink,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            hintText: hintText,
            hintStyle: const TextStyle(
              color: Color(0xFF9A9AA3),
              fontWeight: FontWeight.w400,
            ),
            prefixIcon: prefixWidget,
            suffixText: suffixText,
            suffixStyle: const TextStyle(
              color: IpayStyle.muted,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 14,
            ),
            counterText: "",
            enabledBorder: border(
              error != null
                  ? IpayStyle.error.withValues(alpha: 0.6)
                  : IpayStyle.border,
            ),
            focusedBorder: border(
              error != null ? IpayStyle.error : IpayStyle.ink,
              1.5,
            ),
            border: border(IpayStyle.border),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(
            error,
            style: const TextStyle(
              color: IpayStyle.error,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSubmitButton() {
    final amount = _mycontrollerAmount.text.trim();
    return IpayPrimaryButton(
      label: 'Payer ${amount.isEmpty ? "0" : amount} FCFA',
      loading: _isLoading,
      onPressed: _handlePayment,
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
