import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:facesdk_plugin/facedetection_interface.dart';
import 'package:facesdk_plugin/facesdk_plugin.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FaceAttendanceVerifier {
  static final FacesdkPlugin _plugin = FacesdkPlugin();
  static Future<int>? _initFuture;

  static const String _androidLicense =
      "PjnUMBHfBhtT/oa8ySF6mwinqAj2oBls4vSsDmsdrpL/xHwPLtq9Dll/4IIe2KIkXQEh81/21yQhK"
      "AUQOmCvuuNcaZX+DS/EBhinprH+Y+XBzdGz2KWKEZjeDnhoSo8ql1CDDmMiCdRleZ7PbcPv10/dkdI"
      "mwGLFerErQxL/qKIz+8CQqOryw/7RjpNgkbpufY+Nd635HN3dbG4Z+AKdpsl2hB+hl/16O1IhQiGia"
      "4V2+1q9PsFfj6HFST+CQD17kXfsXkoQzMsFwQn4BSuyiiPUdHfJ+EFYMoeF96Jhqfe1CH3af41l0wK"
      "LNqXthBE24m96v06lDFPXkxDOCZCzug==";

  static const String _iosLicense =
      "LvqLS/kUqek3yNzQYaskd7H2oQZeZ/9msTJ16au/DAz0ZcDtnJUqlY6Du5YffkGKZ2oWlCrE8JBJfb"
      "rVcPvchPnZv6ZDOSZ9R1JCg+KlmyCQ2s6Xre6nhcjoAjvKbVhY3wFpwWOeKuvsCzv6hmKf5YBUMa6I"
      "yTwcqsoCKbcVq5mJDWbWpQXwKOiFXwhmyXHBruWzI1Jd6i6cNzYRixgqLWi1sS3Kak5EiHhc91TKPd"
      "LmZkLQQwWxr2OFSS8s3MRhrooAxxRU7XVglU+cg7tpqjvMcUSfbcLE8OYCV8DDIZfbBpEp5y1YN/gg"
      "OpX04tojhkSIhX9l5MRTiZfMdovaZg==";

  static FacesdkPlugin get plugin => _plugin;

  static Future<int> ensureInitialized() async {
    _initFuture ??= _doInitialize();
    return _initFuture!;
  }

  static Future<int> _doInitialize() async {
    try {
      int state = await _plugin.setActivation(
            Platform.isAndroid ? _androidLicense : _iosLicense,
          ) ??
          -1;

      if (state == 0) {
        state = await _plugin.init() ?? -5;
      }

      if (state == 0) {
        final prefs = await SharedPreferences.getInstance();
        final livenessLevel = prefs.getInt('liveness_level') ?? 0;
        await _plugin.setParam({'check_liveness_level': livenessLevel});
      }

      return state;
    } catch (_) {
      return -5;
    }
  }

  static Future<bool> verify({
    required BuildContext context,
    required String actionLabel,
  }) async {
    final permission = await Permission.camera.request();
    if (!permission.isGranted) {
      _showSnack(context, 'Camera permission is required for $actionLabel.');
      return false;
    }

    final initCode = await ensureInitialized();
    if (initCode != 0) {
      _showSnack(context, 'Face SDK init failed (code $initCode).');
      return false;
    }

    final reference = await _buildProfileReference();
    if (reference == null) {
      _showSnack(context, 'No valid face found in profile image.');
      return false;
    }

    final prefs = await SharedPreferences.getInstance();
    final identifyThreshold =
        double.tryParse(prefs.getString('identify_threshold') ?? '0.8') ?? 0.8;
    final livenessThreshold =
        double.tryParse(prefs.getString('liveness_threshold') ?? '0.7') ?? 0.7;

    if (!context.mounted) return false;
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _FaceAttendanceVerifyPage(
          actionLabel: actionLabel,
          enrolledFace: reference.faceJpg,
          enrolledTemplates: reference.templates,
          identifyThreshold: identifyThreshold,
          livenessThreshold: livenessThreshold,
        ),
      ),
    );

    return result ?? false;
  }

  static Future<_ProfileFaceReference?> _buildProfileReference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final profileRaw = prefs.getString('profile');
      if (profileRaw == null || profileRaw.trim().isEmpty) return null;

      final normalized = profileRaw.contains(',')
          ? profileRaw.split(',').last
          : profileRaw;
      final bytes = base64Decode(normalized);

      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}profile_face_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(bytes, flush: true);

      final faces = await _plugin.extractFaces(file.path);
      if (faces is! List || faces.isEmpty) return null;

      Map<String, dynamic>? selected;
      double maxArea = -1;

      for (final item in faces) {
        final map = _asMap(item);
        if (map == null) continue;
        final x1 = _toDouble(map['x1']);
        final y1 = _toDouble(map['y1']);
        final x2 = _toDouble(map['x2']);
        final y2 = _toDouble(map['y2']);
        final area = (x2 - x1).abs() * (y2 - y1).abs();
        if (area > maxArea) {
          maxArea = area;
          selected = map;
        }
      }

      selected ??= _asMap(faces.first);
      if (selected == null) return null;

      final faceJpg = _toBytes(selected['faceJpg']);
      final templates = _toBytes(selected['templates']);
      if (faceJpg == null || templates == null) return null;

      return _ProfileFaceReference(faceJpg: faceJpg, templates: templates);
    } catch (_) {
      return null;
    }
  }

  static void _showSnack(BuildContext context, String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  static Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, val) => MapEntry('$key', val));
    }
    return null;
  }

  static Uint8List? _toBytes(dynamic value) {
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    if (value is List) {
      final list = value.whereType<int>().toList();
      if (list.isEmpty) return null;
      return Uint8List.fromList(list);
    }
    return null;
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0.0;
  }
}

