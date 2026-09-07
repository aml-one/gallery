import 'dart:async';
import 'dart:io';

import 'package:air_gesture/air_gesture.dart';
import 'package:drop_p2p/drop_p2p.dart';
import 'package:flutter/widgets.dart';

import '../core/device_channel.dart';
import '../core/gallery_prefs.dart';
import '../models/media_item.dart';
import 'air_grab_camera.dart';
import 'drop_service.dart';

enum AirGrabHud {
  hidden,
  listening,
  palm,
  holding,
  catchPrompt,
  pick,
  sending,
}

class AirGrabSession extends ChangeNotifier with WidgetsBindingObserver {
  AirGrabSession._();
  static final instance = AirGrabSession._();

  final _fsm = AirGrabFsm(
    palmFramesNeeded: 2,
    fistFramesNeeded: 4,
    cancelPalmFrames: 4,
    lostFramesNeeded: 4,
  );
  final _sources = <String, List<GalleryItem>>{};
  StreamSubscription<HandObservation>? _frames;
  AppLifecycleState _life = AppLifecycleState.resumed;
  var _attached = false;
  var _catching = false;
  var _catchFogShown = false;
  var _cameraAsked = false;
  var _honorCatchBind = false;
  var _catchClaimed = false;
  final _catchHolders = CatchHolderLatch<DropPeer>();
  final _handLatch = HandSeenLatch(onNeeded: 2, offNeeded: 2);
  var _sending = false;
  DropSendCancelToken? _sendCancel;
  var _handingOff = false;
  var _frameLog = 0;
  bool? _hasCam;

  AirGrabHud hud = AirGrabHud.hidden;
  String catchFrom = '';
  String facingName = '';
  var facingCatch = false;
  var catchLocked = false;
  String status = '';
  List<DropPeer> pickPeers = const [];
  DropSendProgress? sendProgress;
  var flyAway = false;

  bool get enabled => GalleryPrefs.airGrabEnabled;
  bool get _resumed =>
      _life == AppLifecycleState.resumed ||
      _life == AppLifecycleState.inactive;

  /// Viewer is open, or Select has at least one item. Recents grid is not enough.
  bool get _surfaceArmed => senderItems.isNotEmpty;

  List<GalleryItem> get senderItems {
    return _sources['viewer'] ?? _sources['select'] ?? const [];
  }

  DropPeer? get _holdingPeer {
    for (final peer in DropService.instance.peerList) {
      if (peer.isHolding) return peer;
    }
    return null;
  }

  DropPeer? get _activeHolder => _catchHolders.remember(_holdingPeer);

  List<AirDropPeer> get _nearby => [
        for (final peer in DropService.instance.peerList) peer.airPeer,
      ];

  bool get _nearbyOtherCamera {
    final holderId = _activeHolder?.id;
    return DropService.instance.peerList.any(
      (peer) => peer.camera && peer.id != holderId,
    );
  }

  bool get _wantCatchFog =>
      !_catchClaimed &&
      airGrabShouldShowCatchBeacon(
        armed: hud == AirGrabHud.holding,
        selfHolding: hud == AirGrabHud.holding,
        peerHolding: _activeHolder != null,
        selfHasCamera: _hasCam != false,
        nearbyOtherCamera: _nearbyOtherCamera,
      );

  void _refreshFacing() {
    _noteFacing(
      resolveLeftFrame(
        nearby: _nearby,
        holdTimedOut: false,
      ),
    );
  }

  void _noteFacing(LeftFrameDecision decision) {
    _publishAim(decision.target?.id);
    final name = decision.target?.name ?? '';
    final catchPalm = decision.action == LeftFrameAction.waitCatch;
    if (name == facingName && catchPalm == facingCatch) return;
    facingName = name;
    facingCatch = catchPalm;
    notifyListeners();
  }

  void _publishAim(String? id) {
    DropService.instance.setAim(_handingOff ? id : null);
  }

