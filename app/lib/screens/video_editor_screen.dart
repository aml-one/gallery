import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:aml_ui/aml_ui.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:pro_video_editor/pro_video_editor.dart' as pve;
import 'package:video_player/video_player.dart';

class VideoEditorScreen extends StatefulWidget {
  const VideoEditorScreen({super.key, required this.path});

  final String path;

  @override
  State<VideoEditorScreen> createState() => _VideoEditorScreenState();
}

class _VideoEditorScreenState extends State<VideoEditorScreen> {
  final _taskId = DateTime.now().microsecondsSinceEpoch.toString();
  late final pve.EditorVideo _video = pve.EditorVideo.file(widget.path);
  VideoPlayerController? _player;
  ProVideoController? _pro;
  bool _rendering = false;

  @override
  void initState() {
    super.initState();
    unawaited(_boot());
  }

  @override
  void dispose() {
    if (_rendering) {
      unawaited(pve.ProVideoEditor.instance.cancel(_taskId));
    }
    _player?.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final meta = await pve.ProVideoEditor.instance.getMetadata(_video);
    final player = VideoPlayerController.file(File(widget.path));
    await player.initialize();
    if (!mounted) {
      await player.dispose();
      return;
    }
    _player = player;
    _pro = ProVideoController(
      videoPlayer: VideoPlayer(player),
      initialResolution: meta.resolution,
      videoDuration: meta.duration,
      fileSize: meta.fileSize,
    );
    player.addListener(() {
      _pro?.setPlayTime(player.value.position);
    });
    setState(() {});
  }

  Future<void> _export(CompleteParameters parameters) async {
    unawaited(_player?.pause());
    _rendering = true;
    final directory = await getTemporaryDirectory();
    final output = '${directory.path}/gallery_edit_${DateTime.now().millisecondsSinceEpoch}.mp4';
    try {
      await pve.ProVideoEditor.instance.renderVideoToFile(
        output,
        pve.VideoRenderData(
          id: _taskId,
          videoSegments: [pve.VideoSegment(video: _video)],
          outputFormat: pve.VideoOutputFormat.mp4,
          enableAudio: _pro?.isAudioEnabled ?? true,
          imageLayers: parameters.layers.isNotEmpty
              ? [pve.ImageLayer(image: pve.EditorLayerImage.memory(parameters.image))]
              : null,
          blur: parameters.blur,
          colorFilters: parameters.colorFilters
              .map((matrix) => pve.ColorFilter(matrix: matrix))
              .toList(),
          startTime: parameters.startTime,
          endTime: parameters.endTime,
        ),
      );
      if (!mounted) return;
      Navigator.pop(context, output);
    } finally {
      _rendering = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pro = _pro;
    if (pro == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: BirdLoader(size: 72)),
      );
    }
    return ProImageEditor.video(
      pro,
      callbacks: ProImageEditorCallbacks(
        onCompleteWithParameters: _export,
        videoEditorCallbacks: VideoEditorCallbacks(
          onPause: () => _player?.pause() ?? Future.value(),
          onPlay: () => _player?.play() ?? Future.value(),
          onMuteToggle: (muted) {
            _player?.setVolume(muted ? 0 : 1);
          },
        ),
      ),
      configs: const ProImageEditorConfigs(
        imageGeneration: ImageGenerationConfigs(
          captureImageByteFormat: ImageByteFormat.rawStraightRgba,
        ),
        mainEditor: MainEditorConfigs(
          tools: [
            SubEditorMode.paint,
            SubEditorMode.text,
            SubEditorMode.cropRotate,
            SubEditorMode.filter,
            SubEditorMode.tune,
          ],
        ),
      ),
    );
  }
}
