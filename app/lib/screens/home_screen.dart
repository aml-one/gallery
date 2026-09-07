import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:aml_ui/aml_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/albums_grid.dart';
import '../core/bottom_chrome.dart';
import '../core/chrome_icons.dart';
import '../core/device_channel.dart';
import '../core/gallery_prefs.dart';
import '../core/jump_top.dart';
import '../models/media_item.dart';
import '../services/album_store.dart';
import '../services/biometric_gate.dart';
import '../services/drop_listen.dart';
import '../services/drop_service.dart';
import '../services/favorite_store.dart';
import '../services/library_service.dart';
import '../services/air_grab_session.dart';
import '../services/share_service.dart';
import '../widgets/air_grab_overlay.dart';
import '../services/thumb_cache.dart';
import '../services/trash_service.dart';
import '../services/vault_service.dart';
import '../widgets/library_grid.dart';
import '../widgets/media_thumb.dart';
import '../widgets/messageme_mark.dart';
import '../widgets/peek_card.dart';
import '../widgets/drop_share.dart';
import '../widgets/gathering_media.dart';
import '../widgets/selection_dock.dart';
import '../widgets/album_picker_sheet.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/share_album_dialog.dart';
import 'image_editor_screen.dart';
import 'info_screen.dart';
import 'settings_screen.dart';
import 'vault_screen.dart';
import 'viewer_screen.dart';

enum _Collection { recents, favorites, albums, folders, vault, trash }

