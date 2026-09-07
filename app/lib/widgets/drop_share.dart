import 'dart:async';

import 'package:aml_ui/aml_ui.dart';
import 'package:drop_p2p/drop_p2p.dart';
import 'package:flutter/material.dart';

import '../core/device_channel.dart';
import '../core/gallery_prefs.dart';
import '../models/media_item.dart';
import '../services/drop_service.dart';
import 'media_thumb.dart';
import 'app_confirm_dialog.dart';

String dropPayloadLabel({required int photos, required int videos}) {
  if (videos <= 0) return photos == 1 ? '1 photo' : '$photos photos';
  if (photos <= 0) return videos == 1 ? '1 video' : '$videos videos';
  final photoBit = photos == 1 ? '1 photo' : '$photos photos';
  final videoBit = videos == 1 ? '1 video' : '$videos videos';
  return '$photoBit · $videoBit';
}

String dropBytesLabel(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(bytes >= 10 * 1024 * 1024 ? 0 : 1)} MB';
}

String _dropInitial(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.substring(0, 1).toUpperCase();
}

String dropOfferSummary(DropOffer offer) {
  final photos = offer.files.where((file) => file.kind != 'video').length;
  final videos = offer.files.where((file) => file.kind == 'video').length;
  final size = offer.files.fold<int>(0, (sum, file) => sum + file.size);
  final payload = dropPayloadLabel(photos: photos, videos: videos);
  final bytes = dropBytesLabel(size);
  return bytes.isEmpty ? payload : '$payload · $bytes';
}

Color dropAvatarAccent(String seed) {
  const accents = [
    AmlTheme.sky,
    AmlTheme.mint,
    AmlTheme.pink,
    AmlTheme.violet,
    AmlTheme.amber,
  ];
  return accents[seed.hashCode.abs() % accents.length];
}

Future<bool> ensureDropDisplayName(BuildContext context) async {
  if (GalleryPrefs.hasDropDisplayName) return true;
  return showDropNameDialog(context);
}

Future<bool> showDropNameDialog(
  BuildContext context, {
  bool editing = false,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: !editing,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => _DropNameDialog(editing: editing),
  );
  return saved == true;
}

Future<DropPeer?> showDropPeerSheet(
  BuildContext context, {
  required List<GalleryItem> items,
}) async {
  await DropP2p.setScanHard(true);
  try {
    await DropService.instance.refreshLan();
    if (!context.mounted) return null;
    return await showModalBottomSheet<DropPeer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _DropPeerSheet(items: items),
    );
  } finally {
    await DropP2p.setScanHard(false);
  }
}

Future<bool> showDropOfferDialog(BuildContext context, DropOffer offer) async {
  final accept = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => _DropOfferDialog(offer: offer),
  );
  return accept == true;
}

Future<void> showDropReceiveDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => const _DropReceiveDialog(),
  );
}

class DropReceiveRing extends StatelessWidget {
  const DropReceiveRing({
    super.key,
    required this.fraction,
    this.size = 96,
  });

