import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

class UserAvatar extends StatelessWidget {
  final String? name;

  /// An `http(s)` link, a base64 data URI or raw base64 image; initials are
  /// shown without one, and while a link loads or if it fails.
  final String? avatarUrl;
  final double radius;
  final Color backgroundColor;
  final TextStyle? textStyle;

  const UserAvatar({
    super.key,
    required this.name,
    this.avatarUrl,
    required this.radius,
    required this.backgroundColor,
    this.textStyle,
  });

  static String _initialsOf(String? name) {
    final parts = (name ?? '').trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  Uint8List? _decodeAvatar(String? avatarUrl) {
    if (avatarUrl == null || avatarUrl.isEmpty) return null;
    final commaIndex = avatarUrl.indexOf(',');
    final base64Part =
        commaIndex == -1 ? avatarUrl : avatarUrl.substring(commaIndex + 1);
    try {
      return base64Decode(base64Part);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final initials = _initialsOf(name);
    final initialsText = Text(
      initials,
      style: textStyle ??
          const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
    );

    final url = avatarUrl;
    if (url != null && (url.startsWith('http://') || url.startsWith('https://'))) {
      // The initials sit underneath, so they show until the photo loads and
      // stay if it can't.
      return CircleAvatar(
        radius: radius,
        backgroundColor: backgroundColor,
        foregroundImage: NetworkImage(url),
        onForegroundImageError: (_, __) {},
        child: initialsText,
      );
    }

    final avatarBytes = _decodeAvatar(avatarUrl);

    return CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      foregroundImage:
          avatarBytes != null ? MemoryImage(avatarBytes) : null,
      onForegroundImageError: avatarBytes != null
          ? (_, __) {}
          : null,
      child: avatarBytes == null ? initialsText : null,
    );
  }
}
