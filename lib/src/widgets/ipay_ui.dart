import 'package:material_ui/material_ui.dart';

import 'package:ipay_money_flutter_sdk/src/utils/utils.dart';

/// The SDK's look, shared by every view: one ink for text, one muted grey,
/// one error red, and three radii (fields and buttons, tiles, surfaces).
abstract final class IpayStyle {
  static const ink = Color(0xFF1A1A2E);
  static const muted = Color(0xFF6B6B76);
  static const border = Color(0xFFE2E2E6);
  static const page = Color(0xFFF5F5F7);

  /// Dark enough for small text on white (5:1).
  static const error = Color(0xFFD32F2F);
  static const warning = Color(0xFFB26A00);

  static const radiusSmall = 12.0;
  static const radiusTile = 16.0;
  static const radiusSurface = 24.0;

  static const title = TextStyle(
    color: ink,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );
  static const body = TextStyle(color: muted, fontSize: 14, height: 1.45);
}

/// The main action. Ink on lime: white on this lime is too faint (1.8:1).
class IpayPrimaryButton extends StatelessWidget {
  const IpayPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryColor,
          foregroundColor: IpayStyle.ink,
          disabledBackgroundColor: primaryColor.withValues(alpha: 0.5),
          disabledForegroundColor: IpayStyle.ink,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(IpayStyle.radiusSmall),
          ),
        ),
        child: loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: IpayStyle.ink,
                ),
              )
            // Sized here, not in the button style, so the host app's font
            // family still applies.
            : Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
      ),
    );
  }
}

/// A quieter second choice under [IpayPrimaryButton].
class IpaySecondaryButton extends StatelessWidget {
  const IpaySecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: IpayStyle.muted,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(IpayStyle.radiusSmall),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }
}

/// An outcome or a problem: a tinted round icon, a title, a sentence, and
/// up to two actions. Every state of the payment uses it.
class IpayStatusView extends StatelessWidget {
  const IpayStatusView({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.message,
    this.extra,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? message;
  final Widget? extra;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 44),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                title,
                style: IpayStyle.title,
                textAlign: TextAlign.center,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                style: IpayStyle.body,
                textAlign: TextAlign.center,
              ),
            ],
            if (extra != null) ...[const SizedBox(height: 20), extra!],
            if (primaryLabel != null) ...[
              const SizedBox(height: 32),
              IpayPrimaryButton(label: primaryLabel!, onPressed: onPrimary),
            ],
            if (secondaryLabel != null && onSecondary != null) ...[
              const SizedBox(height: 8),
              IpaySecondaryButton(
                label: secondaryLabel!,
                onPressed: onSecondary!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The surface every payment step is drawn on: a bottom sheet for wallets
/// and mobile money, a centered dialog for cards.
class IpaySurface extends StatelessWidget {
  const IpaySurface({super.key, required this.child, this.dialog = false});

  final Widget child;
  final bool dialog;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dialog)
          const SizedBox(height: 24)
        else
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 12),
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: IpayStyle.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: child,
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 8, bottom: 12),
          child: IpayCertificationFlag(),
        ),
      ],
    );

    if (!dialog) {
      return Material(
        color: Colors.white,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(IpayStyle.radiusSurface),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(top: false, child: content),
      );
    }
    final height = MediaQuery.sizeOf(context).height;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 440,
            maxHeight: (height * 0.75).clamp(420, 620),
          ),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(IpayStyle.radiusSurface),
            clipBehavior: Clip.antiAlias,
            child: content,
          ),
        ),
      ),
    );
  }
}

/// "Paiement sécurisé par i-pay · PCI DSS", under every step.
class IpayCertificationFlag extends StatelessWidget {
  const IpayCertificationFlag({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            "Paiement sécurisé par",
            style: TextStyle(fontSize: 11, color: IpayStyle.muted),
          ),
          const SizedBox(width: 8),
          ipayLogo,
          const SizedBox(width: 6),
          const Icon(Icons.lock, color: IpayStyle.muted, size: 14),
          const SizedBox(width: 2),
          pcidssLogo,
        ],
      ),
    );
  }
}