const _immersiveStatusBar = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  _Collection _collection = _Collection.recents;
  MediaFilter _filter = MediaFilter.all;
  int _columns = 3;
  bool _loading = true;
  bool _selecting = false;
  bool _messageMe = false;
  List<GalleryItem> _items = [];
  List<GalleryAlbumInfo> _folders = [];
  List<UserAlbum> _albums = [];
  UserAlbum? _openedAlbum;
  int _trashCount = 0;
  GalleryItem? _trashCover;
  bool _trashUnlocked = false;
  bool _trashAuthBusy = false;
  bool _trashLockArmed = false;
  bool _awaitingMediaWrite = false;
  final Set<String> _selected = {};
  GalleryItem? _peek;
  final _peekScrub = ValueNotifier<double>(0);
  double _pinchBase = 3;
  bool _dropOpen = false;
  final _drop = DropService.instance;
  StreamSubscription<String>? _dropReceived;
  StreamSubscription<bool>? _mediaWrites;
  int _reloadGen = 0;
  late final AnimationController _headerVis;
  late final AnimationController _gridFade;
  late final ScrollController _scroll;
  bool _lightStatusIcons = false;
  bool _jumpingTop = false;

  @override
  void initState() {
    super.initState();
    _headerVis = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1,
    );
    _headerVis.addListener(_syncStatusIcons);
    _gridFade = AnimationController(
      vsync: this,
      duration: kJumpTopFade,
      value: 1,
    );
    _scroll = ScrollController();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_collection == _Collection.trash && _trashUnlocked) {
          _trashLockArmed = true;
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _lockTrashSession();
      default:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dropReceived?.cancel();
    _mediaWrites?.cancel();
    _peekScrub.dispose();
    _headerVis.removeListener(_syncStatusIcons);
    _headerVis.dispose();
    _gridFade.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    await GalleryPrefs.ensure();
    await DeviceChannel.ensureFirstRunPermissions();
    _filter = GalleryPrefs.filter;
    _columns = GalleryPrefs.columns;
    _messageMe = await ShareService.messageMeInstalled;
    await _drop.start();
    _dropReceived = _drop.received.stream.listen(_onDropReceived);
    _mediaWrites = DeviceChannel.mediaStoreWrites.listen((ok) {
      _awaitingMediaWrite = false;
      if (ok) unawaited(_reload());
    });
    if (!mounted) return;
    setState(
      () => _dropOpen = GalleryPrefs.dropAcceptMode == DropAcceptMode.everyone,
    );
    await _reload();
  }

  /// Honor's first MediaStore read is often empty. Paint Recents, then
  /// pull-to-refresh once. Do not sit on Gathering media through a retry loop.
  bool _emptyRecentsRefreshed = false;

  Future<void> _reload() async {
    final gen = ++_reloadGen;
    setState(() => _loading = _items.isEmpty);
    void applyPage(List<GalleryItem> soFar) {
      if (!mounted || gen != _reloadGen) return;
      if (soFar.isEmpty) return;
      if (_items.length >= LibraryService.pageSize) return;
      setState(() {
        _items = FavoriteStore.applyAll(soFar);
        _loading = false;
        _pruneSelectionIds();
      });
      _syncAirGrabSelect();
    }

    try {
      late List<GalleryItem> items;
      final albumsFuture = AlbumStore.all();
      final trashItems = await TrashService.visible();
      switch (_collection) {
        case _Collection.favorites:
          items = await LibraryService.loadFavorites(onPage: applyPage);
        case _Collection.trash:
          if (!_trashUnlocked) {
            items = const [];
          } else {
            items = trashItems;
            applyPage(trashItems);
          }
        case _Collection.recents:
        case _Collection.folders:
        case _Collection.vault:
          items = await LibraryService.loadRecents(onPage: applyPage);
        case _Collection.albums:
          if (_items.isNotEmpty) {
            items = _items;
          } else {
            items = await LibraryService.loadRecents(onPage: applyPage);
          }
      }
      if (!mounted || gen != _reloadGen) return;
      final recentsEmpty =
          items.isEmpty &&
          (_collection == _Collection.recents ||
              _collection == _Collection.folders ||
              _collection == _Collection.vault);
      if (recentsEmpty && !_emptyRecentsRefreshed) {
        _emptyRecentsRefreshed = true;
        setState(() {
          _items = items;
          _trashCount = trashItems.length;
          _trashCover = trashItems.firstOrNull;
          _loading = false;
          _pruneSelectionIds();
        });
        _syncAirGrabSelect();
        unawaited(_refreshFolders(gen, albumsFuture, trashItems));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _reloadGen) return;
          unawaited(_reload());
        });
        return;
      }
      if (items.isNotEmpty) _emptyRecentsRefreshed = false;
      setState(() {
        _items = items;
        _trashCount = trashItems.length;
        _trashCover = trashItems.firstOrNull;
        _loading = false;
        _pruneSelectionIds();
      });
      _syncAirGrabSelect();
      unawaited(_refreshFolders(gen, albumsFuture, trashItems));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || gen != _reloadGen) return;
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 120), () {
            if (!mounted || gen != _reloadGen) return;
            ThumbCache.instance.prefetch(
              _visible,
              ThumbCache.decodeWidthFor(
                galleryCellSize(this.context, _columns),
                MediaQuery.devicePixelRatioOf(this.context),
              ),
            );
          }),
        );
      });
    } catch (_) {
      if (!mounted || gen != _reloadGen) return;
      if (_items.isEmpty && !_emptyRecentsRefreshed) {
        _emptyRecentsRefreshed = true;
        setState(() => _loading = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _reloadGen) return;
          unawaited(_reload());
        });
        return;
      }
      setState(() => _loading = false);
    }
  }

  Future<void> _refreshFolders(
    int gen,
    Future<List<UserAlbum>> albumsFuture,
    List<GalleryItem> trashItems,
  ) async {
    var folders = _folders;
    var albums = _albums;
    try {
      folders = await LibraryService.loadFolders();
    } catch (_) {}
    try {
      albums = await albumsFuture;
    } catch (_) {}
    if (!mounted || gen != _reloadGen) return;
    _folders = folders;
    _albums = albums;
    _trashCount = trashItems.length;
    _trashCover = trashItems.firstOrNull;
    final showShelf =
        _collection == _Collection.albums ||
        _collection == _Collection.folders ||
        _collection == _Collection.trash;
    if (!showShelf) return;
    setState(() {});
  }

  List<GalleryItem> _visibleCached = const [];
  int _visibleStamp = -1;

  List<GalleryItem> get _visible {
    final stamp = Object.hash(
      identityHashCode(_items),
      _filter,
      _collection,
      _openedAlbum,
      _trashUnlocked,
    );
    if (stamp == _visibleStamp) return _visibleCached;
    if (_collection == _Collection.trash && !_trashUnlocked) {
      _visibleStamp = stamp;
      _visibleCached = const [];
      return _visibleCached;
    }
    Iterable<GalleryItem> source = _items;
    final album = _openedAlbum;
    if (album != null) {
      final byId = {for (final item in _items) item.id: item};
      source = album.memberIds.map((id) => byId[id]).whereType<GalleryItem>();
    }
    _visibleCached = source.where((item) {
      switch (_filter) {
        case MediaFilter.photos:
          return item.isImage;
        case MediaFilter.videos:
          return item.isVideo;
        case MediaFilter.all:
          return true;
      }
    }).toList();
    _visibleStamp = stamp;
    return _visibleCached;
  }

  List<GalleryItem> get _picked =>
      _items.where((item) => _selected.contains(item.id)).toList();

  Future<void> _open(GalleryItem item) async {
    final visible = _visible;
    final index = visible.indexWhere((entry) => entry.id == item.id);
    final deleted = await _openViewer(visible, index < 0 ? 0 : index);
    if (deleted == true && mounted) {
      await _reload();
      // Viewer delete can leave Select / AirGrab pointing at a gone file.
      _syncAirGrabSelect();
    }
  }

  Future<bool?> _openViewer(List<GalleryItem> items, int index) {
    if (items.isEmpty) return Future.value();
    return Navigator.of(context).push<bool>(
      PageRouteBuilder<bool>(
        opaque: true,
        barrierColor: Colors.black,
        pageBuilder: (_, _, _) => ViewerScreen(
          items: items,
          initialIndex: index.clamp(0, items.length - 1),
        ),
        transitionsBuilder: (_, animation, _, child) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          );
        },
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
      ),
    );
  }

  void _clearSelection() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    // Delete / share used to clear Select without this — AirGrab kept the
    // deleted thumb armed and false-grabbed from Recents.
    _syncAirGrabSelect();
  }

  /// Drop Select ids that vanished from the library (delete, trash, OS sync).
  void _pruneSelectionIds() {
    final live = {for (final item in _items) item.id};
    _selected.removeWhere((id) => !live.contains(id));
    if (_selected.isEmpty) _selecting = false;
  }

  Future<void> _share() async {
    final sent = await ShareService.shareSheet(_picked);
    if (!mounted || !sent) return;
    _clearSelection();
  }

  Future<void> _shareMessageMe() async {
    try {
      final picked = _picked;
      if (messageMeUsesAlbumShare(picked.length)) {
        final sent = await showShareAlbumDialog(context, items: picked);
        if (!mounted || !sent) return;
        _clearSelection();
        return;
      }
      await ShareService.shareFilesToMessageMe(picked);
      if (!mounted) return;
      _clearSelection();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }

  Future<void> _shareAlbum(UserAlbum album) async {
    final members = _items
        .where((item) => album.memberIds.contains(item.id))
        .toList();
    if (members.isEmpty) return;
    await showShareAlbumDialog(context, items: members, title: album.name);
  }

  Future<void> _refreshAlbumList() async {
    final albums = await AlbumStore.all();
    if (!mounted) return;
    setState(() {
      _albums = albums;
      if (_openedAlbum != null) {
        _openedAlbum = albums
            .where((item) => item.id == _openedAlbum!.id)
            .firstOrNull;
      }
    });
  }

  void _closeAlbum() {
    setState(() => _openedAlbum = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _openAlbum(UserAlbum album) {
    setState(() => _openedAlbum = album);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _revealHeader();
  }

  Future<void> _confirmDeleteAlbum(UserAlbum album) async {
    final ok = await showAppConfirmDialog(
      context: context,
      title: 'Delete ${album.name}?',
      message: 'Photos stay in Recents. Only this album is removed.',
      icon: Icons.delete_rounded,
      cancelLabel: 'Keep',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await AlbumStore.remove(album.id);
    if (_openedAlbum?.id == album.id) _closeAlbum();
    await _refreshAlbumList();
  }

  Future<void> _renameAlbum(UserAlbum album) async {
    final name = await showAppTextPrompt(
      context: context,
      title: 'Rename album',
      initial: album.name,
      hint: 'Album name',
      confirmLabel: 'Rename',
      icon: Icons.drive_file_rename_outline_rounded,
      validate: (value) {
        if (AlbumStore.normalizeName(value) ==
            AlbumStore.normalizeName(album.name)) {
          return null;
        }
        if (AlbumStore.nameTaken(value, exceptId: album.id)) {
          return 'That name is already used';
        }
        return null;
      },
    );
    if (name == null || name == album.name || !mounted) return;
    if (AlbumStore.nameTaken(name, exceptId: album.id)) return;
    await AlbumStore.rename(album.id, name);
    await _refreshAlbumList();
  }

  Future<bool> _createAlbum({List<String> memberIds = const []}) async {
    final name = await showAppTextPrompt(
      context: context,
      title: 'New album',
      hint: 'Album ${_albums.length + 1}',
      confirmLabel: 'Create',
      icon: Icons.photo_album_rounded,
      validate: (value) =>
          AlbumStore.nameTaken(value) ? 'That name is already used' : null,
    );
    if (name == null || !mounted) return false;
    final created = await AlbumStore.create(name);
    if (memberIds.isNotEmpty) {
      await AlbumStore.addMembers(created.id, memberIds);
    }
    await _refreshAlbumList();
    return true;
  }

  Future<void> _albumActions(UserAlbum album) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SettingsSurface(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SettingsNavTile(
                    icon: Icons.photo_album_rounded,
                    title: 'Open',
                    subtitle: album.name,
                    onTap: () => Navigator.pop(context, 'open'),
                  ),
                  SettingsNavTile(
                    icon: Icons.drive_file_rename_outline_rounded,
                    title: 'Rename',
                    subtitle: album.name,
                    onTap: () => Navigator.pop(context, 'rename'),
                  ),
                  if (_messageMe && album.memberIds.isNotEmpty)
                    SettingsNavTile(
                      icon: Icons.chat_bubble_rounded,
                      leading: const SizedBox(
                        width: 46,
                        height: 46,
                        child: Center(child: MessageMeGlyph(size: 28)),
                      ),
                      title: 'MessageMe',
                      subtitle: 'Share this album',
                      onTap: () => Navigator.pop(context, 'share'),
                    ),
                  SettingsNavTile(
                    icon: Icons.delete_rounded,
                    title: 'Delete album',
                    subtitle: 'Photos stay in Recents',
                    onTap: () => Navigator.pop(context, 'delete'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        _openAlbum(album);
      case 'rename':
        await _renameAlbum(album);
      case 'share':
        await _shareAlbum(album);
      case 'delete':
        await _confirmDeleteAlbum(album);
    }
  }

  void _onDropReceived(String message) {
    if (!mounted) return;
    unawaited(_openReceivedDrop(message));
  }

  Future<void> _openReceivedDrop(String message) async {
    final saved = List<GalleryItem>.of(_drop.lastReceived);
    unawaited(_reload());
    await DropListen.instance.waitReceiveUiIdle();
    if (!mounted) return;
    if (saved.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await _revealReceivedOnRecents(saved);
  }

  /// Incoming One Drop sits on Recents. Dismiss must not uncover a photo
  /// that was already open underneath.
  Future<void> _revealReceivedOnRecents(List<GalleryItem> saved) async {
    final nav = galleryNavigatorKey.currentState ?? Navigator.of(context);
    if (nav.canPop()) {
      nav.popUntil((route) => route.isFirst);
    }
    if (!mounted) return;
    _clearSelection();
    if (_collection != _Collection.recents || _openedAlbum != null) {
      _enterCollection(_Collection.recents);
    } else if (_scroll.hasClients) {
      _scroll.jumpTo(0);
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _openViewer(saved, 0);
  }

  Future<void> _dropSend() async {
    if (!await ensureDropDisplayName(context)) return;
    if (!mounted) return;
    final chosen = await showDropPeerSheet(context, items: _picked);
    if (chosen == null || !mounted) return;
    await showDropSendDialog(context, peer: chosen, items: _picked);
  }

  Future<void> _addToAlbum() async {
    final albums = await AlbumStore.all();
    if (!mounted) return;
    final chosen = await showAlbumPickerSheet(
      context,
      albums: albums,
      library: _items,
      selected: _picked,
    );
    if (!mounted || chosen == null) return;
    if (chosen == kAlbumPickerNew) {
      final created = await _createAlbum(memberIds: _selected.toList());
      if (!created) return;
    } else {
      await AlbumStore.addMembers(chosen, _selected);
    }
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    await _refreshAlbumList();
    _syncAirGrabSelect();
  }

  Future<void> _trash() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    final n = picked.length;
    final ok = await showAppConfirmDialog(
      context: context,
      title: n == 1
          ? (picked.first.isVideo ? 'Delete this video?' : 'Delete this photo?')
          : 'Delete $n items?',
      message: n == 1
          ? 'It will move to Recently deleted on this phone, and stay there for 30 days.'
          : 'They will move to Recently deleted on this phone, and stay there for 30 days.',
      icon: Icons.delete_rounded,
      confirmLabel: 'Delete',
      destructive: true,
      fromBottom: true,
    );
    if (ok != true || !mounted) return;
    _awaitingMediaWrite = true;
    await TrashService.moveMany(picked);
    if (!mounted) return;
    _clearSelection();
    await _reload();
  }

  Future<void> _toggleLoved() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    final loved = !picked.every((item) => item.isFavorite);
    final ids = {for (final item in picked) item.id};
    await FavoriteStore.setMany(picked, loved: loved);
    if (!mounted) return;
    setState(() {
      _items = [
        for (final item in _items)
          if (!ids.contains(item.id))
            item
          else if (_collection != _Collection.favorites || loved)
            item.copyWith(isFavorite: loved),
      ];
      if (_collection == _Collection.favorites && !loved) {
        _selected.removeAll(ids);
        if (_selected.isEmpty) _selecting = false;
      }
    });
    _syncAirGrabSelect();
  }

  Future<void> _restoreTrash() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    _awaitingMediaWrite = picked.any((item) => item.osTrashed);
    await TrashService.restore(picked);
    if (!mounted) return;
    _clearSelection();
    await _reload();
  }

  Future<void> _deleteForever() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    final n = picked.length;
    final ok = await showAppConfirmDialog(
      context: context,
      title: n == 1 ? 'Delete forever?' : 'Delete $n items forever?',
      message: n == 1
          ? 'This removes it from Recently deleted on this phone. It cannot be undone.'
          : 'This removes them from Recently deleted on this phone. It cannot be undone.',
      icon: Icons.delete_forever_rounded,
      confirmLabel: 'Delete forever',
      destructive: true,
      fromBottom: true,
    );
    if (ok != true || !mounted) return;
    _awaitingMediaWrite = picked.any((item) => item.osTrashed);
    await TrashService.deleteForever(picked);
    if (!mounted) return;
    _clearSelection();
    await _reload();
  }

  Future<void> _vault() async {
    if (!VaultService.unlocked) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const VaultScreen()));
    }
    if (!VaultService.unlocked) return;
    for (final item in _picked) {
      final file = await item.resolveFile();
      if (file != null) await VaultService.importFile(file);
    }
    if (!mounted) return;
    _clearSelection();
  }

  String get _heroSubtitle {
    if (_selecting && _selected.isNotEmpty) {
      return '${_selected.length} selected';
    }
    if (_openedAlbum != null) {
      final count = _openedAlbum!.memberIds.length;
      return count == 1 ? '1 item' : '$count items';
    }
    switch (_collection) {
      case _Collection.albums:
        return _albums.length == 1 ? '1 album' : '${_albums.length} albums';
      case _Collection.folders:
        return _folders.length == 1 ? '1 folder' : '${_folders.length} folders';
      case _Collection.favorites:
      case _Collection.recents:
      case _Collection.trash:
      case _Collection.vault:
        final count = _visible.length;
        return switch (_filter) {
          MediaFilter.photos => count == 1 ? '1 photo' : '$count photos',
          MediaFilter.videos => count == 1 ? '1 video' : '$count videos',
          MediaFilter.all => count == 1 ? '1 item' : '$count items',
        };
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    if (!mounted) return;
    setState(
      () => _dropOpen = GalleryPrefs.dropAcceptMode == DropAcceptMode.everyone,
    );
  }

  void _selectCollection(_Collection entry) {
    if (entry == _Collection.trash) {
      unawaited(_openTrash());
      return;
    }
    if (entry == _Collection.albums &&
        _collection == _Collection.albums &&
        _openedAlbum != null) {
      _closeAlbum();
      return;
    }
    _enterCollection(entry);
  }

  void _enterCollection(_Collection entry) {
    // Vault is a full-screen route, not a sticky home collection — otherwise
    // backswipe pops VaultScreen and leaves the Recents grid titled "Vault".
    if (entry == _Collection.vault) {
      unawaited(_openVaultScreen());
      return;
    }
    if (_collection == _Collection.trash && entry != _Collection.trash) {
      _trashUnlocked = false;
      _trashLockArmed = false;
      _awaitingMediaWrite = false;
    }
    if (entry == _Collection.trash) {
      _trashLockArmed = false;
    }
    setState(() {
      _collection = entry;
      _openedAlbum = null;
      _emptyRecentsRefreshed = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _reload();
  }

  Future<void> _openVaultScreen() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const VaultScreen()));
    if (!mounted) return;
    // Clear a stuck vault title if an older path left `_collection` on vault.
    if (_collection == _Collection.vault) {
      _enterCollection(_Collection.recents);
    }
  }

  Future<void> _openTrash() async {
    if (_trashAuthBusy) return;
    if (_collection == _Collection.trash && _trashUnlocked) return;
    _trashAuthBusy = true;
    try {
      final ok = await BiometricGate.confirm(reason: 'Unlock Recently deleted');
      if (!mounted || !ok) return;
      _trashUnlocked = true;
      _enterCollection(_Collection.trash);
    } finally {
      _trashAuthBusy = false;
    }
  }

  void _lockTrashSession() {
    if (_trashAuthBusy || _awaitingMediaWrite || !_trashLockArmed) return;
    if (!_trashUnlocked && _collection != _Collection.trash) return;
    _trashUnlocked = false;
    _trashLockArmed = false;
    if (!mounted || _collection != _Collection.trash) return;
    _enterCollection(_Collection.albums);
  }

  Future<void> _jumpToTop() async {
    if (_jumpingTop || !mounted) return;
    if (!_scroll.hasClients || !shouldJumpToTop(_scroll.offset)) return;
    _jumpingTop = true;
    HapticFeedback.selectionClick();
    try {
      await _gridFade.animateTo(
        0,
        duration: kJumpTopFade,
        curve: Curves.easeOutCubic,
      );
      if (!mounted) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _revealHeader();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _gridFade.animateTo(
        1,
        duration: kJumpTopFade,
        curve: Curves.easeOutCubic,
      );
    } finally {
      _jumpingTop = false;
    }
  }

  void _revealHeader() {
    if (_headerVis.status != AnimationStatus.forward && _headerVis.value < 1) {
      _headerVis.forward();
    }
  }

  void _concealHeader() {
    if (_selecting) return;
    if (_headerVis.status != AnimationStatus.reverse && _headerVis.value > 0) {
      _headerVis.reverse();
    }
  }

  void _syncStatusIcons() {
    final next = !_selecting && _headerVis.value < 0.62;
    if (next == _lightStatusIcons) return;
    setState(() => _lightStatusIcons = next);
  }

  bool _onHeaderScroll(ScrollNotification notification) {
    if (_jumpingTop) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (_selecting) {
      _revealHeader();
      return false;
    }
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (notification.metrics.pixels <= 16) {
        _revealHeader();
      } else if (delta > 2) {
        _concealHeader();
      } else if (delta < -2) {
        _revealHeader();
      }
    } else if (notification is ScrollEndNotification &&
        notification.metrics.pixels <= 16) {
      _revealHeader();
    }
    return false;
  }

  void _exitSelection() {
    if (!_selecting && _selected.isEmpty) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    _revealHeader();
    _syncAirGrabSelect();
  }

  void _syncAirGrabSelect() {
    if (_selecting && _picked.isNotEmpty) {
      unawaited(AirGrabSession.instance.armSender('select', _picked));
    } else {
      unawaited(AirGrabSession.instance.disarmSender('select'));
    }
  }

  void _onHomeBack() {
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      // If Vault was opened the old way (`_collection == vault`), popping the
      // route alone left Recents under a "Vault" title — restore home chrome.
      if (mounted && _collection == _Collection.vault) {
        _enterCollection(_Collection.recents);
      }
      return;
    }
    if (_peek != null) {
      setState(() => _peek = null);
      return;
    }
    if (_openedAlbum != null) {
      _closeAlbum();
      return;
    }
    if (_collection == _Collection.vault) {
      _enterCollection(_Collection.recents);
      return;
    }
    if (_collection == _Collection.trash) {
      _enterCollection(_Collection.albums);
      return;
    }
    if (_selecting || _selected.isNotEmpty) {
      _exitSelection();
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Future.microtask(_onHomeBack);
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: _lightStatusIcons
            ? _immersiveStatusBar
            : AmlTheme.lightStatusBarOverlay,
        child: Scaffold(
          backgroundColor: AmlTheme.isDark(context)
              ? AmlTheme.darkBg
              : kSettingsPageBackground,
          extendBody: true,
          body: Stack(
            clipBehavior: Clip.none,
            children: [
              const Positioned.fill(child: SettingsAmbientBackground()),
              Positioned.fill(
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onHeaderScroll,
                  child: FadeTransition(
                    opacity: _gridFade,
                    child: RepaintBoundary(child: _libraryBody(visible)),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: _ProtectedFrost.heightFor(context),
                child: _ProtectedFrost(animation: _headerVis),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AnimatedBuilder(
                  animation: _headerVis,
                  builder: (context, child) {
                    final t = Curves.easeOutCubic.transform(_headerVis.value);
                    if (t < 0.02) return const SizedBox.shrink();
                    return IgnorePointer(
                      ignoring: t < 0.05,
                      child: Transform.translate(
                        offset: Offset(0, -36 * (1 - t)),
                        child: child,
                      ),
                    );
                  },
                  child: _HeaderPlate(
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 14, 12),
                        child: Row(
                          children: [
                            if (_openedAlbum != null ||
                                _collection == _Collection.trash) ...[
                              _HeaderButton(
                                tooltip: 'Albums',
                                icon: Icons.arrow_back_rounded,
                                accent: AmlTheme.mint,
                                onTap: _collection == _Collection.trash
                                    ? () => _enterCollection(_Collection.albums)
                                    : _closeAlbum,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: GestureDetector(
                                onTap: _jumpToTop,
                                behavior: HitTestBehavior.opaque,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _selecting
                                          ? 'Select'
                                          : (_openedAlbum?.name ??
                                                _label(_collection)),
                                      style: TextStyle(
                                        fontSize: 34,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.8,
                                        color: Color.lerp(ink, muted, 0.42),
                                        height: 1.0,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      _heroSubtitle,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _HeaderButton(
                              tooltip: _selecting ? 'Done' : 'Select',
                              icon: _selecting
                                  ? Icons.close_rounded
                                  : Icons.check_circle_outline_rounded,
                              accent: AmlTheme.sky,
                              onTap: () {
                                if (_selecting) {
                                  _exitSelection();
                                  return;
                                }
                                setState(() => _selecting = true);
                                _revealHeader();
                                _syncAirGrabSelect();
                              },
                            ),
                            const SizedBox(width: 2),
                            _HeaderButton(
                              tooltip: 'Settings',
                              icon: Icons.settings_rounded,
                              accent: AmlTheme.violet,
                              onTap: _openSettings,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_peek == null && _showFilterPill)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: _filterPillBottom(context),
                  child: AnimatedBuilder(
                    animation: _headerVis,
                    builder: (context, child) {
                      final t = Curves.easeOutCubic.transform(_headerVis.value);
                      final slide =
                          (56 + MediaQuery.paddingOf(context).bottom) * (1 - t);
                      return IgnorePointer(
                        ignoring: t < 0.05,
                        child: Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, slide),
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Center(
                        child: FilterFlyPill(
                          filter: _filter,
                          onChanged: (value) {
                            GalleryPrefs.setFilter(value);
                            setState(() => _filter = value);
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              if (_peek != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.58),
                      child: PeekCard(item: _peek!, scrubDx: _peekScrub),
                    ),
                  ),
                ),
              if (_dropOpen)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: _selecting && _selected.isNotEmpty
                      ? MediaQuery.paddingOf(context).bottom +
                            kSelectionBarExtent +
                            8
                      : MediaQuery.paddingOf(context).bottom + 20,
                  child: Material(
                    color: const Color(0xFFFFE8EC),
                    elevation: 4,
                    shadowColor: AmlTheme.pink.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Text(
                        GalleryPrefs.hasDropDisplayName
                            ? 'One Drop is open as ${GalleryPrefs.dropDisplayName} — anyone nearby can send'
                            : 'One Drop is open — anyone nearby can send into this gallery',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color.lerp(AmlTheme.pink, AmlTheme.ink, 0.45),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              if (_selecting && _selected.isNotEmpty)
                Positioned(
                  left:
                      MediaQuery.paddingOf(context).left +
                      kBottomChromeSideInset,
                  right: kBottomChromeSideInset,
                  bottom: MediaQuery.paddingOf(context).bottom + 12,
                  child: SelectionDock(
                    items: _picked,
                    messageMe: _messageMe,
                    onShare: _share,
                    onDrop: _dropSend,
                    onMessageMe: _shareMessageMe,
                    onAlbum: _addToAlbum,
                    onVault: _vault,
                    onDelete: _collection == _Collection.trash
                        ? _deleteForever
                        : _trash,
                    onRestore: _collection == _Collection.trash
                        ? _restoreTrash
                        : null,
                    onFavorite: _collection == _Collection.trash
                        ? null
                        : _toggleLoved,
                    trashMode: _collection == _Collection.trash,
                    onInfo: _showInfo,
                    onEdit: _picked.length == 1 && _picked.first.isImage
                        ? _editPicked
                        : null,
                  ),
                ),
              const Positioned.fill(child: AirGrabOverlay()),
            ],
          ),
        ),
      ),
    );
  }

  bool get _showFilterPill =>
      _openedAlbum != null ||
      (_collection != _Collection.albums && _collection != _Collection.folders);

  double _filterPillBottom(BuildContext context) {
    final safe = MediaQuery.paddingOf(context).bottom;
    var bottom = safe + 14;
    if (_selecting && _selected.isNotEmpty) bottom += kSelectionBarExtent;
    if (_dropOpen) bottom += 56;
    return bottom;
  }

  double _gridBottomInset(BuildContext context) {
    return galleryGridBottomInset(
      safeBottom: MediaQuery.paddingOf(context).bottom,
      filterPill: _showFilterPill,
      selectionBar: _selecting && _selected.isNotEmpty,
      dropBanner: _dropOpen,
    );
  }

  double _titleOverlayHeight(BuildContext context) {
    // Safe area + 8px pad + collection title + subtitle.
    return MediaQuery.paddingOf(context).top + 8 + 34 + 6 + 16 + 12;
  }

  /// Bird sits under the floating title plate (padding is already in the indicator).
  double _birdRefreshEdgeOffset(BuildContext context) {
    return _titleOverlayHeight(context) - MediaQuery.paddingOf(context).top;
  }

  double _timelineTopInset(BuildContext context) {
    // Keep year/date chips off Select, Settings, and the collection row.
    return _titleOverlayHeight(context) + _kCollectionRailHeight + 8;
  }

  List<Widget> _chromeSlivers() {
    return [
      SliverToBoxAdapter(child: SizedBox(height: _titleOverlayHeight(context))),
      SliverToBoxAdapter(child: _collectionRail()),
    ];
  }

  Widget _collectionRail() {
    return SizedBox(
      height: _kCollectionRailHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          for (final entry in _Collection.values)
            if (entry != _Collection.trash)
              _RailChip(
                label: _label(entry),
                icon: _icon(entry),
                accent: _accent(entry),
                selected: _collection == entry,
                onTap: () => _selectCollection(entry),
              ),
        ],
      ),
    );
  }

  Widget _libraryBody(List<GalleryItem> visible) {
    if (_loading) {
      return Stack(
        children: [
          CustomScrollView(controller: _scroll, slivers: _chromeSlivers()),
          const Positioned.fill(
            child: IgnorePointer(child: GatheringMediaMark()),
          ),
        ],
      );
    }
    if (_collection == _Collection.albums && _openedAlbum == null) {
      return _albumsBody();
    }
    if (_collection == _Collection.trash && visible.isEmpty) {
      return _emptyTrashBody();
    }
    if (_collection == _Collection.folders) return _foldersBody();
    if (_openedAlbum != null && visible.isEmpty) return _emptyAlbumBody();
    return GestureDetector(
      onScaleStart: (_) => _pinchBase = _columns.toDouble(),
      onScaleUpdate: (details) {
        if (details.pointerCount < 2) return;
        final next = GalleryPrefs.columnsForPinch(_pinchBase, details.scale);
        if (next != _columns) {
          HapticFeedback.selectionClick();
          setState(() => _columns = next);
          GalleryPrefs.setColumns(next);
        }
      },
      child: BirdRefreshIndicator(
        onRefresh: _reload,
        edgeOffset: _birdRefreshEdgeOffset(context),
        child: LibraryGrid(
          items: visible,
          columns: _columns,
          selectionMode: _selecting,
          selectedIds: _selected,
          controller: _scroll,
          leadingSlivers: _chromeSlivers(),
          timelineTopInset: _timelineTopInset(context),
          bottomInset: _gridBottomInset(context),
          onOpen: _open,
          onToggle: (item) {
            setState(() {
              if (!_selected.add(item.id)) {
                _selected.remove(item.id);
              }
            });
            _syncAirGrabSelect();
          },
          onReplaceSelection: (ids) {
            if (setEquals(ids, _selected)) return;
            setState(() {
              _selected
                ..clear()
                ..addAll(ids);
            });
            _syncAirGrabSelect();
          },
          onPeek: (item) {
            _peekScrub.value = 0;
            setState(() => _peek = item);
          },
          onPeekScrub: (dx) => _peekScrub.value = dx,
          onEndPeek: () {
            _peekScrub.value = 0;
            setState(() => _peek = null);
          },
        ),
      ),
    );
  }

  Future<void> _showInfo() async {
    final picked = _picked;
    if (picked.isEmpty) return;
    if (picked.length == 1) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => InfoScreen(item: picked.first)),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => SelectionInfoSheet(items: picked),
    );
  }

  Future<void> _editPicked() async {
    final first = _picked.firstOrNull;
    if (first == null || first.isVideo) return;
    final file = await first.resolveFile();
    if (file == null || !mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ImageEditorScreen(path: file.path),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Saved to Recents')));
      await _reload();
    }
  }

  Widget _albumsBody() {
    return BirdRefreshIndicator(
      onRefresh: _reload,
      edgeOffset: _birdRefreshEdgeOffset(context),
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          ..._chromeSlivers(),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            sliver: SliverToBoxAdapter(
              child: SettingsSurface(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: SettingsNavTile(
                  icon: Icons.add_rounded,
                  title: 'New album',
                  subtitle: 'Group photos you want to keep together',
                  onTap: () => _createAlbum(),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, _gridBottomInset(context)),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.78,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                if (isRecentlyDeletedAlbumIndex(index, _albums.length)) {
                  return _CoverTile(
                    cover: _trashCover,
                    icon: Icons.delete_rounded,
                    title: 'Recently deleted',
                    subtitle: _trashCount == 0
                        ? 'Empty'
                        : (_trashCount == 1
                              ? '1 item · 30 days'
                              : '$_trashCount items · 30 days'),
                    accent: const Color(0xFFDC143C),
                    trashLook: true,
                    onTap: _openTrash,
                  );
                }
                final album = _albums[index];
                final cover = _items.firstWhereOrNull(
                  (item) =>
                      item.id == (album.coverId ?? album.memberIds.firstOrNull),
                );
                return _CoverTile(
                  cover: cover,
                  icon: Icons.photo_album_rounded,
                  title: album.name,
                  subtitle: album.memberIds.length == 1
                      ? '1 item'
                      : '${album.memberIds.length} items',
                  accent: AmlTheme.violet,
                  onTap: () => _openAlbum(album),
                  onLongPress: () => _albumActions(album),
                );
              }, childCount: albumsGridTileCount(_albums.length)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyTrashBody() {
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        ..._chromeSlivers(),
        const SliverFillRemaining(
          hasScrollBody: false,
          child: _EmptyHint(
            icon: Icons.delete_outline_rounded,
            title: 'Recently deleted is empty',
            body:
                'Items you delete in Gallery or the phone gallery stay here for 30 days.',
          ),
        ),
      ],
    );
  }

  Widget _emptyAlbumBody() {
    final album = _openedAlbum!;
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        ..._chromeSlivers(),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            children: [
              const _EmptyHint(
                icon: Icons.photo_album_rounded,
                title: 'Empty album',
                body: 'Add photos from Recents, or delete this album.',
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: SettingsSurface(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      SettingsNavTile(
                        icon: Icons.drive_file_rename_outline_rounded,
                        title: 'Rename album',
                        subtitle: album.name,
                        onTap: () => _renameAlbum(album),
                      ),
                      SettingsNavTile(
                        icon: Icons.delete_rounded,
                        title: 'Delete album',
                        subtitle: 'Photos stay in Recents',
                        onTap: () => _confirmDeleteAlbum(album),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _foldersBody() {
    if (_folders.isEmpty) {
      return CustomScrollView(
        controller: _scroll,
        slivers: [
          ..._chromeSlivers(),
          const SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyHint(
              icon: Icons.folder_rounded,
              title: 'No folders',
              body: 'Folders from Camera and Downloads will show up here.',
            ),
          ),
        ],
      );
    }
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        ..._chromeSlivers(),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, _gridBottomInset(context)),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.78,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final folder = _folders[index];
              return _CoverTile(
                cover: folder.cover,
                icon: Icons.folder_rounded,
                title: folder.name,
                subtitle: folder.count == 1
                    ? '1 item'
                    : '${folder.count} items',
                accent: AmlTheme.amber,
                onTap: () async {
                  final gen = ++_reloadGen;
                  setState(() {
                    _collection = _Collection.recents;
                    _loading = true;
                  });
                  final items = await LibraryService.loadFolder(
                    folder.id,
                    onPage: (soFar) {
                      if (!mounted || gen != _reloadGen) return;
                      setState(() {
                        _items = soFar;
                        _loading = false;
                      });
                    },
                  );
                  if (!mounted || gen != _reloadGen) return;
                  setState(() {
                    _items = items;
                    _loading = false;
                  });
                },
              );
            }, childCount: _folders.length),
          ),
        ),
      ],
    );
  }

  String _label(_Collection collection) {
    return switch (collection) {
      _Collection.recents => 'Recents',
      _Collection.favorites => 'Loved',
      _Collection.albums => 'Albums',
      _Collection.folders => 'Folders',
      _Collection.vault => 'Vault',
      _Collection.trash => 'Recently deleted',
    };
  }

  IconData _icon(_Collection collection) {
    return switch (collection) {
      _Collection.recents => Icons.auto_awesome_mosaic_rounded,
      _Collection.favorites => Icons.favorite_rounded,
      _Collection.albums => Icons.photo_album_rounded,
      _Collection.folders => Icons.folder_rounded,
      _Collection.vault => Icons.lock_rounded,
      _Collection.trash => Icons.delete_outline_rounded,
    };
  }

  Color _accent(_Collection collection) {
    return switch (collection) {
      _Collection.recents => AmlTheme.sky,
      _Collection.favorites => AmlTheme.pink,
      _Collection.albums => AmlTheme.violet,
      _Collection.folders => AmlTheme.amber,
      _Collection.vault => AmlTheme.mint,
      _Collection.trash => const Color(0xFFE57373),
    };
  }
}

class _HeaderPlate extends StatelessWidget {
  const _HeaderPlate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final bg = AmlTheme.isDark(context)
        ? AmlTheme.darkBg
        : kSettingsPageBackground;
    return ColoredBox(
      color: bg,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: size.width,
                maxWidth: size.width,
                minHeight: size.height,
                maxHeight: size.height,
                child: const SettingsAmbientBackground(),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _ProtectedFrost extends StatelessWidget {
  const _ProtectedFrost({required this.animation});

  final Animation<double> animation;

  static const _sigma = 18.0;
  static const _bands = 7;
  static const _tailBelowClock = 20.0;

  static double heightFor(BuildContext context) =>
      MediaQuery.paddingOf(context).top + _tailBelowClock;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final frost = 1 - Curves.easeOutCubic.transform(animation.value);
        if (frost < 0.02) return const SizedBox.shrink();
        return IgnorePointer(
          child: Opacity(opacity: frost, child: child),
        );
      },
      child: const RepaintBoundary(child: _StatusFrostFade()),
    );
  }
}

/// Blur must fade with stacked clips — ShaderMask on [BackdropFilter]
/// punches the frost out on Android.
class _StatusFrostFade extends StatelessWidget {
  const _StatusFrostFade();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        if (height <= 0) return const SizedBox.shrink();
        const n = _ProtectedFrost._bands;
        final bandH = height / n;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < n; i++)
              if (1 - i / (n - 1) >= 0.04)
                Positioned(
                  top: bandH * i,
                  left: 0,
                  right: 0,
                  height: bandH + 1,
                  child: Opacity(
                    opacity: 1 - i / (n - 1),
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: _ProtectedFrost._sigma,
                          sigmaY: _ProtectedFrost._sigma,
                        ),
                        child: const ColoredBox(
                          color: Color(0x01000000),
                          child: SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x52000000),
                      Color(0x1F000000),
                      Color(0x00000000),
                    ],
                    stops: [0.0, 0.5, 1.0],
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

const _kCollectionRailHeight = 48.0;
const _kChromeIconSize = 24.0;

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.onTap,
    required this.tooltip,
    required this.accent,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              icon,
              size: _kChromeIconSize,
              color: galleryChromeIconColor(context, accent, selected: true),
            ),
          ),
        ),
      ),
    );
  }
}

