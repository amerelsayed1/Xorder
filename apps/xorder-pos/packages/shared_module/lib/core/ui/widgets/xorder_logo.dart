import 'package:flutter/widgets.dart';

/// XOrder's own mark, the product's — never a business's.
///
/// One asset serves both themes: the official logo is orange on transparent,
/// legible on the light ground and on the dark one, so there is no variant to
/// pick. If a light and a dark file are ever added, this is the one place
/// that chooses between them.
///
/// Absent rather than a broken-image glyph if the asset cannot load: the mark
/// is branding, and nothing on any screen depends on it.
class XOrderLogo extends StatelessWidget {
  const XOrderLogo({super.key, required this.height, this.semanticLabel});

  /// The asset, as the pubspec declares it (once, by the shared package).
  static const asset = 'assets/icons/xorder_logo_official.png';

  /// Width over height of [asset] (1348 × 376), so a caller that needs the
  /// mark's width before it has loaded — to centre it, to reserve its room —
  /// can work it out.
  static const aspectRatio = 1348 / 376;

  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    package: 'shared_module',
    height: height,
    width: height * aspectRatio,
    fit: BoxFit.contain,
    semanticLabel: semanticLabel ?? 'XOrder',
    errorBuilder: (context, error, stack) =>
        SizedBox(height: height, width: height * aspectRatio),
  );
}