  bool get _aimedAtMe {
    final self = DropService.instance.peerId;
    return _activeHolder?.aimsAt(self) ?? false;
  }

  Future<void> attach() async {
    if (_attached) return;
    _attached = true;
    WidgetsBinding.instance.addObserver(this);
    DropService.instance.peers.stream.listen((_) => _onPeers());
    DropService.instance.catches.stream.listen(_onCatch);
    AirGrabCamera.listen();
    await refreshCapability();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _life = state;
    if (state == AppLifecycleState.detached) {
      unawaited(_stopCamera());
      return;
    }
    unawaited(_syncCamera());
  }

  Future<void> refreshCapability() async {
    if (!enabled) {
      _hasCam = false;
      DropService.instance.setCameraCapable(false);
      await disarmAll();
      return;
    }
    _hasCam = await AirGrabCamera.hasCamera();
    DropService.instance.setCameraCapable(_hasCam ?? false);
    await _syncCamera();
    notifyListeners();
  }

  Future<void> _advertiseCapability() async {
    if (!enabled) {
      DropService.instance.setCameraCapable(false);
      return;
    }
    _hasCam ??= await AirGrabCamera.hasCamera();
    DropService.instance.setCameraCapable(_hasCam ?? false);
  }

  Future<void> setEnabled(bool value) async {
    await GalleryPrefs.setAirGrabEnabled(value);
    if (value) unawaited(DeviceChannel.requestAirGrabOverlay(force: true));
    if (!value) unawaited(DeviceChannel.hideAirGrabCatch());
    await refreshCapability();
  }

  Future<void> setOff(bool off) => setEnabled(!off);

  Future<void> armSender(String source, List<GalleryItem> items) async {
    if (items.isEmpty) {
      await disarmSender(source);
      return;
    }
    _sources[source] = List<GalleryItem>.of(items);
    if (_fsm.phase != AirGrabPhase.holding) {
      _fsm.reset();
    }
    pickPeers = const [];
    debugPrint('AIRGRAB arm $source n=${items.length}');
    await _syncCamera();
    notifyListeners();
  }

  Future<void> disarmSender(String source) async {
    _sources.remove(source);
    if (senderItems.isEmpty) {
      // Full cancel — leaving the FSM in holding after delete kept the
      // camera hot and resurrected a deleted photo on the next fist.
      _handingOff = false;
      _fsm.reset();
      flyAway = false;
      pickPeers = const [];
      facingName = '';
      facingCatch = false;
      DropService.instance.setHolding(null);
      DropService.instance.setAim(null);
      if (hud != AirGrabHud.hidden &&
          hud != AirGrabHud.catchPrompt &&
          hud != AirGrabHud.sending) {
        hud = AirGrabHud.hidden;
      }
    }
    await _syncCamera();
    notifyListeners();
  }

  Future<void> disarmAll() async {
    _sources.clear();
    _catchHolders.clear();
    _catchClaimed = false;
    DropService.instance.setHolding(null);
    DropService.instance.setAim(null);
    hud = AirGrabHud.hidden;
    pickPeers = const [];
    facingName = '';
    flyAway = false;
    await _stopCamera();
    notifyListeners();
  }

  Future<void> pick(DropPeer peer) async {
    pickPeers = const [];
    await _sendTo(peer);
  }

  Future<void> cancelGrab() async {
    if (_sending) {
      _sendCancel?.cancel();
      return;
    }
    _handingOff = false;
    _fsm.reset();
    flyAway = false;
    pickPeers = const [];
    facingName = '';
    facingCatch = false;
    DropService.instance.setHolding(null);
    DropService.instance.setAim(null);
    hud = senderItems.isEmpty ? AirGrabHud.hidden : AirGrabHud.listening;
    notifyListeners();
    await _syncCamera();
  }

  Future<void> dismissPick() => cancelGrab();

