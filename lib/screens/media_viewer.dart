import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:photo_view/photo_view.dart';
import 'package:video_player/video_player.dart';

class MediaViewer extends StatefulWidget {
  /// `source` can be a network URL (http/https) or a local file path.
  final String source;
  final String? heroTag;

  const MediaViewer({super.key, required this.source, this.heroTag});

  @override
  State<MediaViewer> createState() => _MediaViewerState();
}

class _MediaViewerState extends State<MediaViewer> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  bool _isVideo = false;
  bool _initializing = true;
  String _ext = '';

  @override
  void initState() {
    super.initState();
    _detectAndInit();
  }

  void _detectAndInit() async {
    final src = widget.source;
    final uriExt = _extractExtension(src).toLowerCase();
    _ext = uriExt;
    _isVideo = _isVideoExtension(uriExt);

    if (_isVideo) {
      try {
        if (src.startsWith('http')) {
          _videoController = VideoPlayerController.network(widget.source);
        } else {
          _videoController = VideoPlayerController.file(File(widget.source));
        }
        await _videoController!.initialize();
        _videoController!.setLooping(false);
        _chewieController = ChewieController(
          videoPlayerController: _videoController!,
          autoPlay: true,
          looping: false,
        );
      } catch (e, st) {
        debugPrint('Video init error: $e');
        debugPrint(st.toString());
        if (mounted) {
          setState(() {
            _initializing = false;
            _isVideo = false; // fallback to show error text
            _ext = '';
          });
        }
        return;
      }
    }

    if (mounted) {
      setState(() {
        _initializing = false;
      });
    }
  }

  String _extractExtension(String s) {
    try {
      final uri = Uri.parse(s);
      final path = uri.path; // will not include query
      final idx = path.lastIndexOf('.');
      if (idx == -1) return '';
      return path.substring(idx + 1);
    } catch (e) {
      final idx = s.lastIndexOf('.');
      if (idx == -1) return '';
      return s.substring(idx + 1);
    }
  }

  bool _isVideoExtension(String ext) {
    const videoExts = ['mp4', 'mkv', 'webm', 'mov', 'avi', 'flv'];
    return videoExts.contains(ext);
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, elevation: 0),
      body: Center(
        child: _initializing
            ? const CircularProgressIndicator()
            : _isVideo
            ? _buildVideoPlayer()
            : _buildImageViewer(),
      ),
    );
  }

  Widget _buildVideoPlayer() {
    if (_chewieController == null || _videoController == null) {
      return const Text(
        'Unable to load video',
        style: TextStyle(color: Colors.white),
      );
    }

    return AspectRatio(
      aspectRatio: _videoController!.value.aspectRatio,
      child: Chewie(controller: _chewieController!),
    );
  }

  Widget _buildImageViewer() {
    final src = widget.source;
    final photo = src.startsWith('http')
        ? PhotoView(
            imageProvider: CachedNetworkImageProvider(src),
            backgroundDecoration: const BoxDecoration(color: Colors.black),
          )
        : PhotoView(
            imageProvider: FileImage(File(src)),
            backgroundDecoration: const BoxDecoration(color: Colors.black),
          );

    if (widget.heroTag != null && widget.heroTag!.isNotEmpty) {
      return Hero(tag: widget.heroTag!, child: photo);
    }
    return photo;
  }
}
