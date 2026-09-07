import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

/// Full-screen Recents gather mark — bird at true vertical center, not
/// in the leftover well under the collection chips.
class GatheringMediaMark extends StatelessWidget {
  const GatheringMediaMark({super.key});

  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const BirdLoader(size: 72, semanticsLabel: 'Gathering media'),
          const SizedBox(height: 14),
          Text(
            'Gathering media',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              letterSpacing: -0.25,
              color: ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Photos and videos',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: muted,
            ),
          ),
        ],
      ),
    );
  }
}
