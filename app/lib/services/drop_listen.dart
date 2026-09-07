import 'dart:async';
import 'dart:io';

import 'package:drop_p2p/drop_p2p.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/device_channel.dart';
import '../core/gallery_prefs.dart';
import '../widgets/drop_share.dart';
import 'drop_service.dart';

final galleryNavigatorKey = GlobalKey<NavigatorState>();
final galleryMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Keeps OneDrop's UDP/HTTP listener alive in a foreground service on Android.
class DropListen {
  DropListen._();
  static final instance = DropListen._();

  StreamSubscription<DropOffer>? _incoming;
  StreamSubscription<String>? _received;
  StreamSubscription<DropReceiveProgress>? _receiving;
  AppLifecycleState _life = AppLifecycleState.resumed;
  bool _handling = false;
  bool _receiveUi = false;
  Completer<void>? _receiveIdle;
  bool _attached = false;

  Future<void> attach() async {
    if (_attached) {
      await sync();
      return;
    }
    _attached = true;
    DeviceChannel.listen(_onPlatform);
    WidgetsBinding.instance.addObserver(_LifecycleHook(this));
    _incoming ??= DropService.instance.incoming.stream.listen(_onOffer);
    _received ??= DropService.instance.received.stream.listen(_onReceived);
    _receiving ??= DropService.instance.receiving.stream.listen(_onReceiving);
    await sync();
  }

  Future<void> sync() async {
    await GalleryPrefs.ensure();
    final oneDrop = await DeviceChannel.isOneDropInstalled();
    final ownListen = galleryShouldOwnListen(oneDropInstalled: oneDrop);
    await DropService.instance.start(acceptIncoming: ownListen);
    if (!Platform.isAndroid) return;
    if (ownListen && GalleryPrefs.listenInBackground) {
      await DeviceChannel.startOneDropListen();
    } else {
      await DeviceChannel.stopOneDropListen();
    }
    await _ingestImports();
  }

  Future<void> setEnabled(bool enabled) async {
    await GalleryPrefs.setListenInBackground(enabled);
    await sync();
  }

  void onLifecycle(AppLifecycleState state) {
    _life = state;
    if (state == AppLifecycleState.resumed) {
      unawaited(sync());
      unawaited(DropService.instance.refreshLan());
      unawaited(_promptPending());
    }
  }

  bool get _resumed =>
      _life == AppLifecycleState.resumed ||
      _life == AppLifecycleState.inactive;

  Future<void> _ingestImports() async {
    final rows = await DeviceChannel.takePendingDropImports();
    var saved = 0;
    for (final row in rows) {
      final file = File(row.path);
      if (!file.existsSync()) continue;
      final out = await DropInbox.saveFile(
        file,
        DropFileInfo(
          name: file.uri.pathSegments.isEmpty
              ? 'photo.jpg'
              : file.uri.pathSegments.last,
          kind: normalizeDropKind(row.kind),
          size: file.lengthSync(),
        ),
      );
      if (out != null) saved += 1;
    }
    if (saved > 0 && !_resumed) {
      unawaited(
        DeviceChannel.notifyDropReceived(
          saved == 1 ? 'Saved in Gallery' : 'Saved $saved items in Gallery',
        ),
      );
    }
  }

  Future<dynamic> _onPlatform(MethodCall call) async {
    if (call.method != 'decideDrop') return null;
    final args = call.arguments;
    if (args is! Map) return null;
    final id = args['offerId'] as String? ?? '';
    final accept = args['accept'] == true;
    DropService.instance.decideById(id, accept);
    return true;
  }

  Future<void> _onOffer(DropOffer offer) async {
    if (_handling) {
      // One Ask dialog at a time; native notification covers the rest.
      await DeviceChannel.notifyIncomingDrop(
        offerId: offer.id,
        peerName: offer.peerName,
        summary: dropOfferSummary(offer),
      );
      return;
    }
    if (_resumed) {
      await _prompt(offer);
      return;
    }
    await DeviceChannel.notifyIncomingDrop(
      offerId: offer.id,
      peerName: offer.peerName,
      summary: dropOfferSummary(offer),
    );
  }

  Future<void> _promptPending() async {
    for (final offer in DropService.instance.pendingAsks) {
      await DeviceChannel.cancelIncomingDrop(offer.id);
      if (!_resumed) return;
      await _prompt(offer);
    }
  }

  Future<void> _prompt(DropOffer offer) async {
    final nav = galleryNavigatorKey.currentState;
    if (nav == null || !nav.mounted) {
      await DeviceChannel.notifyIncomingDrop(
        offerId: offer.id,
        peerName: offer.peerName,
        summary: dropOfferSummary(offer),
      );
      return;
    }
    _handling = true;
    try {
      final accept = await showDropOfferDialog(nav.context, offer);
      DropService.instance.decide(offer, accept);
    } finally {
      _handling = false;
    }
  }

  void _onReceiving(DropReceiveProgress progress) {
    if (progress.done || _receiveUi || !_resumed) return;
    final nav = galleryNavigatorKey.currentState;
    if (nav == null || !nav.mounted) return;
    _receiveUi = true;
    unawaited(_showReceive(nav.context));
  }

  Future<void> _showReceive(BuildContext context) async {
    try {
      await showDropReceiveDialog(context);
    } finally {
      _receiveUi = false;
      final idle = _receiveIdle;
      _receiveIdle = null;
      if (idle != null && !idle.isCompleted) idle.complete();
    }
  }

  /// Waits until the inbound progress dialog has closed, if it is up.
  Future<void> waitReceiveUiIdle() async {
    if (!_receiveUi) return;
    _receiveIdle ??= Completer<void>();
    try {
      await _receiveIdle!.future.timeout(const Duration(seconds: 4));
    } on TimeoutException {
      // Open the photo anyway rather than stalling behind a stuck dialog.
    }
  }

  void _onReceived(String message) {
    if (_resumed) return;
    unawaited(DeviceChannel.notifyDropReceived(message));
  }
}

class _LifecycleHook with WidgetsBindingObserver {
  _LifecycleHook(this.host);
  final DropListen host;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    host.onLifecycle(state);
  }
}
