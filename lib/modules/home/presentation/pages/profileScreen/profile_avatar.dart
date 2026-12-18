import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../../core/app_services.dart';
import '../../../../../core/constants/app_colors.dart';

/// Up to two initials of [name], or '?' when there is no name.
String profileInitials(String? name) {
  final parts = (name ?? '')
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  return parts.take(2).map((p) => p.characters.first.toUpperCase()).join();
}

/// Contents of a circular avatar: the on-device profile photo when one was
/// picked, otherwise the signed-in user's initials. The caller supplies the
/// circle (size, fill, border).
class ProfileAvatarContent extends StatelessWidget {
  const ProfileAvatarContent({
    super.key,
    required this.fontSize,
    this.name,
    this.color = AppColors.accentCyan,
  });

  final double fontSize;

  /// Name to take initials from; defaults to the session user.
  final String? name;

  /// Initials color (cyan on the design's soft-cyan avatar circle).
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Uint8List?>(
      valueListenable: AppServices.instance.profilePhoto.photo,
      builder: (context, bytes, _) {
        if (bytes != null) {
          return ClipOval(
            child: Image.memory(
              bytes,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _initials(),
            ),
          );
        }
        return _initials();
      },
    );
  }

  // Initials are Latin letters (or '?'): always laid out left-to-right.
  Widget _initials() => Center(
    child: Text(
      profileInitials(name ?? AppServices.instance.session.name),
      textDirection: TextDirection.ltr,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

/// The design's avatar: a soft-cyan circle with a cyan hairline ring around
/// [ProfileAvatarContent].
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.size, required this.fontSize});

  /// Diameter (already scaled by the caller).
  final double size;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.accentCyan.withValues(alpha: 0.14),
        border: Border.all(
          color: AppColors.accentCyan.withValues(alpha: 0.45),
          width: 1.5,
        ),
      ),
      child: ProfileAvatarContent(fontSize: fontSize),
    );
  }
}
