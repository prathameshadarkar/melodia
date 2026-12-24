import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// The system share sheet, behind an interface so tests can replace it.
abstract class ShareGateway {
  /// [origin] anchors the sheet on iPad.
  Future<void> shareFile(String path, {String? mimeType, String? subject, Rect? origin});

  Future<void> shareText(String text, {String? subject, Rect? origin});
}

/// share_plus 13: `SharePlus.instance.share(ShareParams(...))`. The original
/// app's share button only showed a snackbar.
class SystemShareGateway implements ShareGateway {
  const SystemShareGateway();

  @override
  Future<void> shareFile(String path, {String? mimeType, String? subject, Rect? origin}) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: mimeType)],
          subject: subject,
          sharePositionOrigin: origin,
        ),
      );

  @override
  Future<void> shareText(String text, {String? subject, Rect? origin}) => SharePlus.instance.share(
    ShareParams(text: text, subject: subject, sharePositionOrigin: origin),
  );
}

final shareGatewayProvider = Provider<ShareGateway>((ref) => const SystemShareGateway());
