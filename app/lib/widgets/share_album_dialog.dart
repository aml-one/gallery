import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';

import '../core/device_channel.dart';
import '../core/gallery_prefs.dart';
import '../models/media_item.dart';
import '../services/album_share_service.dart';
import 'app_confirm_dialog.dart';

Future<bool> showShareAlbumDialog(
  BuildContext context, {
  required List<GalleryItem> items,
  String title = 'Album',
}) async {
  final outcome = await showDialog<_ShareAlbumOutcome>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    barrierColor: Colors.black.withValues(alpha: 0.42),
    builder: (context) => _ShareAlbumDialog(items: items, title: title),
  );
  if (!context.mounted) return false;
  if (outcome == null || outcome.cancelled) return false;
  if (outcome.error != null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${outcome.error}')));
    return false;
  }
  final result = outcome.result;
  if (result == null || result.count <= 0) return false;
  try {
    await DeviceChannel.shareTextToMessageMe(result.link.shareText);
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$error')));
    return false;
  }
}

class _ShareAlbumOutcome {
  const _ShareAlbumOutcome.cancel()
    : result = null,
      error = null,
      cancelled = true;

  const _ShareAlbumOutcome.ok(this.result) : error = null, cancelled = false;

  const _ShareAlbumOutcome.fail(this.error) : result = null, cancelled = false;

  final AlbumShareResult? result;
  final Object? error;
  final bool cancelled;
}

class _ShareAlbumDialog extends StatefulWidget {
  const _ShareAlbumDialog({required this.items, required this.title});

  final List<GalleryItem> items;
  final String title;

  @override
  State<_ShareAlbumDialog> createState() => _ShareAlbumDialogState();
}

class _ShareAlbumDialogState extends State<_ShareAlbumDialog> {
  late AlbumShareQuality _quality;
  final _cancel = AlbumShareCancelToken();
  AlbumShareProgress? _progress;
  bool _uploading = false;

  int get _photos => widget.items.where((item) => item.isImage).length;
  int get _videos => widget.items.where((item) => item.isVideo).length;

  @override
  void initState() {
    super.initState();
    _quality = GalleryPrefs.albumShareQuality;
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _close(_ShareAlbumOutcome outcome) async {
    if (!mounted) return;
    Navigator.of(context).pop(outcome);
  }

  void _onCancel() {
    if (_uploading) {
      _cancel.cancel();
      return;
    }
    _close(const _ShareAlbumOutcome.cancel());
  }

  Future<void> _start() async {
    if (_uploading) return;
    await GalleryPrefs.setAlbumShareQuality(_quality);
    setState(() {
      _uploading = true;
      _progress = AlbumShareProgress(
        completed: 0,
        total: widget.items.length.clamp(1, 50),
        fraction: 0,
        label: 'Preparing',
      );
    });
    try {
      final result = await AlbumShareService.upload(
        widget.items,
        title: widget.title,
        quality: _quality,
        cancel: _cancel,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress);
        },
      );
      await _close(_ShareAlbumOutcome.ok(result));
    } on AlbumShareCancelled {
      await _close(const _ShareAlbumOutcome.cancel());
    } catch (error) {
      await _close(_ShareAlbumOutcome.fail(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final fraction = progress?.fraction ?? 0;
    final muted = AmlTheme.mutedOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onCancel();
      },
      child: AppDialog(
        title: _uploading ? 'Sharing album' : 'Share album',
        message: albumShareCountLabel(_photos, _videos),
        icon: Icons.photo_album_rounded,
        accent: AmlTheme.pink,
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.48,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsChoicePicker<AlbumShareQuality>(
                  accent: AmlTheme.violet,
                  selected: _quality,
                  onSelected: _uploading
                      ? (_) {}
                      : (value) => setState(() => _quality = value),
                  choices: [
                    SettingsChoice(
                      value: AlbumShareQuality.sd,
                      label: 'SD',
                      icon: Icons.compress_rounded,
                      accent: AmlTheme.sky,
                      enabled: !_uploading,
                    ),
                    SettingsChoice(
                      value: AlbumShareQuality.hq,
                      label: 'HQ',
                      icon: Icons.high_quality_rounded,
                      accent: AmlTheme.violet,
                      enabled: !_uploading,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _quality == AlbumShareQuality.sd
                      ? 'Smaller photos, quicker send. Videos stay original.'
                      : 'Original photos and videos.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, height: 1.35, color: muted),
                ),
                if (_uploading) ...[
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: fraction <= 0 ? 0.02 : fraction,
                      minHeight: 8,
                      backgroundColor: AmlTheme.fieldOf(context),
                      color: AmlTheme.violet,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          progress?.label ?? 'Uploading',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: AmlTheme.inkOf(context),
                          ),
                        ),
                      ),
                      Text(
                        '${progress?.percent ?? 0}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: AmlTheme.violet,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          AppDialogAction(
            label: 'Cancel',
            style: AppDialogActionStyle.cancel,
            onPressed: _onCancel,
          ),
          if (!_uploading)
            AppDialogAction(
              label: 'Share',
              style: AppDialogActionStyle.primary,
              onPressed: _start,
            ),
        ],
      ),
    );
  }
}
