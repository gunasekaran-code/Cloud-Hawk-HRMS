import 'dart:async';
import 'dart:js_interop';
import 'dart:ui';

import 'package:camera/camera.dart';

import 'face_engine_web.dart' show ensureFaceScripts;
import 'face_quality.dart';

LiveFaceAnalyzer createLiveFaceAnalyzer() => _BrowserFaceAnalyzer();

ImageFormatGroup? get liveImageFormat => null;

@JS('cloudhawkFace.analyze')
external JSPromise<JSAny?> _analyze();

@JS('cloudhawkFace.loadLive')
external JSPromise<JSAny?> _loadLive();

/// face-api.js on the camera preview's video element (web).
class _BrowserFaceAnalyzer implements LiveFaceAnalyzer {
  Timer? _timer;
  bool _busy = false;

  @override
  Future<void> start(
    CameraController controller, {
    required double Function() viewAspect,
    required void Function(FaceQuality) onResult,
    required void Function() onFailed,
  }) async {
    await ensureFaceScripts();
    await _loadLive().toDart; // Throws when the models can't be fetched.
    _timer?.cancel();
    var failures = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (_busy) return;
      _busy = true;
      try {
        final quality = await _check(viewAspect());
        if (quality != null && _timer != null) onResult(quality);
        failures = 0;
      } catch (_) {
        // A dropped frame; give up only if they keep failing.
        if (++failures == LiveFaceAnalyzer.maxFailures) {
          await stop();
          onFailed();
        }
      } finally {
        _busy = false;
      }
    });
  }

  static Future<FaceQuality?> _check(double viewAspect) async {
    final raw = (await _analyze().toDart)?.dartify();
    if (raw is! Map) return null; // The video isn't playing yet.
    double value(String key) => (raw[key] as num?)?.toDouble() ?? 0;

    final faces = value('faces').toInt();
    final height = value('height');
    return FaceQuality.evaluate(
      faces: faces,
      light: value('light'),
      box: faces == 0
          ? null
          : Rect.fromLTWH(value('x'), value('y'), value('w'), value('h')),
      sourceAspect: value('width') / (height == 0 ? 1 : height),
      viewAspect: viewAspect,
      yaw: (raw['yaw'] as num?)?.toDouble(),
      roll: (raw['roll'] as num?)?.toDouble(),
    );
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
  }

  @override
  Future<void> dispose() => stop();
}
