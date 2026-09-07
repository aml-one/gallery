import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:developer' as developer;

import 'package:air_gesture/air_gesture.dart';
import 'package:drop_p2p/drop_p2p.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../core/device_channel.dart';
import '../core/gallery_prefs.dart';
import '../models/media_item.dart';
import 'drop_lan.dart';
import 'library_service.dart';

class DropPeer {
  const DropPeer({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.lastSeen,
    this.role = AirPeerRole.phone,
    this.os = AirPeerOs.other,
    this.camera = false,
    this.attention = 0,
    this.seesHand = false,
    this.aimPeerId,
    this.holdingCount,
    this.holdingKind,
    this.viaRadio = false,
  });

  final String id;
  final String name;
  final InternetAddress host;
  final int port;
  final DateTime lastSeen;
  final AirPeerRole role;
  final AirPeerOs os;
  final bool camera;
  final double attention;
  final bool seesHand;
  final String? aimPeerId;
  final int? holdingCount;
  final String? holdingKind;
  final bool viaRadio;

  bool get isHolding => (holdingCount ?? 0) > 0;

  bool aimsAt(String peerId) =>
      peerId.isNotEmpty && aimPeerId != null && aimPeerId == peerId;

  AirDropPeer get airPeer => AirDropPeer(
        id: id,
        name: name,
        role: role,
        os: os,
        camera: camera,
        attention: attention,
        seesHand: seesHand,
      );
}

String? dropAimPeerId(dynamic raw) {
  final id = raw is String ? raw.trim() : '';
  return id.isEmpty ? null : id;
}

class DropOffer {
  DropOffer({
    required this.id,
    required this.peerId,
    required this.peerName,
    required this.files,
    required this.from,
    this.airGrab = false,
  });

  final String id;
  final String peerId;
  final String peerName;
  final List<DropFileInfo> files;
  final InternetAddress from;
  final bool airGrab;
  Completer<bool>? decision;
}

class DropCancelled implements Exception {}

class DropDeclined implements Exception {
  @override
  String toString() => 'They declined this One Drop';
}

enum DropSendPhase { waiting, sending, done }

class DropSendProgress {
  const DropSendProgress({
    required this.phase,
    required this.label,
    required this.fraction,
    this.peerName = '',
  });

  final DropSendPhase phase;
  final String label;
  final double fraction;
  final String peerName;
}

class DropReceiveProgress {
  const DropReceiveProgress({
    required this.offerId,
    required this.peerName,
    required this.receivedBytes,
    required this.totalBytes,
    required this.fileIndex,
    required this.fileCount,
    this.done = false,
  });

  final String offerId;
  final String peerName;
  final int receivedBytes;
  final int totalBytes;
  final int fileIndex;
  final int fileCount;
  final bool done;

  double get fraction {
    if (done) return 1;
    if (totalBytes <= 0) return 0;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int get percent => (fraction * 100).round();
}

int dropOfferTotalBytes(List<DropFileInfo> files) {
  return files.fold<int>(0, (sum, file) => sum + file.size);
}

int dropOfferPriorBytes(List<DropFileInfo> files, int index) {
  var n = 0;
  final last = index.clamp(0, files.length);
  for (var i = 0; i < last; i++) {
    n += files[i].size;
  }
  return n;
}

class DropSendCancelToken {
  bool _cancelled = false;
  HttpClient? _client;

  bool get isCancelled => _cancelled;

  void bind(HttpClient client) => _client = client;