  final double fraction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final value = fraction <= 0 ? 0.02 : fraction.clamp(0.02, 1.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: (size * 0.07).clamp(4.0, 7.0),
              strokeCap: StrokeCap.round,
              backgroundColor: AmlTheme.fieldOf(context),
              color: AmlTheme.sky,
            ),
          ),
          Text(
            '${(fraction.clamp(0.0, 1.0) * 100).round()}%',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: (size * 0.19).clamp(12.0, 18.0),
              letterSpacing: -0.4,
              color: AmlTheme.sky,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showDropSendDialog(
  BuildContext context, {
  required DropPeer peer,
  required List<GalleryItem> items,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => _DropSendDialog(peer: peer, items: items),
  );
}

class _DropNameDialog extends StatefulWidget {
  const _DropNameDialog({required this.editing});

  final bool editing;

  @override
  State<_DropNameDialog> createState() => _DropNameDialogState();
}

class _DropNameDialogState extends State<_DropNameDialog> {
  late final TextEditingController _controller;
  String _hint = '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: GalleryPrefs.hasDropDisplayName ? GalleryPrefs.dropDisplayName : '',
    );
    _controller.addListener(() => setState(() {}));
    _prefill();
  }

  Future<void> _prefill() async {
    final hint = await DeviceChannel.deviceLabel();
    if (!mounted) return;
    setState(() => _hint = hint);
    if (_controller.text.isEmpty && hint.isNotEmpty) {
      _controller.text = hint;
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: hint.length,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    await GalleryPrefs.setDropDisplayName(name);
    DropService.instance.announceNow();
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final ready = _controller.text.trim().isNotEmpty;
    return AppDialog(
      title: widget.editing ? 'This device' : 'Name this device',
      message: 'Nearby devices see this when you send with One Drop.',
      icon: Icons.wifi_tethering_rounded,
      accent: AmlTheme.sky,
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        maxLength: 32,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(
          hintText: _hint.isEmpty ? 'Kitchen phone' : _hint,
          counterText: '',
          filled: true,
          fillColor: AmlTheme.fieldOf(context),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      actions: [
        AppDialogAction(
          label: widget.editing ? 'Cancel' : 'Not now',
          style: AppDialogActionStyle.cancel,
          onPressed: () => Navigator.pop(context, false),
        ),
        AppDialogAction(
          label: 'Save',
          style: AppDialogActionStyle.primary,
          onPressed: ready ? _save : null,
        ),
      ],
    );
  }
}

class _DropPeerSheet extends StatelessWidget {
  const _DropPeerSheet({required this.items});

  final List<GalleryItem> items;

  @override
  Widget build(BuildContext context) {
    final photos = items.where((item) => item.isImage).length;
    final videos = items.where((item) => item.isVideo).length;
    final height = MediaQuery.sizeOf(context).height * 0.68;
    return Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        height: height,
        child: Material(
          color: Colors.transparent,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: Stack(
              children: [
                const Positioned.fill(child: SettingsAmbientBackground()),
                ColoredBox(
                  color: kSettingsPageBackground.withValues(alpha: 0.72),
                  child: Column(
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 42,
                        height: 5,
                        decoration: BoxDecoration(
                          color: AmlTheme.strokeOf(context),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
                        child: _DropSheetHeader(
                          photos: photos,
                          videos: videos,
                          covers: items.take(3).toList(),
                        ),
                      ),
                      Expanded(
                        child: StreamBuilder<List<DropPeer>>(
                          stream: DropService.instance.peers.stream,
                          initialData: DropService.instance.peerList,
                          builder: (context, snap) {
                            final peers = snap.data ?? const <DropPeer>[];
                            if (peers.isEmpty) {
                              return const _DropSearching();
                            }
                            return _DropPeerGrid(peers: peers);
                          },
                        ),
                      ),
                    ],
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

class _DropSheetHeader extends StatefulWidget {
  const _DropSheetHeader({
    required this.photos,
    required this.videos,
    required this.covers,
  });

  final int photos;
  final int videos;
  final List<GalleryItem> covers;

  @override
  State<_DropSheetHeader> createState() => _DropSheetHeaderState();
}

class _DropSheetHeaderState extends State<_DropSheetHeader> {
  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    final name = GalleryPrefs.dropDisplayName;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CoverStack(covers: widget.covers),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'One Drop',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 26,
                  height: 1.05,
                  letterSpacing: -0.6,
                  color: ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                dropPayloadLabel(photos: widget.photos, videos: widget.videos),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: muted,
                ),
              ),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () async {
                  final saved = await showDropNameDialog(
                    context,
                    editing: true,
                  );
                  if (saved && mounted) setState(() {});
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AmlTheme.strokeOf(context)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
                    child: Row(
                      children: [
                        Icon(
                          Icons.phonelink_ring_rounded,
                          size: 16,
                          color: AmlTheme.sky,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Sending as $name',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: ink,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.edit_rounded,
                          size: 14,
                          color: muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CoverStack extends StatelessWidget {
  const _CoverStack({required this.covers});

  final List<GalleryItem> covers;

  @override
  Widget build(BuildContext context) {
    final shown = covers.take(3).toList();
    if (shown.isEmpty) {
      return settingsPastelIcon(
        Icons.wifi_tethering_rounded,
        'One Drop',
        iconColor: AmlTheme.sky,
      );
    }
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * 8,
              top: i * 4,
              child: Transform.rotate(
                angle: (i - 1) * 0.08,
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AmlTheme.sky.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: MediaThumb(
                      item: shown[shown.length - 1 - i],
                      decodeWidth: 160,
                      showVideoBadge: false,
                      radius: 16,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DropSearching extends StatelessWidget {
  const _DropSearching();

  @override
  Widget build(BuildContext context) {
    final muted = AmlTheme.mutedOf(context);
    return Column(
      children: [
        const Spacer(),
        const RepaintBoundary(child: _DropRadar()),
        const SizedBox(height: 18),
        Text(
          'Looking nearby',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: AmlTheme.inkOf(context),
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Text(
            'Open Gallery or One Drop on the other device. Bluetooth finds it even without the same Wi‑Fi.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              height: 1.35,
              color: muted,
            ),
          ),
        ),
        const Spacer(flex: 2),
      ],
    );
  }
}

class _DropRadar extends StatefulWidget {
  const _DropRadar();

  @override
  State<_DropRadar> createState() => _DropRadarState();
}

class _DropRadarState extends State<_DropRadar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      height: 168,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          return CustomPaint(
            painter: _RadarPainter(t: _pulse.value),
            child: child,
          );
        },
        child: const Center(child: BirdLoader(size: 56)),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({required this.t});

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.shortestSide / 2;
    for (var i = 0; i < 3; i++) {
      final local = (t + i / 3) % 1.0;
      final radius = 28 + local * (maxR - 28);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AmlTheme.sky.withValues(alpha: (1 - local) * 0.42);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => oldDelegate.t != t;
}

class _DropPeerGrid extends StatelessWidget {
  const _DropPeerGrid({required this.peers});

  final List<DropPeer> peers;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.78,
      ),
      itemCount: peers.length,
      itemBuilder: (context, index) {
        final peer = peers[index];
        return _DropPeerTile(
          peer: peer,
          known: GalleryPrefs.isKnownPeer(peer.id),
          onTap: () => Navigator.pop(context, peer),
        );
      },
    );
  }
}

class _DropPeerTile extends StatelessWidget {
  const _DropPeerTile({
    required this.peer,
    required this.known,
    required this.onTap,
  });

  final DropPeer peer;
  final bool known;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = dropAvatarAccent(peer.id);
    final letter = _dropInitial(peer.name);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            children: [
              SizedBox(
                width: 76,
                height: 76,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(Colors.white, accent, 0.28)!,
                            Color.lerp(accent, AmlTheme.violet, 0.18)!,
                          ],
                        ),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.28),
                            blurRadius: 16,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          letter,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 28,
                            color: Color.lerp(accent, AmlTheme.ink, 0.35),
                          ),
                        ),
                      ),
                    ),
                    if (known)
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AmlTheme.mint,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(
                              Icons.check_rounded,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                peer.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                  height: 1.15,
                  color: AmlTheme.inkOf(context),
                ),
              ),
              Text(
                known ? 'Known' : (peer.viaRadio ? 'Nearby' : 'Wi‑Fi'),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 11,
                  color: AmlTheme.mutedOf(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DropReceiveDialog extends StatefulWidget {
  const _DropReceiveDialog();

  @override
  State<_DropReceiveDialog> createState() => _DropReceiveDialogState();
}

class _DropReceiveDialogState extends State<_DropReceiveDialog> {
  StreamSubscription<DropReceiveProgress>? _sub;
  DropReceiveProgress? _progress;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _progress = DropService.instance.currentReceive;
    _sub = DropService.instance.receiving.stream.listen(_onProgress);
    if (_progress?.done == true) {
      _finishSoon();
    }
  }

  void _finishSoon() {
    if (_closing) return;
    _closing = true;
    Future<void>.delayed(const Duration(milliseconds: 480), () {
      if (mounted) Navigator.pop(context);
    });
  }

  void _onProgress(DropReceiveProgress next) {
    if (!mounted) return;
    setState(() => _progress = next);
    if (next.done) _finishSoon();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final done = progress?.done ?? false;
    final name = progress?.peerName ?? 'them';
    var subtitle = 'Photos and videos are on the way';
    if (progress != null) {
      final total = dropBytesLabel(progress.totalBytes);
      final got = dropBytesLabel(progress.receivedBytes);
      if (got.isEmpty) {
        subtitle = total.isEmpty ? subtitle : total;
      } else {
        subtitle = '$got of $total';
      }
    }
    return PopScope(
      canPop: done,
      child: AppDialog(
        title: done ? 'Received' : 'Receiving from $name',
        message: subtitle.trim().isEmpty ? 'On the way' : subtitle,
        accent: done ? AmlTheme.mint : AmlTheme.sky,
        hero: done
            ? DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AmlTheme.mint.withValues(alpha: 0.18),
                ),
                child: const SizedBox(
                  width: 96,
                  height: 96,
                  child: Icon(
                    Icons.check_rounded,
                    size: 40,
                    color: AmlTheme.mint,
                  ),
                ),
              )
            : DropReceiveRing(fraction: progress?.fraction ?? 0),
      ),
    );
  }
}

class _DropOfferDialog extends StatelessWidget {
  const _DropOfferDialog({required this.offer});

  final DropOffer offer;

  @override
  Widget build(BuildContext context) {
    final accent = dropAvatarAccent(offer.peerId);
    final letter = _dropInitial(offer.peerName);
    return AppDialog(
      title: '${offer.peerName} wants to send',
      message: dropOfferSummary(offer),
      accent: accent,
      content: Center(
        child: SizedBox(
          width: 84,
          height: 84,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color.lerp(Colors.white, accent, 0.28)!, accent],
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Center(
              child: Text(
                letter,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 34,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
      actions: [
        AppDialogAction(
          label: 'Decline',
          style: AppDialogActionStyle.cancel,
          onPressed: () => Navigator.pop(context, false),
        ),
        AppDialogAction(
          label: 'Accept',
          style: AppDialogActionStyle.primary,
          onPressed: () => Navigator.pop(context, true),
        ),
      ],
    );
  }
}

class _DropSendDialog extends StatefulWidget {
  const _DropSendDialog({required this.peer, required this.items});

  final DropPeer peer;
  final List<GalleryItem> items;

  @override
  State<_DropSendDialog> createState() => _DropSendDialogState();
}

enum _DropSendResult { ok, declined, failed, cancelled }

class _DropSendDialogState extends State<_DropSendDialog> {
  final _cancel = DropSendCancelToken();
  DropSendProgress? _progress;
  _DropSendResult? _result;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _progress = DropSendProgress(
      phase: DropSendPhase.waiting,
      peerName: widget.peer.name,
      fraction: 0,
      label: 'Waiting for ${widget.peer.name} to accept',
    );
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await DropService.instance.send(
        widget.peer,
        widget.items,
        cancel: _cancel,
        onProgress: (progress) {
          if (!mounted || _result != null) return;
          setState(() => _progress = progress);
        },
      );
      if (!mounted) return;
      setState(() => _result = _DropSendResult.ok);
      await Future<void>.delayed(const Duration(milliseconds: 1400));
      if (mounted) Navigator.pop(context);
    } on DropCancelled {
      if (mounted) Navigator.pop(context);
    } on DropDeclined {
      if (!mounted) return;
      setState(() => _result = _DropSendResult.declined);
    } catch (error) {
      if (_cancel.isCancelled) {
        if (mounted) Navigator.pop(context);
        return;
      }
      if (!mounted) return;
      setState(() {
        _result = _DropSendResult.failed;
        _error = error is StateError
            ? error.message
            : '$error'
                .replaceFirst(RegExp(r'^Bad state:\s*'), '')
                .replaceFirst(RegExp(r'^FormatException:\s*'), '');
      });
    }
  }

  void _onCancel() {
    if (_result != null) {
      Navigator.pop(context);
      return;
    }
    _cancel.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final progress = _progress;
    final waiting = result == null && progress?.phase != DropSendPhase.sending;
    final sending = result == null && progress?.phase == DropSendPhase.sending;
    final title = switch (result) {
      _DropSendResult.ok => 'Sent',
      _DropSendResult.declined => 'Declined',
      _DropSendResult.failed => 'Couldn’t send',
      _DropSendResult.cancelled => 'Cancelled',
      null => waiting
          ? 'Waiting for ${widget.peer.name}'
          : (progress?.label ?? 'Sending'),
    };
    final subtitle = switch (result) {
      _DropSendResult.ok => 'Sent to ${widget.peer.name}',
      _DropSendResult.declined => '${widget.peer.name} declined this One Drop',
      _DropSendResult.failed =>
        _error.isEmpty ? 'The transfer failed' : _error,
      _DropSendResult.cancelled => 'Cancelled',
      null => waiting
          ? 'They need to accept on their phone'
          : dropPayloadLabel(
              photos: widget.items.where((item) => item.isImage).length,
              videos: widget.items.where((item) => item.isVideo).length,
            ),
    };
    final accent = switch (result) {
      _DropSendResult.ok => AmlTheme.mint,
      _DropSendResult.declined || _DropSendResult.failed =>
        const Color(0xFFE35D6A),
      _ => AmlTheme.sky,
    };
    return PopScope(
      canPop: result != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onCancel();
      },
      child: AppDialog(
        title: title,
        message: subtitle,
        accent: accent,
        hero: _DropSendHero(result: result),
        content: sending
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: (progress?.fraction ?? 0) <= 0
                          ? 0.02
                          : progress!.fraction.clamp(0.02, 1),
                      minHeight: 8,
                      backgroundColor: AmlTheme.fieldOf(context),
                      color: AmlTheme.sky,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${((progress?.fraction ?? 0) * 100).round()}%',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: AmlTheme.sky,
                    ),
                  ),
                ],
              )
            : null,
        actions: [
          if (result == null)
            AppDialogAction(
              label: 'Cancel',
              style: AppDialogActionStyle.cancel,
              onPressed: _onCancel,
            )
          else
            AppDialogAction(
              label: result == _DropSendResult.ok ? 'Done' : 'Close',
              style: AppDialogActionStyle.primary,
              onPressed: () => Navigator.pop(context),
            ),
        ],
      ),
    );
  }
}

class _DropSendHero extends StatelessWidget {
  const _DropSendHero({required this.result});

  final _DropSendResult? result;

  @override
  Widget build(BuildContext context) {
    if (result == _DropSendResult.ok) {
      return DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AmlTheme.mint.withValues(alpha: 0.18),
        ),
        child: const SizedBox(
          width: 72,
          height: 72,
          child: Icon(Icons.check_rounded, size: 36, color: AmlTheme.mint),
        ),
      );
    }
    if (result == _DropSendResult.declined ||
        result == _DropSendResult.failed) {
      return DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFFE24B4A).withValues(alpha: 0.14),
        ),
        child: const SizedBox(
          width: 72,
          height: 72,
          child: Icon(
            Icons.close_rounded,
            size: 36,
            color: Color(0xFFE24B4A),
          ),
        ),
      );
    }
    return const BirdLoader(size: 72);
  }
}