class _ProfileFaceReference {
  final Uint8List faceJpg;
  final Uint8List templates;

  const _ProfileFaceReference({
    required this.faceJpg,
    required this.templates,
  });
}

class _FaceAttendanceVerifyPage extends StatefulWidget {
  final String actionLabel;
  final Uint8List enrolledFace;
  final Uint8List enrolledTemplates;
  final double identifyThreshold;
  final double livenessThreshold;

  const _FaceAttendanceVerifyPage({
    required this.actionLabel,
    required this.enrolledFace,
    required this.enrolledTemplates,
    required this.identifyThreshold,
    required this.livenessThreshold,
  });

  @override
  State<_FaceAttendanceVerifyPage> createState() =>
      _FaceAttendanceVerifyPageState();
}

class _FaceAttendanceVerifyPageState extends State<_FaceAttendanceVerifyPage>
    implements FaceDetectionInterface {
  FaceDetectionViewController? _controller;
  dynamic _faces;
  bool _processing = false;
  bool _verified = false;
  double _similarity = 0;
  double _liveness = 0;
  String _status = 'Align your face inside the frame';

  @override
  void dispose() {
    _controller?.stopCamera();
    super.dispose();
  }

  @override
  void onFaceDetected(faces) async {
    if (_verified || _processing) return;
    _processing = true;
    try {
      if (!mounted) return;
      setState(() => _faces = faces);

      if (faces is! List || faces.isEmpty) return;
      final first = FaceAttendanceVerifier._asMap(faces.first);
      if (first == null) return;

      final liveTemplates = FaceAttendanceVerifier._toBytes(first['templates']);
      if (liveTemplates == null) return;

      final liveLiveness = FaceAttendanceVerifier._toDouble(first['liveness']);
      final similarity =
          await FaceAttendanceVerifier.plugin.similarityCalculation(
                liveTemplates,
                widget.enrolledTemplates,
              ) ??
              0.0;

      if (!mounted) return;
      setState(() {
        _similarity = similarity;
        _liveness = liveLiveness;
        _status = 'Comparing...';
      });

      if (similarity >= widget.identifyThreshold &&
          liveLiveness >= widget.livenessThreshold) {
        _verified = true;
        await _controller?.stopCamera();
        if (mounted) {
          setState(() => _status = 'Verification successful');
          Navigator.of(context).pop(true);
        }
      }
    } finally {
      _processing = false;
    }
  }

  Future<void> _onPlatformViewCreated(int id) async {
    final prefs = await SharedPreferences.getInstance();
    final cameraLens = prefs.getInt('camera_lens') ?? 1;
    final livenessLevel = prefs.getInt('liveness_level') ?? 0;

    _controller = FaceDetectionViewController(id, this);
    await _controller?.initHandler();
    await FaceAttendanceVerifier.plugin
        .setParam({'check_liveness_level': livenessLevel});
    await _controller?.startCamera(cameraLens);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return WillPopScope(
      onWillPop: () async {
        await _controller?.stopCamera();
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Face Verification'),
        ),
        body: Stack(
          children: [
            _buildCameraSurface(),
            Positioned.fill(
              child: CustomPaint(
                painter: _FaceOverlayPainter(
                  faces: _faces,
                  livenessThreshold: widget.livenessThreshold,
                ),
              ),
            ),
            Align(
              alignment: Alignment.topCenter,
              child: Container(
                margin: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.transparent),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        widget.enrolledFace,
                        width: 54,
                        height: 54,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Verify to ${widget.actionLabel}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            _status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Similarity ${_similarity.toStringAsFixed(2)} • Liveness ${_liveness.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                    label: const Text('Cancel'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraSurface() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidView(
        viewType: 'facedetectionview',
        onPlatformViewCreated: _onPlatformViewCreated,
      );
    }

    return UiKitView(
      viewType: 'facedetectionview',
      onPlatformViewCreated: _onPlatformViewCreated,
    );
  }
}

class _FaceOverlayPainter extends CustomPainter {
  final dynamic faces;
  final double livenessThreshold;

  const _FaceOverlayPainter({
    required this.faces,
    required this.livenessThreshold,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (faces == null || faces is! List) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    for (final rawFace in faces as List) {
      final face = FaceAttendanceVerifier._asMap(rawFace);
      if (face == null) continue;

      final frameWidth = FaceAttendanceVerifier._toDouble(face['frameWidth']);
      final frameHeight = FaceAttendanceVerifier._toDouble(face['frameHeight']);
      if (frameWidth <= 0 || frameHeight <= 0) continue;

      final xScale = frameWidth / size.width;
      final yScale = frameHeight / size.height;
      final x1 = FaceAttendanceVerifier._toDouble(face['x1']);
      final y1 = FaceAttendanceVerifier._toDouble(face['y1']);
      final x2 = FaceAttendanceVerifier._toDouble(face['x2']);
      final y2 = FaceAttendanceVerifier._toDouble(face['y2']);
      final liveness = FaceAttendanceVerifier._toDouble(face['liveness']);

      final isLive = liveness >= livenessThreshold;
      final color = isLive
          ? const Color.fromARGB(255, 0, 255, 0)
          : const Color.fromARGB(255, 255, 0, 0);
      final title = '${isLive ? "Live" : "Spoof"} ${liveness.toStringAsFixed(2)}';

      final span = TextSpan(
        style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w600),
        text: title,
      );
      final tp = TextPainter(
        text: span,
        textAlign: TextAlign.left,
        textDirection: TextDirection.ltr,
      );
      tp.layout();
      tp.paint(canvas, Offset(x1 / xScale, (y1 / yScale) - 24));

      paint.color = color;
      canvas.drawRect(
        Offset(x1 / xScale, y1 / yScale) &
            Size((x2 - x1) / xScale, (y2 - y1) / yScale),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FaceOverlayPainter oldDelegate) {
    return oldDelegate.faces != faces ||
        oldDelegate.livenessThreshold != livenessThreshold;
  }
}
