import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../core/platform/app_store_links.dart';
import '../../../core/platform/tab_storage.dart';
import '../../../l10n/ui_text.dart';

/// The strip above a clinic's page that offers the Uvilo app to people
/// reading it in a phone browser. It leads to the store of their own phone,
/// and shows nothing while the app is not in that store.
class AppDownloadBanner extends StatefulWidget {
  const AppDownloadBanner({super.key, this.storeUrl, this.open = launchUrl});

  /// Tests and previews set this; otherwise it follows the phone.
  final String? storeUrl;
  final Future<bool> Function(Uri uri) open;

  @override
  State<AppDownloadBanner> createState() => _AppDownloadBannerState();
}

class _AppDownloadBannerState extends State<AppDownloadBanner> {
  static const _closedKey = 'app-banner-closed';
  bool _closed = readTabValue(_closedKey) != null;

  @override
  Widget build(BuildContext context) {
    final url =
        widget.storeUrl ?? (kIsWeb ? storeUrlFor(defaultTargetPlatform) : '');
    if (_closed || url.isEmpty) return const SizedBox.shrink();
    return Material(
      color: AppColors.soft,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: context.tr('public', 'appBannerClose'),
              onPressed: () {
                writeTabValue(_closedKey, '1');
                setState(() => _closed = true);
              },
              icon: const Icon(Icons.close, size: 18),
            ),
            const ClinicLogo(size: 36),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('public', 'appBannerTitle'),
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    context.tr('public', 'appBannerBody'),
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.caption,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            FilledButton(
              onPressed: () => widget.open(Uri.parse(url)),
              child: Text(context.tr('public', 'appBannerGet')),
            ),
          ],
        ),
      ),
    );
  }
}
