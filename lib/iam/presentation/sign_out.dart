import 'package:flutter/material.dart';

import '../../routes/app_routes.dart';
import '../data/user_repository.dart';
import '../domain/account_session.dart';

Future<void> confirmSignOut(BuildContext context) async {
  final session = AccountSession.instance;
  final user = session.user;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Cerrar sesión'),
      content: const Text('¿Quieres salir de tu cuenta en este dispositivo?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Cerrar sesión'),
        ),
      ],
    ),
  );
  if (!context.mounted || confirmed != true || !identical(session.user, user)) {
    return;
  }
  try {
    await UserRepository().signOut();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cerrar la sesión: $error')),
      );
    }
    return;
  }
  session.end();
  if (context.mounted) {
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (_) => false);
  }
}