  void _onPeers() {
    _refreshFacing();
    final holder = _activeHolder;
    if (_catchClaimed && holder == null) {
      _catchClaimed = false;
    }
    if (!enabled) {
      _hideCatchFog();
      unawaited(_syncCamera());
      return;
    }
    if (_wantCatchFog) {
      catchFrom = holder!.name;
      if (!_catchFogShown) {
        _catchFogShown = true;
        if (Platform.isAndroid) {
          unawaited(_notifyCatchFog());
        }
      }
      if (_resumed &&
          hud != AirGrabHud.catchPrompt &&
          hud != AirGrabHud.holding) {
        hud = AirGrabHud.catchPrompt;
        notifyListeners();
      }
      _applyCatchLock();
    } else {
      _hideCatchFog();
    }
    unawaited(_syncCamera());
  }

  void _hideCatchFog() {
    if (!_catchFogShown &&
        hud != AirGrabHud.catchPrompt &&
        !catchLocked) {
      return;
    }
    _catchFogShown = false;
    _handLatch.reset();
    DropService.instance.setSeesHand(false);
    DropService.instance.setAim(null);
    catchLocked = false;
    unawaited(DeviceChannel.hideAirGrabCatch());
    if (hud == AirGrabHud.catchPrompt) {
      hud = AirGrabHud.hidden;
      catchFrom = '';
      notifyListeners();
    }
  }

  Future<void> _notifyCatchFog() async {
    final holder = _activeHolder;
    if (holder == null) return;
    await DeviceChannel.notifyAirGrabCatch('', locked: catchLocked);
  }

  void _noteCatchHand(bool sees) {
    if (!_handLatch.ingest(sees)) return;
    DropService.instance.setSeesHand(_handLatch.latched);
    _applyCatchLock();
  }

  void _updateCatchHand(HandObservation frame) {
    _noteCatchHand(
      airGrabCatchSeesChosen(
        inFrame: frame.inFrame,
        shape: frame.shape,
        alreadyChosen: _handLatch.latched,
      ),
    );
  }

  void _applyCatchLock() {
    final next = airGrabCatchFogKind(
          aimedAtMe: _aimedAtMe,
          seesHand: _handLatch.latched,
        ) ==
        AirGrabFogKind.lock;
    _setCatchLocked(next);
  }

  void _setCatchLocked(bool next) {
    if (catchLocked == next) return;
    catchLocked = next;
    notifyListeners();
    if (_wantCatchFog && Platform.isAndroid) {
      unawaited(DeviceChannel.setAirGrabCatchLocked(next));
    }
  }

  void _onCatch(DropPeer peer) {
    if (_sending || senderItems.isEmpty) return;
    if (!_handingOff && hud != AirGrabHud.holding) return;
    unawaited(_sendTo(peer));
  }

  Future<void> _syncCamera() async {
    await _advertiseCapability();
    if (!enabled || _sending || _handingOff) {
      _catching = false;
      unawaited(DropP2p.setScanHard(false));
      await _stopCamera();
      return;
    }
    final wantCatch = !_catchClaimed &&
        airGrabWantCatchCamera(
      enabled: enabled,
      sending: _sending,
      handingOff: _handingOff,
      selfHolding: hud == AirGrabHud.holding,
      peerHolding: _activeHolder != null,
    ) &&
        _hasCam != false;
    final wantSender = airGrabWantSenderCamera(
      resumed: _resumed,
      surfaceArmed: _surfaceArmed,
      wantCatch: wantCatch,
    );
    _catching = wantCatch;
    unawaited(DropP2p.setScanHard(wantCatch || wantSender));
    if (!wantSender && !wantCatch) {
      if (hud == AirGrabHud.listening || hud == AirGrabHud.palm) {
        hud = AirGrabHud.hidden;
        notifyListeners();
      }
      if (_cameraAsked || AirGrabCamera.running || _frames != null) {
        await _stopCamera();
      }
      return;
    }
    if (wantCatch) DropService.instance.setHolding(null);
    _frames ??= AirGrabCamera.frames.listen(_onFrame);
    AirGrabCamera.listen();
    if (_cameraAsked || AirGrabCamera.running) return;
    _cameraAsked = true;
    // Honor overlay bind is owned by notifyAirGrabCatch. A second Dart
    // start() bumps bindGeneration and ANRs MagicOS.
    if (wantCatch && await _nativeOwnsCatchBind()) {
      debugPrint('AIRGRAB camera on native-catch hud=$hud');
      return;
    }
    final ok = await AirGrabCamera.start();
    debugPrint(
      'AIRGRAB camera on ok=$ok catch=$wantCatch sender=$wantSender '
      'hud=$hud resumed=$_resumed',
    );
    if (ok &&
        wantSender &&
        hud == AirGrabHud.hidden &&
        !_catching) {
      hud = AirGrabHud.listening;
      notifyListeners();
    }
  }

