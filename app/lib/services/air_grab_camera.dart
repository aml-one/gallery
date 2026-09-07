import 'dart:async';
import 'dart:io';

import 'package:air_gesture/air_gesture.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Front-camera landmarks. Native work stays off the UI isolate.
class AirGrabCamera {
  AirGrabCamera._();

  static const _methods = MethodChannel('one.aml.gallery/air_grab');
  static const _events = EventChannel('one.aml.gallery/air_grab/frames');

  static StreamSubscription? _sub;
  static final _frames = StreamController<HandObservation>.broadcast();
  static var _running = false;

  static Stream<HandObservation> get frames => _frames.stream;
  static bool get running => _running;

  /// Honor overlay owns CameraX. Still attach the EventChannel so palm
  /// frames reach Dart — otherwise the fog stays white forever.
  static void listen() {
    if (!Platform.isAndroid) return;
    _sub ??= _events.receiveBroadcastStream().listen(_onEvent, onError: (error) {
      debugPrint('AIRGRAB frames error $error');
      _frames.add(HandObservation.empty);
    });
  }

  static Future<bool> hasCamera() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _methods.invokeMethod<bool>('hasCamera') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> start() async {
    if (!Platform.isAndroid) return false;
    listen();
    try {
      // Sender path needs face/gaze so palm→fist only arms while looking.
      // Catch overlay keeps hands-only (setWantGaze false) for Recents.
      await _methods.invokeMethod<void>('setWantGaze', true);
      final ok = await _methods.invokeMethod<bool>('start') ?? false;
      _running = ok;
      debugPrint('AIRGRAB camera start ok=$ok gaze=true');
      // A false result used to call stop() here. Honor overlay attach also
      // calls start(); that bumped bindGeneration, aborted this bind, then
      // stop() unbound the camera that had just come up. Leave native alone.
      return ok;
    } catch (error) {
      debugPrint('AIRGRAB camera start fail $error');
      await stop();
      return false;
    }
  }

  static Future<void> stop({bool force = false}) async {
    if (!_running && !force) return;
    if (_running) debugPrint('AIRGRAB camera stop');
    _running = false;
    if (!Platform.isAndroid) return;
    try {
      await _methods.invokeMethod<void>('setWantGaze', false);
      await _methods.invokeMethod<void>('stop');
    } catch (_) {}
  }

  static void _onEvent(dynamic raw) {
    if (raw is! Map) {
      _frames.add(HandObservation.empty);
      return;
    }
    _frames.add(observationFromFrameMap(Map<Object?, Object?>.from(raw)));
  }
}
