import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

/// The business's own logo, or its name when there is no logo to show.
///
/// The logo is the copy the till keeps in its own database
/// ([businessLogoProvider]): set in the dashboard, carried by the bundle,
/// fetched once by the sync and stored per business, so it is there offline
/// and nothing is downloaded when a screen draws. A sync that brings a new
/// logo, or takes it away, invalidates the provider and this redraws.
///
/// **Exactly one of the two, never both and never a hole.** No logo, a logo
/// that will not decode (an SVG, a truncated file), or a read that failed:
/// the name. Never XOrder's mark in its place — that is the product's, and
/// lives in the status bar.
///
/// Drawn as it is, with no plate, frame or circle (owner, 26 Oct 2026: a white
/// box around a logo with its own background looked like a frame), scaled to
/// fit [maxWidth] × [maxHeight] without cropping or stretching.
class RestaurantLogo extends ConsumerWidget {
  const RestaurantLogo({
    super.key,
    required this.name,
    required this.nameStyle,
    this.maxWidth = 220,
    this.maxHeight = 140,
  });

  /// Shown when there is no logo. Empty: nothing at all.
  final String name;
  final TextStyle nameStyle;
  final double maxWidth;
  final double maxHeight;

  Widget _name() => name.isEmpty
      ? const SizedBox.shrink()
      : Text(
          name,
          key: const Key('restaurant-logo-name'),
          textAlign: TextAlign.center,
          style: nameStyle,
        );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logo = ref.watch(businessLogoProvider);
    final bytes = logo.valueOrNull?.bytes;

    // The first read is a local query, over in a frame or two. Hold the
    // logo's room rather than flash the name and then swap it.
    if (logo.isLoading && !logo.hasValue) {
      return SizedBox(height: maxHeight);
    }
    if (bytes == null) return _name();

    // A short window gets a smaller logo, not a scrolled screen.
    final height = MediaQuery.sizeOf(context).height;
    final cap = height < 700 ? maxHeight * height / 700 : maxHeight;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: cap),
      child: Image.memory(
        bytes,
        key: const Key('restaurant-logo-image'),
        fit: BoxFit.contain,
        gaplessPlayback: true,
        semanticLabel: name.isEmpty ? null : name,
        errorBuilder: (context, error, stack) => _name(),
      ),
    );
  }
}