  Future<bool> _nativeOwnsCatchBind() async {
    if (_honorCatchBind) return true;
    final maker = (await DeviceChannel.manufacturer()).toLowerCase();
    _honorCatchBind =
        maker.contains('honor') || maker.contains('huawei');
    return _honorCatchBind;
  }

  Future<void> _stopCamera() async {
    final forceNative = _cameraAsked;
    _cameraAsked = false;
    await _frames?.cancel();
    _frames = null;
    await AirGrabCamera.stop(force: forceNative);
    DropService.instance.setAttention(0);
    DropService.instance.setSeesHand(false);
    _handLatch.reset();
    if (senderItems.isEmpty) {
      DropService.instance.setHolding(null);
    }
  }

  void _onFrame(HandObservation frame) {
    _frameLog++;
    if (frame.shape != HandShape.none ||
        _fsm.phase == AirGrabPhase.palm ||
        _fsm.phase == AirGrabPhase.holding ||
        _frameLog % 15 == 1) {
      debugPrint(
        'AIRGRAB frame shape=${frame.shape.name} in=${frame.inFrame} '
        'look=${frame.gaze.looking} att=${frame.gaze.attention.toStringAsFixed(2)} '
        'hud=$hud phase=${_fsm.phase.name}',
      );
    }
    DropService.instance.setAttention(frame.gaze.attention);
    if (_handingOff) return;
    if (_catching) {
      _updateCatchHand(frame);
      final event = _fsm.ingestReceiver(
        frame,
        peerHolding: _activeHolder != null,
        aimedAtThisScreen: true,
      );
      if (event.phase == AirGrabPhase.catchPalm) {
        final holder = _activeHolder;
        _catchClaimed = true;
        _catching = false;
        if (holder != null) DropService.instance.sendCatch(holder);
        _catchHolders.clear();
        hud = AirGrabHud.hidden;
        catchFrom = '';
        _catchFogShown = false;
        catchLocked = false;
        _handLatch.reset();
        DropService.instance.setSeesHand(false);
        unawaited(DeviceChannel.hideAirGrabCatch());
        notifyListeners();
        unawaited(_stopCamera());
      }
      return;
    }
    if (senderItems.isEmpty) return;
    final event = _fsm.ingestSender(frame);
    var next = hud;
    switch (event.phase) {
      case AirGrabPhase.palm:
        next = AirGrabHud.palm;
        DropService.instance.setHolding(null);
        DropService.instance.setAim(null);
      case AirGrabPhase.holding:
        next = AirGrabHud.holding;
        flyAway = false;
        DropService.instance.setHolding(
          AirHolding(count: senderItems.length, kind: _kind()),
        );
      case AirGrabPhase.leftFrame:
        unawaited(_onLeftFrame(timedOut: false));
        return;
      case AirGrabPhase.timedOut:
        unawaited(_onLeftFrame(timedOut: true));
        return;
      case AirGrabPhase.cancelled:
        next = AirGrabHud.hidden;
        flyAway = false;
        DropService.instance.setHolding(null);
        DropService.instance.setAim(null);
      case AirGrabPhase.idle:
        if (hud == AirGrabHud.palm || hud == AirGrabHud.holding) {
          next = AirGrabHud.listening;
        }
      case AirGrabPhase.catchPalm:
        break;
    }
    if (next != hud) {
      hud = next;
      notifyListeners();
    }
    if (hud == AirGrabHud.holding) _refreshFacing();
  }