class _RailChip extends StatelessWidget {
  const _RailChip({
    required this.label,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = galleryChromeIconColor(context, accent, selected: selected);
    return Tooltip(
      message: label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, size: _kChromeIconSize, color: color),
          ),
        ),
      ),
    );
  }
}

class _CoverTile extends StatelessWidget {
  const _CoverTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
    this.onLongPress,
    this.cover,
    this.trailing,
    this.trashLook = false,
  });

  static const _crimson = Color(0xFFDC143C);

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final GalleryItem? cover;
  final Widget? trailing;
  final bool trashLook;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AmlTheme.panelOf(context),
      elevation: 3,
      shadowColor: accent.withValues(alpha: 0.22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: trashLook ? _crimson : AmlTheme.strokeOf(context),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (cover != null)
              trashLook
                  ? RepaintBoundary(
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: 12,
                          sigmaY: 12,
                          tileMode: TileMode.clamp,
                        ),
                        child: MediaThumb(
                          item: cover!,
                          decodeWidth: 360,
                          hero: true,
                          vignette: true,
                          showVideoBadge: false,
                          radius: 24,
                        ),
                      ),
                    )
                  : MediaThumb(
                      item: cover!,
                      decodeWidth: 360,
                      hero: true,
                      vignette: true,
                      showVideoBadge: false,
                      radius: 24,
                    )
            else
              ColoredBox(
                color: Color.lerp(accent, Colors.white, 0.82)!,
                child: trashLook
                    ? null
                    : Center(child: settingsPastelIcon(icon, title)),
              ),
            if (trashLook)
              Center(
                child: Icon(
                  Icons.delete_rounded,
                  size: 52,
                  color: cover == null ? _crimson : Colors.white,
                  shadows: cover == null
                      ? null
                      : const [
                          Shadow(color: Color(0x88000000), blurRadius: 10),
                        ],
                ),
              ),
            Positioned(
              left: 12,
              right: 8,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      letterSpacing: -0.2,
                      color: cover == null
                          ? AmlTheme.inkOf(context)
                          : Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cover == null
                          ? AmlTheme.mutedOf(context)
                          : const Color(0xE6FFFFFF),
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null)
              Positioned(top: 4, right: 4, child: trailing!),
          ],
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 48, 28, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          settingsPastelIcon(icon, title),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 18,
              color: AmlTheme.inkOf(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: AmlTheme.mutedOf(context),
            ),
          ),
        ],
      ),
    );
  }
}
