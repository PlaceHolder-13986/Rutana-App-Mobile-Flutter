import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class RutanaAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onProfileTap;
  final bool showProfile;

  const RutanaAppBar({
    super.key,
    required this.title,
    this.onProfileTap,
    this.showProfile = true,
  });

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text(title),
      backgroundColor: AppColors.navy,
      foregroundColor: Colors.white,
      actions: showProfile
          ? [
        IconButton(
          icon: const Icon(Icons.person_outline),
          tooltip: 'Mi perfil',
          onPressed: onProfileTap,
        ),
      ]
          : null,
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}
