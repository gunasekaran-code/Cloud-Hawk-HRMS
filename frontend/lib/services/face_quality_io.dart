import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'face_quality.dart';

LiveFaceAnalyzer createLiveFaceAnalyzer() => _MlKitFaceAnalyzer();

ImageFormatGroup? get liveImageFormat => switch (defaultTargetPlatform) {
      TargetPlatform.android => ImageFormatGroup.nv21,
      TargetPlatform.iOS => ImageFormatGroup.bgra8888,
      _ => null,
    };

/// ML Kit face detection on the camera's frame stream (Android / iOS).
class _MlKitFaceAnalyzer implements LiveFaceAnalyzer {
  final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.1,
    ),
  );

  CameraController? _controller;
  bool _busy = false;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  static const Duration _interval = Duration(milliseconds: 250);

  static const Map<DeviceOrientation, int> _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  @override
  Future<void> start(
    CameraController controller, {
    required double Function() viewAspect,
    required void Function(FaceQuality) onResult,
    required void Function() onFailed,
  }) async {
    if (liveImageFormat == null) {
      throw UnsupportedError('Live face checks need Android or iOS.');
    }
    _controller = controller;
    var failures = 0;
    await controller.startImageStream((image) async {
      final now = DateTime.now();
      if (_busy || now.difference(_last) < _interval) return;
      _busy = true;
      _last = now;
      try {
        final quality = await _analyze(controller, image, viewAspect());
        if (quality != null && _controller == controller) onResult(quality);
        failures = 0;
      } catch (e) {
        debugPrint('Face check failed: $e');
        if (++failures == LiveFaceAnalyzer.maxFailures) {
          await stop();
          onFailed();
        }
      } finally {
        _busy = false;
      }
    });
  }

  Future<FaceQuality?> _analyze(
    CameraController controller,
    CameraImage image,
    double viewAspect,
  ) async {
    final rotation = _rotation(controller);
    final bytes = _bytes(image);
    if (rotation == null || bytes == null) return null;

    final faces = await _detector.processImage(InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: defaultTargetPlatform == TargetPlatform.android
            ? InputImageFormat.nv21
            : InputImageFormat.bgra8888,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    ));

    // Boxes come back in the upright image.
    final sideways = rotation == InputImageRotation.rotation90deg ||
        rotation == InputImageRotation.rotation270deg;
    final width = (sideways ? image.height : image.width).toDouble();
    final height = (sideways ? image.width : image.height).toDouble();

    Face? face;
    for (final f in faces) {
      if (face == null || f.boundingBox.width > face.boundingBox.width) {
        face = f;
      }
    }
    final box = face?.boundingBox;
    return FaceQuality.evaluate(
      faces: faces.length,
      light: _brightness(image),
      box: box == null
          ? null
          : Rect.fromLTRB(box.left / width, box.top / height,
              box.right / width, box.bottom / height),
      sourceAspect: width / height,
      viewAspect: viewAspect,
      yaw: face?.headEulerAngleY,
      roll: face?.headEulerAngleZ,
      pitch: face?.headEulerAngleX,
    );
  }

  /// How far to turn the frame to make it upright, as ML Kit's samples do.
  InputImageRotation? _rotation(CameraController controller) {
    final sensor = controller.description.sensorOrientation;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return InputImageRotationValue.fromRawValue(sensor);
    }
    final device = _orientations[controller.value.deviceOrientation];
    if (device == null) return null;
    final front =
        controller.description.lensDirection == CameraLensDirection.front;
    return InputImageRotationValue.fromRawValue(
        front ? (sensor + device) % 360 : (sensor - device + 360) % 360);
  }

  /// One NV21 buffer on Android (CameraX may hand NV21 over as three
  /// planes), the BGRA plane on iOS.
  static Uint8List? _bytes(CameraImage image) {
    final planes = image.planes;
    if (planes.length == 1) return planes.first.bytes;
    if (planes.length != 3) return null;

    final w = image.width, h = image.height;
    final y = planes[0], u = planes[1], v = planes[2];
    final out = Uint8List(w * h + 2 * (w ~/ 2) * (h ~/ 2));
    var i = 0;
    for (var row = 0; row < h; row++) {
      final start = row * y.bytesPerRow;
      out.setRange(i, i + w, y.bytes, start);
      i += w;
    }
    final uStep = u.bytesPerPixel ?? 1, vStep = v.bytesPerPixel ?? 1;
    for (var row = 0; row < h ~/ 2; row++) {
      for (var col = 0; col < w ~/ 2; col++) {
        final vi = row * v.bytesPerRow + col * vStep;
        final ui = row * u.bytesPerRow + col * uStep;
        out[i++] = vi < v.bytes.length ? v.bytes[vi] : 128;
        out[i++] = ui < u.bytes.length ? u.bytes[ui] : 128;
      }
    }
    return out;
  }

  /// Mean brightness 0–255 from a sample of pixels.
  static double _brightness(CameraImage image) {
    final plane = image.planes.first;
    final bytes = plane.bytes;
    const samples = 40;
    var sum = 0.0;
    var count = 0;
    final bgra = defaultTargetPlatform == TargetPlatform.iOS;
    for (var sy = 0; sy < samples; sy++) {
      final row = (image.height * (sy + 0.5) / samples).floor();
      for (var sx = 0; sx < samples; sx++) {
        final col = (image.width * (sx + 0.5) / samples).floor();
        if (bgra) {
          final i = row * plane.bytesPerRow + col * 4;
          if (i + 2 >= bytes.length) continue;
          sum += 0.114 * bytes[i] + 0.587 * bytes[i + 1] + 0.299 * bytes[i + 2];
        } else {
          final i = row * plane.bytesPerRow + col;
          if (i >= bytes.length) continue;
          sum += bytes[i]; // The Y plane is brightness already.
        }
        count++;
      }
    }
    return count == 0 ? 0 : sum / count;
  }

  @override
  Future<void> stop() async {
    final controller = _controller;
    _controller = null;
    if (controller != null && controller.value.isStreamingImages) {
      await controller.stopImageStream();
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _detector.close();
  }
}
