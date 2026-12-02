import 'package:flutter/material.dart';

import '../../iam/domain/account_session.dart';
import '../../routes/app_routes.dart';
import '../theme/app_colors.dart';

class RutanaAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final bool showProfile;

  const RutanaAppBar({super.key, required this.title, this.showProfile = true});

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text(title),
      backgroundColor: AppColors.navy,
      foregroundColor: Colors.white,
      actions: [if (showProfile) const ProfileAction()],
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}

String profileInitials(String name) {
  final words = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return '?';
  return [
    words.first,
    if (words.length > 1) words.last,
  ].map((word) => word.characters.first.toUpperCase()).join();
}

class ProfileAction extends StatelessWidget {
  const ProfileAction({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: AccountSession.instance.changes,
    builder: (context, user, _) {
      if (user == null) return const SizedBox.shrink();
      return IconButton(
        tooltip: 'Mi perfil',
        onPressed: () => Navigator.pushNamed(context, AppRoutes.profile),
        icon: CircleAvatar(
          radius: 14,
          child: Text(
            profileInitials(user.fullName),
            style: const TextStyle(fontSize: 12),
          ),
        ),
      );
    },
  );
}
