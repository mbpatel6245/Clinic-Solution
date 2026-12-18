import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../l10n/ui_text.dart';
import 'app_theme.dart';

abstract final class ClinicBrand {
  static const name = 'Uvilo';

  /// The company that makes Uvilo, as shown across the app.
  static const company = 'Orbyteza Tech LLP';

  /// Registered name, for legal pages and printed documents.
  static const legalName = 'ORBYTEZA TECH LLP';
  static const copyright = '© 2026 $legalName. All rights reserved.';
  static const webApp = 'clinic.orbyteza.com';

  /// Product help. Override with `--dart-define=SUPPORT_EMAIL=...`.
  static const supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: 'support@orbyteza.com',
  );

  /// Sales, partnerships and clinic network enquiries.
  static const inquiryEmail = 'inquiry@orbyteza.com';
}

String brandText(BuildContext context, String key) => context.tr('brand', key);

/// "by Orbyteza Tech LLP", with the company name in the brand colour.
class OrbytezaByline extends StatelessWidget {
  const OrbytezaByline({
    super.key,
    this.fontSize = 11,
    this.inverse = false,
    this.prefixKey = 'by',
  });
  final double fontSize;
  final bool inverse;

  /// Catalog key of a phrase holding `{company}`, so each language can put
  /// the company name where its grammar wants it.
  final String prefixKey;

  @override
  Widget build(BuildContext context) {
    final phrase = brandText(context, prefixKey);
    final at = phrase.indexOf('{company}');
    final before = at < 0 ? '$phrase ' : phrase.substring(0, at);
    final after = at < 0 ? '' : phrase.substring(at + '{company}'.length);
    return Text.rich(
      TextSpan(
        children: [
          if (before.isNotEmpty) TextSpan(text: before),
          TextSpan(
            text: ClinicBrand.company,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: inverse ? Colors.white : AppColors.primary,
            ),
          ),
          if (after.isNotEmpty) TextSpan(text: after),
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: fontSize,
        height: 1.3,
        color: inverse ? Colors.white70 : AppColors.inkMuted,
      ),
    );
  }
}

/// The Uvilo mark from the Figma design. [inverse] draws it in white for
/// dark or brand-coloured backgrounds.
class ClinicLogo extends StatelessWidget {
  const ClinicLogo({super.key, this.size = 40, this.inverse = false});
  final double size;
  final bool inverse;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Uvilo logo',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: Padding(
        padding: EdgeInsets.all(size * 0.06),
        child: SvgPicture.asset(
          'assets/brand/uvilo-mark.svg',
          colorFilter: inverse
              ? const ColorFilter.mode(Colors.white, BlendMode.srcIn)
              : null,
        ),
      ),
    ),
  );
}

/// The earlier "Clinic Solution" artwork, kept for printed documents that
/// still draw it.

class ClinicLogoPainter extends CustomPainter {
  const ClinicLogoPainter({this.inverse = false});
  final bool inverse;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 100, 100),
        const Radius.circular(26),
      ),
      Paint()..color = inverse ? Colors.white : AppColors.primary,
    );
    final foreground = inverse ? AppColors.primary : Colors.white;
    canvas.drawArc(
      const Rect.fromLTWH(20, 20, 60, 60),
      math.pi / 4,
      math.pi * 1.5,
      false,
      Paint()
        ..color = foreground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round,
    );
    final cross = Paint()..color = foreground;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(45, 34, 10, 32),
        const Radius.circular(3),
      ),
      cross,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(34, 45, 32, 10),
        const Radius.circular(3),
      ),
      cross,
    );
    canvas.drawCircle(
      const Offset(80, 50),
      5,
      Paint()..color = inverse ? AppColors.primary : const Color(0xFFBCEDE0),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(ClinicLogoPainter oldDelegate) =>
      inverse != oldDelegate.inverse;
}

/// Outside the route navigator, so nested screens do not repeat the footer.
/// Every screen shows who makes Uvilo, with a link to About & support.
class BrandedAppFrame extends StatelessWidget {
  const BrandedAppFrame({super.key, required this.child, this.onAbout});
  final Widget child;

  /// Opens the About & support page. Without it the link is hidden.
  final VoidCallback? onAbout;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final showFooter = media.viewInsets.bottom == 0 && media.size.height >= 400;
    const small = TextStyle(fontSize: 11, color: AppColors.inkMuted);
    return Column(
      children: [
        Expanded(child: child),
        if (showFooter)
          Material(
            color: AppColors.surface,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const ClinicLogo(size: 16),
                            const SizedBox(width: 4),
                            const Text(
                              '${ClinicBrand.name} · ',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            Flexible(
                              child: OrbytezaByline(prefixKey: 'productOf'),
                            ),
                          ],
                        ),
                        Text(
                          '© 2026 · ${brandText(context, 'rightsReserved')}',
                          style: small,
                        ),
                        if (onAbout != null)
                          InkWell(
                            onTap: onAbout,
                            borderRadius: BorderRadius.circular(4),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 2,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.support_agent_outlined,
                                    size: 14,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      brandText(context, 'aboutSupport'),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
