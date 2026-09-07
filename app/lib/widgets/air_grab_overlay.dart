import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../core/bottom_chrome.dart';
import '../core/chrome_icons.dart';
import '../services/air_grab_session.dart';
import '../services/drop_service.dart';
import 'air_grab_ripple.dart';
import 'air_grab_target_glow.dart';

class AirGrabOverlay extends StatelessWidget {
  const AirGrabOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AirGrabSession.instance,
      builder: (context, _) {
        final session = AirGrabSession.instance;
        final banner = _showsBanner(session);
        return Stack(
          fit: StackFit.expand,
          children: [
            const AirGrabRippleStage(),
            if (session.hud == AirGrabHud.catchPrompt)
              AirGrabTargetGlow(locked: session.catchLocked),
            if (session.hud == AirGrabHud.palm)
              const IgnorePointer(
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20, 28, 20, 0),
                      child: _PalmHint(),
                    ),
                  ),
                ),
              ),
            if (banner)
              Align(
                // Same phone-portrait chrome as the selection dock — never
                // stretch edge-to-edge on Honor landscape.
                alignment: session.hud == AirGrabHud.holding
                    ? Alignment.bottomLeft
                    : Alignment.topCenter,
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      kBottomChromeSideInset,
                      session.hud == AirGrabHud.holding ? 0 : 28,
                      kBottomChromeSideInset,
                      session.hud == AirGrabHud.holding ? 36 : 0,
                    ),
                    // Phone-portrait width — same family as the selection
                    // dock. Never stretch across Honor landscape.
                    child: SizedBox(
                      width: bottomChromeMaxWidthFor(
                        MediaQuery.sizeOf(context).width,
                      ),
                      child: _Card(session: session),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

bool _showsBanner(AirGrabSession session) {
  switch (session.hud) {
    case AirGrabHud.holding:
    case AirGrabHud.pick:
    case AirGrabHud.sending:
      return true;
    case AirGrabHud.catchPrompt:
    case AirGrabHud.palm:
    case AirGrabHud.listening:
    case AirGrabHud.hidden:
      return false;
  }
}

class _PalmHint extends StatelessWidget {
  const _PalmHint();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: Icon(
        Icons.front_hand_rounded,
        size: 24,
        color: galleryChromeIconColor(context, AmlTheme.sky, selected: true),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.session});

  final AirGrabSession session;

  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      elevation: 8,
      shadowColor: AmlTheme.violet.withValues(alpha: 0.22),
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (session.hud != AirGrabHud.sending) ...[
              Icon(
                session.hud == AirGrabHud.holding
                    ? Icons.back_hand_rounded
                    : Icons.front_hand_rounded,
                size: session.hud == AirGrabHud.holding ? 56 : 36,
                color: session.hud == AirGrabHud.holding
                    ? AmlTheme.violet
                    : AmlTheme.sky,
              ),
              const SizedBox(height: 8),
            ],
            Text(
              _title(session),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: session.hud == AirGrabHud.holding ? 22 : 16,
                color: ink,
              ),
            ),
            if (session.hud == AirGrabHud.holding) ...[
              const SizedBox(height: 6),
              Text(
                session.facingName.isEmpty
                    ? 'Turn toward a screen to send, or open your palm here to cancel'
                    : session.facingCatch
                        ? 'Open your hand toward ${session.facingName} to send, or palm here to cancel'
                        : 'Leave the camera to send to ${session.facingName}, or open your palm here to cancel',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: muted,
                ),
              ),
              const SizedBox(height: 4),
              TextButton(
                onPressed: session.cancelGrab,
                style: TextButton.styleFrom(
                  minimumSize: const Size(88, 44),
                  foregroundColor: muted,
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
            ],
            if (session.hud == AirGrabHud.sending) ...[
              if (session.sendProgress != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: session.sendProgress!.fraction,
                  color: AmlTheme.sky,
                ),
              ],
              const SizedBox(height: 4),
              TextButton(
                onPressed: session.cancelGrab,
                style: TextButton.styleFrom(
                  minimumSize: const Size(88, 44),
                  foregroundColor: muted,
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
              ),
            ],
            if (session.hud == AirGrabHud.pick) ...[
              const SizedBox(height: 12),
              for (final peer in session.pickPeers)
                _PeerTile(peer: peer, onTap: () => session.pick(peer)),
              TextButton(
                onPressed: session.cancelGrab,
                child: Text('Cancel', style: TextStyle(color: muted)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _title(AirGrabSession session) {
    switch (session.hud) {
      case AirGrabHud.listening:
        return '';
      case AirGrabHud.palm:
        return 'Close your hand to grab';
      case AirGrabHud.holding:
        final n = session.senderItems.length;
        return n == 1 ? 'Holding 1 photo' : 'Holding $n photos';
      case AirGrabHud.catchPrompt:
        return '';
      case AirGrabHud.pick:
        return 'Drop to';
      case AirGrabHud.sending:
        final progress = session.sendProgress?.label ?? '';
        return progress.isNotEmpty ? progress : session.status;
      case AirGrabHud.hidden:
        return '';
    }
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile({required this.peer, required this.onTap});

  final DropPeer peer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: const Color(0xFFE8F2FE),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.laptop_windows_rounded, color: AmlTheme.sky),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    peer.name,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AmlTheme.inkOf(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
