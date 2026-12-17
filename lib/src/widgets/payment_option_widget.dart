import 'package:material_ui/material_ui.dart';

import 'package:ipay_money_flutter_sdk/src/widgets/ipay_ui.dart';

class PaymentOptionWidget extends StatelessWidget {
  final List<String> assets;
  final String label;
  final Function()? onTap;
  const PaymentOptionWidget({
    super.key,
    required this.assets,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(IpayStyle.radiusTile),
      side: const BorderSide(color: IpayStyle.border),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: shape,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: IpayStyle.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                ProviderLogos(assets: assets, size: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Overlapping round logos of the providers of a payment method.
class ProviderLogos extends StatelessWidget {
  const ProviderLogos({super.key, required this.assets, required this.size});

  final List<String> assets;
  final double size;

  @override
  Widget build(BuildContext context) {
    final step = size * 0.72;
    return SizedBox(
      width: step * (assets.length - 1) + size,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < assets.length; i++)
            Positioned(
              left: i * step,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: IpayStyle.ink.withValues(alpha: 0.08),
                      blurRadius: 4,
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Image.asset(assets[i], fit: BoxFit.cover),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
