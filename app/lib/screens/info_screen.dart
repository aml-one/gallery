import 'dart:async';

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/media_item.dart';
import '../models/selection_report.dart';
import '../services/exif_service.dart';
import '../services/thumb_cache.dart';
import '../widgets/media_thumb.dart';

class InfoScreen extends StatefulWidget {
  const InfoScreen({super.key, required this.item});

  final GalleryItem item;

  @override
  State<InfoScreen> createState() => _InfoScreenState();
}

class _InfoScreenState extends State<InfoScreen> {
  late final Future<ExifInfo> _future;
  bool _mapAllowed = false;

  @override
  void initState() {
    super.initState();
    _future = ExifService.read(widget.item);
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (mounted) setState(() => _mapAllowed = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPageScaffold(
      title: 'Info',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 40),
        children: [
          _HeroCard(item: widget.item),
          const SizedBox(height: 16),
          FutureBuilder<ExifInfo>(
            future: _future,
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(child: BirdLoader(size: 56)),
                );
              }
              return _InfoBody(info: snapshot.data!, mapAllowed: _mapAllowed);
            },
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.item});

  final GalleryItem item;

  @override
  Widget build(BuildContext context) {
    return SettingsSurface(
      padding: const EdgeInsets.all(8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              MediaThumb(
                item: item,
                decodeWidth: ThumbCache.gridWidth,
                hero: true,
                vignette: true,
                showVideoBadge: false,
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        shadows: [
                          Shadow(color: Color(0x88000000), blurRadius: 8),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.isVideo ? 'Video' : 'Photo',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        shadows: [
                          Shadow(color: Color(0x88000000), blurRadius: 8),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoBody extends StatelessWidget {
  const _InfoBody({required this.info, required this.mapAllowed});

  final ExifInfo info;
  final bool mapAllowed;

  @override
  Widget build(BuildContext context) {
    final specs = <_Spec>[
      if (info.megapixels != null)
        _Spec(
          icon: Icons.grid_on_rounded,
          label: 'Resolution',
          value: info.megapixels!,
          pastel: 'mp',
        ),
      if (info.fileSize != null)
        _Spec(
          icon: Icons.sd_storage_rounded,
          label: 'File',
          value: info.fileSize!,
          pastel: 'size',
        ),
      if (info.aperture != null)
        _Spec(
          icon: Icons.camera_rounded,
          label: 'Aperture',
          value: info.aperture!,
          pastel: 'aperture',
        ),
      if (info.exposure != null)
        _Spec(
          icon: Icons.shutter_speed_rounded,
          label: 'Shutter',
          value: info.exposure!,
          pastel: 'shutter',
        ),
      if (info.iso != null)
        _Spec(
          icon: Icons.iso_rounded,
          label: 'ISO',
          value: info.iso!,
          pastel: 'iso',
        ),
      if (info.duration != null)
        _Spec(
          icon: Icons.timer_rounded,
          label: 'Length',
          value: info.duration!,
          pastel: 'duration',
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (specs.isNotEmpty) ...[
          _SpecGrid(specs: specs.take(4).toList()),
          const SizedBox(height: 8),
        ],
        _SectionLabel('File'),
        SettingsCard(
          children: [
            SettingsNavTile(
              icon: Icons.badge_rounded,
              title: 'Name',
              subtitle: info.name,
            ),
            if (info.dimensions != null)
              SettingsNavTile(
                icon: Icons.crop_free_rounded,
                title: 'Dimensions',
                subtitle: info.megapixels == null
                    ? info.dimensions
                    : '${info.dimensions} · ${info.megapixels}',
              ),
            SettingsNavTile(
              icon: Icons.schedule_rounded,
              title: 'Taken',
              subtitle: info.taken,
            ),
          ],
        ),
        if (info.hasCapture) ...[
          _SectionLabel('Capture'),
          SettingsCard(
            children: [
              if (info.camera != null)
                SettingsNavTile(
                  icon: Icons.photo_camera_rounded,
                  title: 'Camera',
                  subtitle: info.camera,
                ),
              if (info.lens != null)
                SettingsNavTile(
                  icon: Icons.camera_outdoor_rounded,
                  title: 'Lens',
                  subtitle: info.lens,
                ),
              if (info.focalLength != null)
                SettingsNavTile(
                  icon: Icons.center_focus_strong_rounded,
                  title: 'Focal length',
                  subtitle: info.focalLength,
                ),
              if (info.aperture != null)
                SettingsNavTile(
                  icon: Icons.camera_rounded,
                  title: 'Aperture',
                  subtitle: info.aperture,
                ),
              if (info.exposure != null)
                SettingsNavTile(
                  icon: Icons.shutter_speed_rounded,
                  title: 'Shutter',
                  subtitle: info.exposure,
                ),
              if (info.iso != null)
                SettingsNavTile(
                  icon: Icons.iso_rounded,
                  title: 'ISO',
                  subtitle: info.iso,
                ),
            ],
          ),
        ],
        if (info.hasGps) ...[
          _SectionLabel('Place'),
          SettingsCard(
            children: [
              SettingsNavTile(
                icon: Icons.place_rounded,
                title: 'Location',
                subtitle: info.location,
              ),
              if (mapAllowed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: RepaintBoundary(
                      child: SizedBox(
                        height: 200,
                        child: FlutterMap(
                          options: MapOptions(
                            initialCenter:
                                LatLng(info.latitude!, info.longitude!),
                            initialZoom: 14,
                            interactionOptions: const InteractionOptions(
                              flags: InteractiveFlag.pinchZoom |
                                  InteractiveFlag.drag,
                            ),
                          ),
                          children: [
                            TileLayer(
                              urlTemplate:
                                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                              userAgentPackageName: 'one.aml.gallery',
                            ),
                            MarkerLayer(
                              markers: [
                                Marker(
                                  point: LatLng(
                                    info.latitude!,
                                    info.longitude!,
                                  ),
                                  width: 36,
                                  height: 36,
                                  child: const Icon(
                                    Icons.place_rounded,
                                    color: AmlTheme.sky,
                                    size: 36,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Spec {
  const _Spec({
    required this.icon,
    required this.label,
    required this.value,
    required this.pastel,
  });

  final IconData icon;
  final String label;
  final String value;
  final String pastel;
}

class _SpecGrid extends StatelessWidget {
  const _SpecGrid({required this.specs});

  final List<_Spec> specs;

  @override
  Widget build(BuildContext context) {
    final rows = <List<_Spec>>[];
    for (var i = 0; i < specs.length; i += 2) {
      rows.add(specs.sublist(i, i + 2 > specs.length ? specs.length : i + 2));
    }
    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 10),
          Row(
            children: [
              for (var c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 10),
                Expanded(child: _SpecTile(spec: rows[r][c])),
              ],
              if (rows[r].length == 1) const Spacer(),
            ],
          ),
        ],
      ],
    );
  }
}

class _SpecTile extends StatelessWidget {
  const _SpecTile({required this.spec});

  final _Spec spec;

  @override
  Widget build(BuildContext context) {
    return SettingsSurface(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          settingsPastelIcon(spec.icon, spec.pastel),
          const SizedBox(height: 12),
          Text(
            spec.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: AmlTheme.inkOf(context),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            spec.label,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: AmlTheme.mutedOf(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 13,
          letterSpacing: 0.2,
          color: AmlTheme.mutedOf(context),
        ),
      ),
    );
  }
}

class SelectionInfoSheet extends StatefulWidget {
  const SelectionInfoSheet({super.key, required this.items});

  final List<GalleryItem> items;

  @override
  State<SelectionInfoSheet> createState() => _SelectionInfoSheetState();
}

class _SelectionInfoSheetState extends State<SelectionInfoSheet> {
  late final Future<SelectionReport> _future;

  @override
  void initState() {
    super.initState();
    _future = SelectionReport.measure(widget.items);
  }

  @override
  Widget build(BuildContext context) {
    final ink = AmlTheme.inkOf(context);
    final muted = AmlTheme.mutedOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: SettingsSurface(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: FutureBuilder<SelectionReport>(
          future: _future,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: BirdLoader(size: 48)),
              );
            }
            final report = snapshot.data!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  report.headline,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                    letterSpacing: -0.4,
                    color: ink,
                  ),
                ),
                if (report.mix.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    report.mix,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: AmlTheme.pastels[4],
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AmlTheme.sky.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        settingsPastelIcon(Icons.sd_storage_rounded, 'Size'),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Total size',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  color: muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                SelectionReport.formatBytes(report.bytes),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  letterSpacing: -0.3,
                                  color: ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
