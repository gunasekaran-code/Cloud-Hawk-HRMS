import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../theme/app_theme.dart';
import '../../theme/glass_toast.dart';
import 'app_bottom_sheet.dart';
import 'image_crop/image_crop_screen.dart';

/// Longest side, in pixels, of a picked photo.
const double _kMaxPickSide = 2048;

class AppUpload {
  static final ImagePicker _picker = ImagePicker();

  /// Opens the modal sheet and returns the selected [XFile] (or null if canceled).
  /// Pass a null [successMessage] to skip the "Image Selected" toast.
  ///
  /// After a picture is taken or chosen, a crop screen opens so the user can
  /// crop, zoom and rotate it; the returned file holds the cropped image.
  /// Set [enableCrop] to false to skip it. [circleCrop] locks the crop to a
  /// square with a round guide (profile photos); [cropAspectRatio] locks it
  /// to another ratio. Otherwise the user picks Full, 1:1, 4:3, 3:4 or 16:9.
  static Future<XFile?> showImagePickerModal(
    BuildContext context, {
    String title = 'Update Profile Picture',
    String? successMessage = 'Profile picture updated successfully.',
    bool enableCrop = true,
    bool circleCrop = false,
    double? cropAspectRatio,
  }) async {
    final XFile? selectedFile = await AppBottomSheet.show<XFile?>(
      context: context,
      title: title,
      icon: Icons.add_a_photo_outlined,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppBottomSheetOption(
            icon: Icons.photo_camera_rounded,
            title: 'Open Camera',
            subtitle: 'Take a new picture',
            onTap: () => _pickInto(
              sheetContext,
              ImageSource.camera,
              errorTitle: 'Camera Error',
              errorMessage: 'Could not access the camera.',
            ),
          ),
          const SizedBox(height: 4),
          AppBottomSheetOption(
            icon: Icons.image_rounded,
            title: 'Upload Image',
            subtitle: 'Choose from your gallery',
            onTap: () => _pickInto(
              sheetContext,
              ImageSource.gallery,
              errorTitle: 'Gallery Error',
              errorMessage: 'Could not access the gallery.',
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: sheetContext.textBody,
                side: BorderSide(color: sheetContext.hairline),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () => Navigator.pop(sheetContext),
              child: const Text(
                'Cancel',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );

    XFile? result = selectedFile;
    if (selectedFile != null && enableCrop) {
      if (!context.mounted) return null;
      result = await cropImage(
        context,
        selectedFile,
        circle: circleCrop,
        aspectRatio: cropAspectRatio,
      );
    }

    if (result != null && successMessage != null) {
      ToastService.show(
        title: 'Image Selected',
        message: successMessage,
        type: ToastType.success,
      );
    }

    return result;
  }

  /// Picks from [source] and closes the sheet with the photo (null when the
  /// user backs out of the picker).
  static Future<void> _pickInto(
    BuildContext sheetContext,
    ImageSource source, {
    required String errorTitle,
    required String errorMessage,
  }) async {
    try {
      final image = await _picker.pickImage(
        source: source,
        imageQuality: 85,
        // Phone cameras shoot 12 MP+; resizing here (natively) keeps
        // cropping and uploading fast.
        maxWidth: _kMaxPickSide,
        maxHeight: _kMaxPickSide,
      );
      if (sheetContext.mounted) Navigator.pop(sheetContext, image);
    } catch (_) {
      if (sheetContext.mounted) Navigator.pop(sheetContext);
      ToastService.show(
        title: errorTitle,
        message: errorMessage,
        type: ToastType.error,
      );
    }
  }

  /// Opens the crop screen for [file] and returns the cropped image, or null
  /// if the user backs out. Usable on its own for images picked elsewhere.
  static Future<XFile?> cropImage(
    BuildContext context,
    XFile file, {
    bool circle = false,
    double? aspectRatio,
  }) async {
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      ToastService.show(
        title: 'Image Error',
        message: 'Could not read the selected image.',
        type: ToastType.error,
      );
      return null;
    }
    if (!context.mounted) return null;

    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ImageCropScreen(
          bytes: bytes,
          circle: circle,
          aspectRatio: aspectRatio,
          // Profile photos only ever show small; keep them light.
          maxOutputSide: circle ? 1024 : 2048,
        ),
      ),
    );
    if (cropped == null) return null;

    // The cropper keeps PNGs as PNG and writes everything else as JPEG;
    // name and type the file to match so callers that look at either
    // still get it right.
    final isPng = isPngBytes(cropped);
    final dot = file.name.lastIndexOf('.');
    final baseName = dot > 0 ? file.name.substring(0, dot) : 'image';
    return XFile.fromData(
      cropped,
      name: '$baseName${isPng ? '.png' : '.jpg'}',
      mimeType: isPng ? 'image/png' : 'image/jpeg',
      length: cropped.length,
    );
  }
}