  void cancel() {
    _cancelled = true;
    try {
      _client?.close(force: true);
    } catch (_) {}
  }
}

const _dropSendReadBytes = 512 * 1024;

Stream<List<int>> _dropFileChunks(File file) async* {
  final raf = await file.open();
  try {
    while (true) {
      final chunk = await raf.read(_dropSendReadBytes);
      if (chunk.isEmpty) break;
      yield chunk;
    }
  } finally {
    await raf.close();
  }
}

void _oneDropXferLog(String message) {
  developer.log(message, name: 'OneDropXfer');
}

String _oneDropXferRate(int bytes, Duration elapsed) {
  final ms = elapsed.inMilliseconds;
  if (bytes <= 0 || ms <= 0) return 'n/a';
  final mibPerSec = bytes / (ms / 1000) / (1024 * 1024);
  return '${mibPerSec.toStringAsFixed(2)} MiB/s';
}

Map<String, dynamic> _decodeOfferResponse(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    throw StateError('No response from peer');
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } on FormatException {
    // Older peers (desktop One Drop) reply with plain text like "too_large".
  }
  final lower = trimmed.toLowerCase();
  if (lower == 'too_large' || lower.contains('too_large')) {
    throw StateError(dropTooLargeMessage());
  }
  if (lower == 'bad_offer' || lower.contains('bad_offer')) {
    throw StateError('Could not send this file');
  }
  throw StateError('Could not send');
}

class DropFileInfo {
  const DropFileInfo({
    required this.name,
    required this.kind,
    required this.size,
  });

  final String name;
  final String kind;
  final int size;

  Map<String, dynamic> toJson() => {'name': name, 'kind': kind, 'size': size};

  static DropFileInfo fromJson(Map<String, dynamic> json) => DropFileInfo(
        name: json['name'] as String? ?? 'photo.jpg',
        kind: normalizeDropKind(json['kind'] as String?),
        size: (json['size'] as num?)?.toInt() ?? 0,
      );
}

class DropService {
  DropService._();
  static final instance = DropService._();

  static const _udpPort = 4071;
  /// Phone videos routinely exceed 80 MB; receive streams to disk so this is safe.
  static const _maxFile = dropMaxFileBytes;
  static const _maxFiles = dropMaxFiles;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _announce;
  Timer? _prune;
  StreamSubscription<DropP2pSighting>? _radio;
  int _httpPort = 0;
  String _peerId = '';
  bool _running = false;
  bool _acceptIncoming = true;
  bool _lanListed = false;
  List<InternetAddress> _localIpv4 = const [];

  final _peers = <String, DropPeer>{};
  final _offers = <String, DropOffer>{};
  final peers = StreamController<List<DropPeer>>.broadcast();
  final incoming = StreamController<DropOffer>.broadcast();
  final received = StreamController<String>.broadcast();
  final receiving = StreamController<DropReceiveProgress>.broadcast();
  final catches = StreamController<DropPeer>.broadcast();
  DropReceiveProgress? currentReceive;
  List<GalleryItem> lastReceived = const [];
  final _inboxByOffer = <String, List<GalleryItem>>{};
  DateTime _receiveEmitAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _cameraCapable = false;
  bool _seesHand = false;
  double _attention = 0;
  DateTime _attentionAt = DateTime.fromMillisecondsSinceEpoch(0);
  AirHolding? _holding;
  String? _aimPeerId;

  bool get running => _running;
  String get peerId => _peerId;
  bool get cameraCapable => _cameraCapable;
  bool get seesHand => _seesHand;
  AirHolding? get holding => _holding;
  List<DropPeer> get peerList => _peers.values.toList();

  AirPeerRole get localRole =>
      Platform.isAndroid ? AirPeerRole.phone : AirPeerRole.desktop;

  AirPeerOs get localOs {
    if (Platform.isAndroid) return AirPeerOs.android;
    if (Platform.isWindows) return AirPeerOs.windows;
    if (Platform.isMacOS) return AirPeerOs.macos;
    if (Platform.isLinux) return AirPeerOs.linux;
    return AirPeerOs.other;
  }

  void setCameraCapable(bool value) {
    if (_cameraCapable == value) return;
    _cameraCapable = value;
    announceNow();
  }

  void setHolding(AirHolding? next) {
    final same = (_holding?.count == next?.count) &&
        (_holding?.kind == next?.kind);
    if (same) return;
    _holding = next;
    announceNow();
  }

  void setAttention(double value) {
    final next = value.clamp(0.0, 1.0);
    final now = DateTime.now();
    final flipped = (next >= kLookingAttention) != (_attention >= kLookingAttention);
    if (!flipped && (next - _attention).abs() < 0.08) return;
    if (!flipped && now.difference(_attentionAt) < const Duration(milliseconds: 180)) {
      return;
    }
    _attention = next;
    _attentionAt = now;
    announceNow();
  }

