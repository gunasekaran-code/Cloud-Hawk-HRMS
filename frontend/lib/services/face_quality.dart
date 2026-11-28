import 'dart:ui';

import 'package:camera/camera.dart';

import 'face_quality_io.dart' if (dart.library.js_interop) 'face_quality_web.dart';

/// The live Position / Angle / Size / Light checks on the selfie camera.
class FaceQuality {
  final bool faceFound;
  final bool position;
  final bool angle;
  final bool size;
  final bool light;

  /// What to fix first, e.g. "Move closer"; null when every check passes.
  final String? hint;

  const FaceQuality({
    required this.faceFound,
    required this.position,
    required this.angle,
    required this.size,
    required this.light,
    this.hint,
  });

  bool get allOk => faceFound && position && angle && size && light;

  // Where the face should sit, as fractions of what's visible on screen.
  static const double _targetX = 0.5;
  static const double _targetY = 0.45;
  static const double _toleranceX = 0.15;
  static const double _toleranceY = 0.16;

  /// Face width as a share of the visible width.
  static const double _minSize = 0.32;
  static const double _maxSize = 0.85;

  /// Degrees of head turn / tilt / nod allowed.
  static const double _maxYaw = 15;
  static const double _maxRoll = 15;
  static const double _maxPitch = 20;

  /// Mean brightness, 0–255.
  static const double _minLight = 70;
  static const double _maxLight = 215;

  /// Judges one frame.
  ///
  /// [box] is the face in the upright camera image, as fractions of its
  /// width and height. The preview fills the screen by cropping the image's
  /// centre, so [sourceAspect] (image width / height) and [viewAspect]
  /// (preview width / height) turn it into what the person actually sees.
  static FaceQuality evaluate({
    required int faces,
    required double light,
    Rect? box,
    double sourceAspect = 3 / 4,
    double viewAspect = 3 / 4,
    double? yaw,
    double? roll,
    double? pitch,
  }) {
    final lightOk = light >= _minLight && light <= _maxLight;
    final lightHint = light < _minLight
        ? 'Too dark — move to a brighter place'
        : 'Too bright — avoid direct light behind or on you';

    if (faces == 0 || box == null) {
      return FaceQuality(
        faceFound: false,
        position: false,
        angle: false,
        size: false,
        light: lightOk,
        hint: lightOk ? 'No face found — look at the camera' : lightHint,
      );
    }

    // Share of the image visible on screen along each axis.
    final visibleW = (viewAspect / sourceAspect).clamp(0.0, 1.0);
    final visibleH = (sourceAspect / viewAspect).clamp(0.0, 1.0);
    double toViewX(double x) => (x - (1 - visibleW) / 2) / visibleW;
    double toViewY(double y) => (y - (1 - visibleH) / 2) / visibleH;

    final cx = toViewX(box.center.dx);
    final cy = toViewY(box.center.dy);
    final width = box.width / visibleW;

    final positionOk = (cx - _targetX).abs() <= _toleranceX &&
        (cy - _targetY).abs() <= _toleranceY;
    final sizeOk = width >= _minSize && width <= _maxSize;
    final angleOk = (yaw ?? 0).abs() <= _maxYaw &&
        (roll ?? 0).abs() <= _maxRoll &&
        (pitch ?? 0).abs() <= _maxPitch;

    final String? hint;
    if (faces > 1) {
      hint = 'Only your face should be in the frame';
    } else if (!sizeOk) {
      hint = width < _minSize
          ? 'Move closer to the camera'
          : 'Move back a little';
    } else if (!positionOk) {
      hint = 'Centre your face in the oval';
    } else if (!angleOk) {
      hint = 'Look straight at the camera';
    } else if (!lightOk) {
      hint = lightHint;
    } else {
      hint = null;
    }

    return FaceQuality(
      faceFound: true,
      position: positionOk && faces == 1,
      angle: angleOk,
      size: sizeOk,
      light: lightOk,
      hint: hint,
    );
  }
}

/// Reads the live camera and reports a [FaceQuality] a few times a second:
/// ML Kit on camera frames on Android / iOS, face-api.js on the preview
/// video on web.
abstract class LiveFaceAnalyzer {
  factory LiveFaceAnalyzer() => createLiveFaceAnalyzer();

  /// The frame format to open the camera with, so frames can be read.
  static ImageFormatGroup? get imageFormat => liveImageFormat;

  /// Starts reporting on [onResult]. [viewAspect] gives the preview's
  /// current width / height. Throws when this device can't analyze;
  /// [onFailed] is called if frames keep failing after it started.
  Future<void> start(
    CameraController controller, {
    required double Function() viewAspect,
    required void Function(FaceQuality) onResult,
    required void Function() onFailed,
  });

  /// Consecutive failed frames before giving up.
  static const int maxFailures = 8;

  Future<void> stop();

  Future<void> dispose();
}
