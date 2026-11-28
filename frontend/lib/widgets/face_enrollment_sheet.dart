import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../screens/Attendance/selfie_capture_screen.dart';

/// The face reference image captured for attendance enrollment.
class FaceEnrollmentCapture {
  final Uint8List bytes;
  final String mimeType;

  const FaceEnrollmentCapture(this.bytes, {this.mimeType = 'image/jpeg'});
}

/// Captures the face to enroll on the full-screen front camera used for
/// check-in selfies: edge to edge on phones, a centred card on tablet and
/// web. Starting the camera triggers the native / browser permission prompt.
abstract final class FaceEnrollmentSheet {
  static Future<FaceEnrollmentCapture?> show(BuildContext context) async {
    final bytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const SelfieCaptureScreen(
          locationVerified: null,
          title: 'Face Enrollment',
        ),
      ),
    );
    return bytes == null ? null : FaceEnrollmentCapture(bytes);
  }
}
