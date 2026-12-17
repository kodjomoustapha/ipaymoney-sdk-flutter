import 'package:material_ui/material_ui.dart';
import 'package:ipay_money_flutter_sdk/ipay_money_flutter_sdk.dart';
import 'package:ipay_money_flutter_sdk/src/widgets/ipay_ui.dart';
import 'package:ipay_money_flutter_sdk/src/widgets/payment_option_widget.dart';

class PaymentTypeInfoWidget extends StatelessWidget {
  final PaymentType paymentType;

  const PaymentTypeInfoWidget({super.key, required this.paymentType});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              IpayAssets.getPaymentTypeLabel(paymentType),
              style: IpayStyle.title,
            ),
          ),
        ),
        const SizedBox(width: 12),
        ProviderLogos(
          assets: IpayAssets.getAssetsByPaymentType(paymentType),
          size: 30,
        ),
      ],
    );
  }
}
