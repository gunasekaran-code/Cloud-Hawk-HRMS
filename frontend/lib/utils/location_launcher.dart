import 'package:url_launcher/url_launcher.dart';

/// Opens a place in the device's default maps app.
///
/// Prefers exact coordinates when they're known and falls back to a
/// text-address search. Returns false when neither is given or no app could
/// open the link, so the caller can offer something else.
Future<bool> openMapLocation({
  double? latitude,
  double? longitude,
  String? address,
}) async {
  Uri? uri;
  if (latitude != null && longitude != null) {
    uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude',
    );
  } else if (address != null && address.trim().isNotEmpty) {
    uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address.trim())}',
    );
  }

  if (uri == null) return false;
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