  void setSeesHand(bool value) {
    if (_seesHand == value) return;
    _seesHand = value;
    announceNow();
  }

  void setAim(String? peerId) {
    final next = (peerId == null || peerId.isEmpty) ? null : peerId;
    if (_aimPeerId == next) return;
    _aimPeerId = next;
    announceNow();
  }

  void sendCatch(DropPeer peer) {
    if (!_running || _udp == null) return;
    final payload = utf8.encode(
      jsonEncode({
        'v': 1,
        'type': 'catch',
        'peerId': _peerId,
        'toPeerId': peer.id,
      }),
    );
    _udp?.send(payload, peer.host, _udpPort);
  }

  Future<void> start({bool acceptIncoming = true}) async {
    if (_running && _acceptIncoming == acceptIncoming) return;
    if (_running) await stop();
    if (Platform.environment['FLUTTER_TEST'] == 'true') return;
    _acceptIncoming = acceptIncoming;
    try {
      _peerId = await GalleryPrefs.ensurePeerId();
      _localIpv4 = await dropLocalIpv4Addresses();
      if (acceptIncoming) {
        _httpPort = await _bindHttp();
      } else {
        _httpPort = 0;
      }
      // OneDrop owns UDP 4071 when it is installed. Gallery still binds an
      // ephemeral socket so sendCatch can talk, then reads OneDrop's peer list.
      _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        acceptIncoming ? _udpPort : 0,
        reuseAddress: true,
        reusePort: Platform.isMacOS,
      );
      _udp!.broadcastEnabled = true;
      _udp!.listen(_onUdp);
      if (acceptIncoming) {
        _announce =
            Timer.periodic(const Duration(seconds: 2), (_) => _broadcast());
      }
      _prune = Timer.periodic(const Duration(seconds: 4), (_) {
        unawaited(refreshLan());
      });
      _running = true;
      await refreshLan();
      if (acceptIncoming) {
        _broadcast();
        if (DropP2p.supported) {
          _radio ??= DropP2p.sightings.listen(_onRadio);
          await DropP2p.start(
            peerId: _peerId,
            name: GalleryPrefs.dropDisplayName,
            port: _httpPort,
            role: airRoleWire(localRole),
            os: airOsWire(localOs),
          );
        }
      }
    } catch (_) {
      await stop();
    }
  }

  void announceNow() {
    if (_running) _broadcast();
  }

  Future<void> stop() async {
    _running = false;
    _announce?.cancel();
    _prune?.cancel();
    await _radio?.cancel();
    _radio = null;
    await DropP2p.stop();
    _udp?.close();
    await _http?.close(force: true);
    _http = null;
    _udp = null;
    _peers.clear();
    _lanListed = false;
    _localIpv4 = const [];
    peers.add(const []);
  }

  /// Re-read LAN addresses and drop peers that are no longer on this Wi‑Fi.
  Future<void> refreshLan() async {
    _localIpv4 = await dropLocalIpv4Addresses();
    _lanListed = true;
    if (!_acceptIncoming) {
      await _ingestOneDropPeers();
      return;
    }
    _expirePeers();
  }

  Future<void> _ingestOneDropPeers() async {
    final rows = await DeviceChannel.listOneDropPeers();
    final next = <String, DropPeer>{};
    for (final row in rows) {
      if (row.id.isEmpty || row.port <= 0) continue;
      final host = InternetAddress.tryParse(row.host);
      if (host == null) continue;
      next[row.id] = DropPeer(
        id: row.id,
        name: row.name.isEmpty ? 'Nearby' : row.name,
        host: host,
        port: row.port,
        lastSeen: DateTime.now(),
      );
    }
    _peers
      ..clear()
      ..addAll(next);
    peers.add(peerList);
  }

  Future<void> send(
    DropPeer peer,
    List<GalleryItem> items, {
    DropSendCancelToken? cancel,
    void Function(DropSendProgress progress)? onProgress,
    bool airGrab = false,
  }) async {
    final files = <({DropFileInfo info, File file})>[];
    var unread = 0;
    var tooLarge = 0;
    for (final item in items.take(_maxFiles)) {
      if (item.path != null && item.path!.endsWith('.gvault')) continue;
      final file = await item.resolveFile();
      if (file == null || !file.existsSync()) {
        unread++;
        continue;
      }
      final size = file.lengthSync();
      if (size <= 0) {
        unread++;
        continue;
      }
      if (size > _maxFile) {
        tooLarge++;
        continue;
      }
      files.add((
        info: DropFileInfo(
          name: item.displayName,
          kind: item.isVideo ? 'video' : 'image',
          size: size,
        ),
        file: file,
      ));
    }
    if (files.isEmpty) {
      if (tooLarge > 0) {
        throw StateError(dropTooLargeMessage());
      }
      if (unread > 0) {
        throw StateError('Could not read the video file');
      }
      throw StateError('Nothing to send');
    }
    if (cancel?.isCancelled == true) throw DropCancelled();

    final totalBytes = files.fold<int>(0, (sum, file) => sum + file.info.size);
    var sentBytes = 0;
    var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

    void emit(DropSendProgress progress, {bool force = false}) {
      final now = DateTime.now();
      if (!force && now.difference(lastEmit) < const Duration(milliseconds: 80)) {
        return;
      }
      lastEmit = now;
      onProgress?.call(progress);
    }

    void sendingLabel(int index, {bool force = false}) {
      emit(
        DropSendProgress(
          phase: DropSendPhase.sending,
          peerName: peer.name,
          fraction: totalBytes <= 0 ? 0 : sentBytes / totalBytes,
          label: files.length == 1
              ? 'Sending'
              : 'Sending ${index + 1} of ${files.length}',
        ),
        force: force,
      );
    }

    final client = HttpClient()
      ..autoUncompress = false
      ..idleTimeout = const Duration(minutes: 30)
      ..connectionTimeout = const Duration(seconds: 20);
    cancel?.bind(client);
    var radio = peer.viaRadio;
    var target = peer;
    final xfer = Stopwatch()..start();
    var phaseAtMs = 0;
    void xferPhase(String name, {String detail = ''}) {
      final now = xfer.elapsedMilliseconds;
      final delta = now - phaseAtMs;
      phaseAtMs = now;
      final extra = detail.isEmpty ? '' : ' $detail';
      _oneDropXferLog('send $name +${delta}ms (t=${now}ms)$extra');
    }

    _oneDropXferLog(
      'send start peer=${peer.name} radio=$radio airGrab=$airGrab '
      'files=${files.length} bytes=$totalBytes '
      'host=${peer.host.address}:${peer.port}',
    );
    try {
      if (radio) {
        emit(
          DropSendProgress(
            phase: DropSendPhase.waiting,
            peerName: peer.name,
            fraction: 0,
            label: 'Opening a private Wi-Fi link…',
          ),
          force: true,
        );
        final link = await DropP2p.connect(peer.id);
        if (cancel?.isCancelled == true) throw DropCancelled();
        target = DropPeer(
          id: peer.id,
          name: peer.name,
          host: InternetAddress(link.host),
          port: link.port,
          lastSeen: peer.lastSeen,
          role: peer.role,
          os: peer.os,
          camera: peer.camera,
          attention: peer.attention,
          seesHand: peer.seesHand,
          aimPeerId: peer.aimPeerId,
          holdingCount: peer.holdingCount,
          holdingKind: peer.holdingKind,
        );
        xferPhase(
          'radio',
          detail: 'host=${link.host}:${link.port}',
        );
      }
      emit(
        DropSendProgress(
          phase: DropSendPhase.waiting,
          peerName: peer.name,
          fraction: 0,
          label: 'Waiting for ${peer.name} to accept',
        ),
        force: true,
      );
      final origin = 'http://${target.host.address}:${target.port}';
      final offer = await client.postUrl(Uri.parse('$origin/drop/offer'));
      if (cancel?.isCancelled == true) throw DropCancelled();
      offer.headers.contentType = ContentType.json;
      offer.add(
        utf8.encode(
          jsonEncode({
            'peerId': _peerId,
            'name': GalleryPrefs.dropDisplayName,
            'files': [for (final f in files) f.info.toJson()],
            if (airGrab) 'airGrab': true,
          }),
        ),
      );
      final offered = await offer.close();
      if (cancel?.isCancelled == true) throw DropCancelled();
      final body = _decodeOfferResponse(
        await offered.transform(utf8.decoder).join(),
      );
      if (body['accept'] != true) {
        final err = '${body['error'] ?? ''}'.trim().toLowerCase();
        if (err == 'too_large' || err == 'too large') {
          throw StateError(dropTooLargeMessage());
        }
        throw DropDeclined();
      }
      final offerId = body['offerId'] as String;
      xferPhase('accept', detail: 'offerId=$offerId');
      final bytesWatch = Stopwatch()..start();
      for (var i = 0; i < files.length; i++) {
        if (cancel?.isCancelled == true) throw DropCancelled();
        sendingLabel(i, force: true);
        final fileWatch = Stopwatch()..start();
        final put = await client.putUrl(
          Uri.parse('$origin/drop/offer/$offerId/file/$i'),
        );
        put.headers.contentLength = files[i].info.size;
        var fileSent = 0;
        await put.addStream(
          _dropFileChunks(files[i].file).map((chunk) {
            if (cancel?.isCancelled == true) {
              throw DropCancelled();
            }
            fileSent += chunk.length;
            sentBytes = files.take(i).fold<int>(0, (n, f) => n + f.info.size) +
                fileSent;
            sendingLabel(i);
            return chunk;
          }),
        );
        final done = await put.close();
        if (done.statusCode != 200) {
          throw StateError('Transfer failed on ${files[i].info.name}');
        }
        sentBytes = files.take(i + 1).fold<int>(0, (n, f) => n + f.info.size);
        fileWatch.stop();
        xferPhase(
          'file[$i]',
          detail:
              '${files[i].info.name} ${files[i].info.size}B '
              '${_oneDropXferRate(files[i].info.size, fileWatch.elapsed)}',
        );
      }
      bytesWatch.stop();
      xferPhase(
        'bytes',
        detail: '$totalBytes B ${_oneDropXferRate(totalBytes, bytesWatch.elapsed)}',
      );
      emit(
        DropSendProgress(
          phase: DropSendPhase.done,
          peerName: peer.name,
          fraction: 1,
          label: 'Sent to ${peer.name}',
        ),
        force: true,
      );
      xferPhase('done');
    } on DropCancelled {
      rethrow;
    } on DropDeclined {
      rethrow;
    } catch (error) {
      if (cancel?.isCancelled == true) throw DropCancelled();
      rethrow;
    } finally {
      if (radio) {
        final tear = Stopwatch()..start();
        await DropP2p.teardown();
        tear.stop();
        _oneDropXferLog(
          'send teardown +${tear.elapsedMilliseconds}ms '
          '(t=${xfer.elapsedMilliseconds}ms)',
        );
      }
      client.close(force: true);
    }
  }

  Future<int> _bindHttp() async {
    final app = Router()
      ..get('/drop/hello', (Request req) {
        return Response.ok(
          jsonEncode({
            'peerId': _peerId,
            'name': GalleryPrefs.dropDisplayName,
            'protocol': 1,
          }),
          headers: {'content-type': 'application/json'},
        );
      })
      ..post('/drop/offer', _onOffer)
      ..put('/drop/offer/<id>/file/<index>', _onFile);
    _http = await shelf_io.serve(app.call, InternetAddress.anyIPv4, 0);
    _http!.idleTimeout = const Duration(minutes: 30);
    return _http!.port;
  }

  Future<Response> _onOffer(Request request) async {
    final json = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    final peerId = json['peerId'] as String? ?? '';
    final name = json['name'] as String? ?? 'Gallery';
    final files = [
      for (final row in (json['files'] as List? ?? const []))
        DropFileInfo.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
    if (peerId.isEmpty || files.isEmpty || files.length > _maxFiles) {
      return Response.badRequest(
        body: jsonEncode({'accept': false, 'error': 'bad_offer'}),
        headers: {'content-type': 'application/json'},
      );
    }
    if (galleryShouldRejectOffer(files.map((file) => file.kind))) {
      return Response.ok(
        jsonEncode({'accept': false, 'error': 'files_not_supported'}),
        headers: {'content-type': 'application/json'},
      );
    }
    if (files.any((f) => f.size <= 0 || f.size > _maxFile)) {
      return Response.badRequest(
        body: jsonEncode({'accept': false, 'error': 'too_large'}),
        headers: {'content-type': 'application/json'},
      );
    }
    final from = request.context['shelf.io.connection_info'] is HttpConnectionInfo
        ? (request.context['shelf.io.connection_info'] as HttpConnectionInfo)
            .remoteAddress
        : InternetAddress.loopbackIPv4;
    final airGrab = json['airGrab'] == true;
    final offerWatch = Stopwatch()..start();
    _oneDropXferLog(
      'recv offer from=$name airGrab=$airGrab '
      'files=${files.length} bytes=${dropOfferTotalBytes(files)}',
    );
    final offer = DropOffer(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(16),
      peerId: peerId,
      peerName: name,
      files: files,
      from: from,
      airGrab: airGrab,
    );
    final auto = GalleryPrefs.shouldAutoAccept(
      peerId: peerId,
      airGrab: airGrab,
    );
    if (auto) {
      _offers[offer.id] = offer;
      _publishReceive(offer, 0, dropOfferTotalBytes(offer.files), 0, force: true);
      unawaited(GalleryPrefs.rememberPeer(DropKnownPeer(id: peerId, name: name, lastAt: DateTime.now())));
      _oneDropXferLog(
        'recv accept auto +${offerWatch.elapsedMilliseconds}ms',
      );
      return Response.ok(
        jsonEncode({'offerId': offer.id, 'accept': true}),
        headers: {'content-type': 'application/json'},
      );
    }
    offer.decision = Completer<bool>();
    _offers[offer.id] = offer;
    incoming.add(offer);
    final accepted = await offer.decision!.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () => false,
    );
    if (!accepted) {
      _offers.remove(offer.id);
      _inboxByOffer.remove(offer.id);
      unawaited(DeviceChannel.cancelIncomingDrop(offer.id));
      return Response.ok(
        jsonEncode({'offerId': offer.id, 'accept': false}),
        headers: {'content-type': 'application/json'},
      );
    }
    unawaited(
      GalleryPrefs.rememberPeer(
        DropKnownPeer(id: peerId, name: name, lastAt: DateTime.now()),
      ),
    );
    _oneDropXferLog(
      'recv accept wait +${offerWatch.elapsedMilliseconds}ms accepted=$accepted',
    );
    return Response.ok(
      jsonEncode({'offerId': offer.id, 'accept': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  Future<Response> _onFile(Request request, String id, String indexRaw) async {
    final offer = _offers[id];
    if (offer == null) return Response.notFound('missing');
    final index = int.tryParse(indexRaw) ?? -1;
    if (index < 0 || index >= offer.files.length) {
      return Response.badRequest(body: 'bad_index');
    }
    final info = offer.files[index];
    final total = dropOfferTotalBytes(offer.files);
    final prior = dropOfferPriorBytes(offer.files, index);
    var current = 0;
    _publishReceive(offer, prior, total, index, force: true);
    final readWatch = Stopwatch()..start();
    final tempDir = await getTemporaryDirectory();
    final temp = File(
      p.join(
        tempDir.path,
        'onedrop-recv-${offer.id}-$index-${info.name}',
      ),
    );
    IOSink? sink;
    try {
      final out = temp.openWrite();
      sink = out;
      await for (final chunk in request.read()) {
        current += chunk.length;
        if (current > _maxFile) {
          await out.close();
          sink = null;
          if (temp.existsSync()) temp.deleteSync();
          return Response.badRequest(body: 'too_large');
        }
        out.add(chunk);
        _publishReceive(offer, prior + current, total, index);
      }
      await out.flush();
      await out.close();
      sink = null;
    } catch (error) {
      try {
        await sink?.close();
      } catch (_) {}
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } catch (_) {}
      }
      rethrow;
    }
    readWatch.stop();
    final length = temp.existsSync() ? temp.lengthSync() : 0;
    _oneDropXferLog(
      'recv file[$index] read ${length}B '
      '${_oneDropXferRate(length, readWatch.elapsed)} '
      '(${readWatch.elapsedMilliseconds}ms) from=${offer.peerName}',
    );
    if (length <= 0 || length > _maxFile) {
      if (temp.existsSync()) temp.deleteSync();
      return Response.badRequest(body: 'too_large');
    }
    final saveWatch = Stopwatch()..start();
    final saved = await DropInbox.saveFile(temp, info);
    saveWatch.stop();
    _oneDropXferLog(
      'recv file[$index] save +${saveWatch.elapsedMilliseconds}ms '
      'ok=${saved != null}',
    );
    try {
      if (temp.existsSync()) temp.deleteSync();
    } catch (_) {}
    if (saved != null) {
      _inboxByOffer.putIfAbsent(id, () => []).add(saved);
    }
    if (index == offer.files.length - 1) {
      _offers.remove(id);
      lastReceived = List<GalleryItem>.unmodifiable(
        _inboxByOffer.remove(id) ?? const <GalleryItem>[],
      );
      _publishReceive(offer, total, total, index, force: true, done: true);
      received.add(
        offer.files.length == 1
            ? 'Received 1 item from ${offer.peerName}'
            : 'Received ${offer.files.length} items from ${offer.peerName}',
      );
    } else {
      _publishReceive(
        offer,
        prior + info.size,
        total,
        index + 1,
        force: true,
      );
    }
    return Response.ok(
      jsonEncode({'ok': true}),
      headers: {'content-type': 'application/json'},
    );
  }

  void _publishReceive(
    DropOffer offer,
    int received,
    int total,
    int fileIndex, {
    bool force = false,
    bool done = false,
  }) {
    final now = DateTime.now();
    if (!force &&
        !done &&
        now.difference(_receiveEmitAt).inMilliseconds < 50) {
      return;
    }
    _receiveEmitAt = now;
    final progress = DropReceiveProgress(
      offerId: offer.id,
      peerName: offer.peerName,
      receivedBytes: total <= 0 ? received : received.clamp(0, total),
      totalBytes: total,
      fileIndex: fileIndex.clamp(0, offer.files.length),
      fileCount: offer.files.length,
      done: done,
    );
    currentReceive = progress;
    receiving.add(progress);
  }

  void decide(DropOffer offer, bool accept) {
    final pending = offer.decision;
    if (pending == null || pending.isCompleted) return;
    pending.complete(accept);
    if (accept) {
      _publishReceive(
        offer,
        0,
        dropOfferTotalBytes(offer.files),
        0,
        force: true,
      );
    }
  }

  void decideById(String id, bool accept) {
    final offer = _offers[id];
    if (offer == null) return;
    decide(offer, accept);
  }

  List<DropOffer> get pendingAsks {
    return _offers.values
        .where(
          (offer) =>
              offer.decision != null && !offer.decision!.isCompleted,
        )
        .toList();
  }

  void _onUdp(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final packet = _udp?.receive();
    if (packet == null) return;
    try {
      final json = jsonDecode(utf8.decode(packet.data)) as Map<String, dynamic>;
      if (json['v'] != 1) return;
      final id = json['peerId'] as String? ?? '';
      if (id.isEmpty || id == _peerId) return;
      if (dropHostIsSelf(packet.address, _localIpv4)) return;
      if (json['type'] == 'catch') {
        if (json['toPeerId'] != _peerId) return;
        if (_lanListed && !dropHostOnLocalLan(packet.address, _localIpv4)) {
          return;
        }
        final holder = _peers[id];
        if (holder != null) catches.add(holder);
        return;
      }
      final port = (json['port'] as num?)?.toInt() ?? 0;
      if (port <= 0) return;
      if (_lanListed && !dropHostOnLocalLan(packet.address, _localIpv4)) {
        return;
      }
      final holding = AirHolding.fromJson(json['holding']);
      _peers[id] = DropPeer(
        id: id,
        name: json['name'] as String? ?? 'Gallery',
        host: packet.address,
        port: port,
        lastSeen: DateTime.now(),
        role: parseAirRole(json['role']),
        os: parseAirOs(json['os']),
        camera: json['camera'] == true,
        attention: attentionFromWire(json['attention']),
        seesHand: json['hand'] == true,
        aimPeerId: dropAimPeerId(json['aim']),
        holdingCount: holding?.count,
        holdingKind: holding?.kind,
      );
      peers.add(peerList);
    } catch (_) {}
  }

  Future<void> _broadcast() async {
    if (!_acceptIncoming) return;
    _localIpv4 = await dropLocalIpv4Addresses();
    _lanListed = true;
    _expirePeers();
    if (!_running || _udp == null || _localIpv4.isEmpty) return;
    final payload = utf8.encode(
      jsonEncode({
        'v': 1,
        'peerId': _peerId,
        'name': GalleryPrefs.dropDisplayName,
        'port': _httpPort,
        'role': airRoleWire(localRole),
        'os': airOsWire(localOs),
        'camera': _cameraCapable,
        'attention': attentionToWire(_attention),
        'hand': _seesHand,
        'aim': _aimPeerId,
        'holding': _holding?.toJson(),
      }),
    );
    final known = <InternetAddress>[
      for (final peer in _peers.values)
        if (!peer.viaRadio) peer.host,
    ];
    for (final dest in await dropAnnounceDestinations(
      local: _localIpv4,
      knownPeers: known,
    )) {
      _udp?.send(payload, dest, _udpPort);
    }
  }

  void _onRadio(DropP2pSighting row) {
    if (!_running || row.peerId == _peerId) return;
    final existing = _peers[row.peerId];
    if (existing != null && !existing.viaRadio) return;
    _peers[row.peerId] = DropPeer(
      id: row.peerId,
      name: row.name,
      host: InternetAddress.anyIPv4,
      port: row.port,
      lastSeen: DateTime.now(),
      role: parseAirRole(row.role),
      os: parseAirOs(row.os),
      viaRadio: true,
    );
    peers.add(peerList);
  }

  void _expirePeers() {
    final now = DateTime.now();
    _peers.removeWhere((_, peer) {
      if (peer.viaRadio) {
        return now.difference(peer.lastSeen) > dropRadioPeerTtl;
      }
      return !dropPeerStillHere(
        host: peer.host,
        lastSeen: peer.lastSeen,
        now: now,
        local: _localIpv4,
      );
    });
    peers.add(peerList);
  }
}

class DropInbox {
  DropInbox._();

  static Future<GalleryItem?> saveFile(File file, DropFileInfo info) async {
    if (dropKindIsFile(info.kind)) return null;
    if (Platform.isAndroid) {
      try {
        final entity = info.kind == 'video'
            ? await PhotoManager.editor.saveVideo(
                file,
                title: info.name,
              )
            : await PhotoManager.editor.saveImageWithPath(
                file.path,
                title: info.name,
              );
        return LibraryService.fromAsset(entity);
      } catch (_) {}
    }
    final copied = await _copyPictures(file, info.name);
    return LibraryService.fromFile(copied);
  }

  static Future<GalleryItem?> save(Uint8List bytes, DropFileInfo info) async {
    if (dropKindIsFile(info.kind)) return null;
    if (Platform.isAndroid) {
      try {
        final entity = info.kind == 'video'
            ? await PhotoManager.editor.saveVideo(
                await _temp(bytes, info.name),
                title: info.name,
              )
            : await PhotoManager.editor.saveImage(
                bytes,
                filename: info.name,
              );
        return LibraryService.fromAsset(entity);
      } catch (_) {}
    }
    final file = await _writePictures(bytes, info.name);
    return LibraryService.fromFile(file);
  }

  static Future<File> _temp(Uint8List bytes, String name) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<File> _writePictures(Uint8List bytes, String name) async {
    final home = Platform.environment['HOME'] ??
        (await getApplicationDocumentsDirectory()).parent.path;
    final dir = Directory(p.join(home, 'Pictures', 'GalleryInbox'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<File> _copyPictures(File source, String name) async {
    final home = Platform.environment['HOME'] ??
        (await getApplicationDocumentsDirectory()).parent.path;
    final dir = Directory(p.join(home, 'Pictures', 'GalleryInbox'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final file = File(p.join(dir.path, name));
    await source.copy(file.path);
    return file;
  }
}