  String _kind() {
    final videos = senderItems.where((item) => item.isVideo).length;
    if (videos == senderItems.length) return 'video';
    return 'photo';
  }

  Future<void> _onLeftFrame({required bool timedOut}) async {
    if (timedOut) {
      await cancelGrab();
      return;
    }
    _handingOff = true;
    notifyListeners();
    await _stopCamera();
    if (!_handingOff) return;
    var decision = resolveLeftFrame(
      nearby: _nearby,
      holdTimedOut: timedOut,
    );
    _noteFacing(decision);
    if (decision.dropsOnLeave) {
      DropService.instance.setHolding(null);
      await _applyLeftFrame(decision);
      return;
    }
    if (!timedOut) {
      final deadline = DateTime.now().add(leftFrameHandoverWait);
      while (DateTime.now().isBefore(deadline) && _handingOff && !_sending) {
        decision = resolveLeftFrame(
          nearby: _nearby,
          holdTimedOut: false,
        );
        _noteFacing(decision);
        if (decision.dropsOnLeave) {
          DropService.instance.setHolding(null);
          await _applyLeftFrame(decision);
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 70));
      }
      if (!_handingOff || _sending) return;
    }
    if (!_handingOff || _sending) return;
    await cancelGrab();
  }

  Future<void> _applyLeftFrame(LeftFrameDecision decision) async {
    if (!_handingOff) return;
    switch (decision.action) {
      case LeftFrameAction.autoSend:
        final target = _peerById(decision.target?.id);
        if (target != null) {
          await _sendTo(target);
          return;
        }
      case LeftFrameAction.pickNoCamera:
      case LeftFrameAction.pickAllDesktops:
        pickPeers = [
          for (final choice in decision.choices)
            if (_peerById(choice.id) != null) _peerById(choice.id)!,
        ];
        if (pickPeers.length == 1) {
          await _sendTo(pickPeers.first);
          return;
        }
        if (pickPeers.isNotEmpty) {
          hud = AirGrabHud.pick;
          notifyListeners();
          return;
        }
      case LeftFrameAction.waitCatch:
      case LeftFrameAction.none:
        break;
    }
    hud = AirGrabHud.hidden;
    flyAway = false;
    facingName = '';
    _handingOff = false;
    DropService.instance.setAim(null);
    _fsm.reset();
    notifyListeners();
  }

  DropPeer? _peerById(String? id) {
    if (id == null) return null;
    for (final peer in DropService.instance.peerList) {
      if (peer.id == id) return peer;
    }
    return null;
  }

  Future<void> _sendTo(DropPeer peer) async {
    if (_sending || senderItems.isEmpty) return;
    _sending = true;
    flyAway = true;
    hud = AirGrabHud.sending;
    status = 'Sending to ${peer.name}';
    DropService.instance.setHolding(null);
    DropService.instance.setAim(null);
    await _stopCamera();
    notifyListeners();
    final cancel = DropSendCancelToken();
    _sendCancel = cancel;
    try {
      await DropService.instance.send(
        peer,
        senderItems,
        airGrab: true,
        cancel: cancel,
        onProgress: (next) {
          sendProgress = next;
          notifyListeners();
        },
      );
      status = 'Sent to ${peer.name}';
    } on DropCancelled {
      status = '';
    } catch (error) {
      var message = '$error';
      if (message.startsWith('Bad state: ')) {
        message = message.substring('Bad state: '.length);
      }
      status = 'Could not send: $message';
    }
    _sendCancel = null;
    _sending = false;
    _handingOff = false;
    _fsm.reset();
    sendProgress = null;
    flyAway = false;
    hud = AirGrabHud.hidden;
    pickPeers = const [];
    notifyListeners();
    await _syncCamera();
  }
}
