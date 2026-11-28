import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/face_quality.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_loader.dart';

class SelfieCaptureScreen extends StatefulWidget {
  final bool? locationVerified;
  final String title;

  const SelfieCaptureScreen({
    super.key,
    required this.locationVerified,
    this.title = 'Selfie Verification',
  });

  @override
  State<SelfieCaptureScreen> createState() => _SelfieCaptureScreenState();
}

class _GpsChip extends StatelessWidget {
  final bool verified;
  const _GpsChip({required this.verified});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          decoration: BoxDecoration(
            color: AppColors.ink950.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.location_on_rounded,
                  size: 20, color: AppColors.gold500),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  verified ? 'GPS Verified' : 'GPS not verified yet',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                verified ? Icons.check_circle_rounded : Icons.error_rounded,
                size: 20,
                color: verified ? AppColors.emerald : AppColors.gold400,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final double size;
  final VoidCallback? onPressed;

  const _GlassCircleButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Tooltip(
      message: tooltip,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: enabled ? 1 : 0.45,
        child: ClipOval(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Material(
              color: AppColors.ink950.withValues(alpha: 0.35),
              shape: CircleBorder(
                side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
              ),
              child: InkWell(
                onTap: onPressed,
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: size,
                  height: size,
                  child: Icon(icon, color: Colors.white, size: size * 0.48),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _SelfieCaptureScreenState extends State<SelfieCaptureScreen> {
  CameraController? _controller;
  Object? _error;
  bool _takingPhoto = false;
  Uint8List? _photo;

  /// Live Position / Angle / Size / Light checks; null until the first
  /// frame is read.
  final LiveFaceAnalyzer _analyzer = LiveFaceAnalyzer();
  FaceQuality? _quality;

  /// The checks couldn't start on this device (or the models didn't load);
  /// the photo can still be taken and is verified afterwards.
  bool _checksUnavailable = false;

  /// The preview's width / height, to judge the face against what's shown.
  double _viewAspect = 9 / 19.5;

  @override
  void initState() {
    super.initState();
    _startCamera();
  }

  @override
  void dispose() {
    final controller = _controller;
    _analyzer.dispose().whenComplete(() => controller?.dispose());
    super.dispose();
  }

  Future<void> _startCamera() async {
    setState(() => _error = null);
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('CameraNotFound', 'No camera is available.');
      }
      final front = cameras
          .where((camera) => camera.lensDirection == CameraLensDirection.front);
      final controller = CameraController(
        front.isNotEmpty ? front.first : cameras.first,
        ResolutionPreset.medium,
        enableAudio: false,
        // Frames the live face checks can read.
        imageFormatGroup: LiveFaceAnalyzer.imageFormat,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      await _startChecks();
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  Future<void> _startChecks() async {
    final controller = _controller;
    if (controller == null) return;
    setState(() => _quality = null);
    try {
      await _analyzer.start(
        controller,
        viewAspect: () => _viewAspect,
        onResult: (quality) {
          if (mounted && _photo == null) setState(() => _quality = quality);
        },
        onFailed: () {
          if (mounted) setState(() => _checksUnavailable = true);
        },
      );
    } catch (e) {
      debugPrint('Live face checks unavailable: $e');
      if (mounted) setState(() => _checksUnavailable = true);
    }
  }

  /// The face passes every check (or the checks can't run here).
  bool get _faceReady =>
      _checksUnavailable || (_quality?.allOk ?? false);

  /// The shutter: takes the photo only once the face is ready, otherwise
  /// says what to fix.
  void _onShutter() {
    if (_faceReady) {
      _takePhoto();
      return;
    }
    ToastService.show(
      title: 'Adjust your face',
      message: _quality?.hint ?? 'Checking your face… hold still.',
      type: ToastType.warning,
      duration: const Duration(seconds: 3),
    );
  }

  Future<void> _takePhoto() async {
    final controller = _controller;
    if (controller == null || _takingPhoto) return;
    setState(() => _takingPhoto = true);
    try {
      // Frames can't be read while a photo is taken on some devices.
      await _analyzer.stop();
      final image = await controller.takePicture();
      final bytes = await image.readAsBytes();
      if (mounted) setState(() => _photo = bytes);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _takingPhoto = false);
    }
  }

  void _retake() {
    setState(() => _photo = null);
    if (!_checksUnavailable) _startChecks();
  }

  void _confirm() => Navigator.of(context).pop(_photo);

  String get _errorMessage {
    final error = _error;
    if (error is CameraException) {
      switch (error.code) {
        case 'CameraAccessDenied':
        case 'CameraAccessDeniedWithoutPrompt':
          return 'Camera access was denied. Allow it in your browser or '
              'device settings, then try again.';
        case 'CameraNotFound':
          return 'No camera is available on this device.';
      }
    }
    return 'The camera could not be started. Check that it is not being '
        'used by another app and try again.';
  }

  bool get _cameraReady =>
      _controller != null && _controller!.value.isInitialized;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.ink950,
        body: LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxHeight > 0) {
            _viewAspect = constraints.maxWidth / constraints.maxHeight;
          }
          if (constraints.maxWidth < Breakpoints.tablet) return _buildPhone();
          if (constraints.maxHeight < 720 &&
              constraints.maxWidth > constraints.maxHeight) {
            return _buildLandscape();
          }
          return _buildWide(constraints);
        }),
      ),
    );
  }

  Widget _buildPhone() {
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildViewport(),
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 140,
          child: _Scrim(fromTop: true),
        ),
        const Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 280,
          child: _Scrim(fromTop: false),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: _buildHeader(),
              ),
              Expanded(
                child: _error == null ? _buildFrame() : const SizedBox(),
              ),
              if (_error == null && _photo == null) _buildHint(),
              if (_error == null) _buildRequirements(),
              const SizedBox(height: 24),
              _buildMainButton(),
              const SizedBox(height: 12),
              _buildSecondaryAction(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWide(BoxConstraints constraints) {
    return _buildPhone(); // Simplified to force full-screen experience as requested
  }

  Widget _buildLandscape() {
    return _buildPhone(); // Simplified to force full-screen experience as requested
  }

  Widget _buildViewport() {
    final photo = _photo;
    final controller = _controller;
    final Widget child;

    if (photo != null) {
      final mirror = !kIsWeb &&
          controller?.description.lensDirection == CameraLensDirection.front;
      child = Transform.flip(
        flipX: mirror,
        child: Image.memory(photo, fit: BoxFit.cover),
      );
    } else if (_error != null) {
      child = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined,
                  size: 44, color: AppColors.ink300),
              const SizedBox(height: 14),
              Text(
                _errorMessage,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _startCamera,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    } else if (_cameraReady) {
      child = ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: controller!.value.previewSize?.height ?? 1000, 
            height: controller.value.previewSize?.width ?? 1000,
            child: CameraPreview(controller),
          ),
        ),
      );
    } else {
      child = const AppLoader();
    }

    return ColoredBox(color: AppColors.ink950, child: child);
  }

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _GlassCircleButton(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          size: 44,
          onPressed: _takingPhoto ? null : () => Navigator.of(context).pop(),
        ),
        if (widget.locationVerified != null)
          _GpsChip(verified: widget.locationVerified!),
      ],
    );
  }

  Widget _buildFrame() {
    return LayoutBuilder(builder: (context, box) {
      final height = math.min(box.maxHeight * 0.85, box.maxWidth * 1.3);
      final width = height / 1.35;
      return Center(
        child: CustomPaint(
          size: Size(width, height),
          painter: _FaceOvalPainter(color: _ovalColor),
        ),
      );
    });
  }

  /// Green once the face passes, red while a face is there but not right.
  Color get _ovalColor {
    if (_photo != null || _faceReady) return AppColors.emerald;
    if (_quality?.faceFound ?? false) return AppColors.rose;
    return Colors.white;
  }

  /// What to fix, e.g. "Move closer", in a pill above the checks.
  Widget _buildHint() {
    final quality = _quality;
    final String text;
    final Color color;
    if (_checksUnavailable) {
      text = 'Live checks unavailable — your photo is verified after capture';
      color = AppColors.gold400;
    } else if (quality == null) {
      text = 'Checking your face…';
      color = Colors.white;
    } else if (quality.allOk) {
      text = 'Looks good — take the photo';
      color = AppColors.emerald;
    } else {
      text = quality.hint ?? 'Adjust your face';
      color = AppColors.rose;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: Container(
          key: ValueKey(text),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.ink950.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: color.withValues(alpha: 0.7)),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRequirements() {
    // null: still checking, or the checks can't run here.
    Widget item(String text, bool? ok) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok == null
                ? Icons.radio_button_unchecked_rounded
                : ok
                    ? Icons.check_circle_outline
                    : Icons.cancel_outlined,
            size: 18,
            color: ok == null
                ? Colors.white54
                : ok
                    ? AppColors.emerald
                    : AppColors.rose,
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      );
    }

    // A taken photo already passed every check.
    final captured = _photo != null;
    final q = captured || _checksUnavailable ? null : _quality;
    bool? state(bool Function(FaceQuality) pick) =>
        captured ? true : q == null ? null : pick(q);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        item('Position', state((q) => q.position)),
        item('Angle', state((q) => q.angle)),
        item('Size', state((q) => q.size)),
        item('Light', state((q) => q.light)),
      ],
    );
  }

  Widget _buildMainButton() {
    final captured = _photo != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: ElevatedButton(
          // Stays tappable while the face isn't ready, to say what to fix.
          onPressed: captured
              ? _confirm
              : _cameraReady && !_takingPhoto
                  ? _onShutter
                  : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: captured || _faceReady
                ? AppColors.sky
                : AppColors.sky.withValues(alpha: 0.4),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(99),
            ),
            elevation: 0,
          ),
          child: _takingPhoto
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Colors.white),
                )
              : Text(
                  captured ? 'Use this photo' : 'Take a photo',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildSecondaryAction() {
    final captured = _photo != null;
    return SizedBox(
      height: 48,
      child: captured
          ? TextButton(
              onPressed: _retake,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: const Text(
                'Retake',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

// -----------------------------------------------------------------------------
// WIDGETS & PAINTERS
// -----------------------------------------------------------------------------

class _Scrim extends StatelessWidget {
  final bool fromTop;
  const _Scrim({required this.fromTop});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2), // Requested 2 blur
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
                end: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
                colors: [
                  AppColors.ink950.withValues(alpha: 0.45),
                  AppColors.ink950.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FaceOvalPainter extends CustomPainter {
  final Color color;
  const _FaceOvalPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    canvas.drawOval(rect, paint);
  }

  @override
  bool shouldRepaint(_FaceOvalPainter oldDelegate) =>
      oldDelegate.color != color;
}

// Ensure _GpsChip and _GlassCircleButton remain identical to your original file,
// they are just collapsed here conceptually as they don't change core layout.
// (Paste your _GpsChip and _GlassCircleButton implementations here)