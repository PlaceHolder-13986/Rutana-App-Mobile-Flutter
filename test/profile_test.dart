import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rutana_app_movil/iam/data/company_members_repository.dart';
import 'package:rutana_app_movil/iam/data/user_repository.dart';
import 'package:rutana_app_movil/iam/domain/account_session.dart';
import 'package:rutana_app_movil/iam/domain/user.dart';
import 'package:rutana_app_movil/iam/presentation/profile_screen.dart';
import 'package:rutana_app_movil/routes/app_routes.dart';

User account(int id, String name, {String phone = ''}) => User(
  id: id,
  fullName: name,
  email: 'cuenta$id@example.com',
  phone: phone,
  company: 'Transporte $id',
  ruc: 'perfil-prueba-$id',
  password: '',
  role: 'Administrator',
);

class _ProfileRepository extends UserRepository {
  bool failRead = true, failWrite = true;

  @override
  Future<User> profile(User actor) async {
    if (failRead) {
      failRead = false;
      throw StateError('read unavailable');
    }
    return actor;
  }

  @override
  Future<User> updateProfile(
    User actor, {
    required String name,
    required String phone,
  }) async {
    if (failWrite) {
      failWrite = false;
      throw StateError('write unavailable');
    }
    return account(actor.id!, name.trim(), phone: phone.trim());
  }
}

void main() {
  final session = AccountSession.instance;
  tearDown(session.end);

  testWidgets(
    'Perfil comparte los datos de la sesión y vuelve al módulo anterior',
    (tester) async {
      final repo = _ProfileRepository();
      session.start(account(1, 'Ana Flores'));
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: AppRoutes.home,
          routes: {
            ...AppRoutes.routes,
            AppRoutes.profile: (_) => ProfileScreen(repository: repo),
            AppRoutes.login: (context) => Scaffold(
              body: TextButton(
                onPressed: () {
                  session.start(account(2, 'Carlos Vega'));
                  Navigator.pushReplacementNamed(context, AppRoutes.home);
                },
                child: const Text('Entrar con otra cuenta'),
              ),
            ),
          },
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Mi perfil'));
      expect(find.text('No se pudo cargar el perfil.'), findsOneWidget);
      await tap(find.text('Reintentar'));
      expect(find.text('Ana Flores'), findsOneWidget);
      expect(find.text('AF'), findsOneWidget);
      expect(find.text('Teléfono'), findsNothing);

      await tap(find.text('Editar perfil'));
      await tester.enterText(find.byType(TextFormField).first, 'Borrador');
      await tap(find.text('Cancelar'));
      expect(find.text('Borrador'), findsNothing);
      await tap(find.text('Editar perfil'));
      await tester.enterText(
        find.byType(TextFormField).first,
        '  Beatriz Ríos  ',
      );
      await tester.enterText(find.byType(TextFormField).last, '123');
      await tap(find.text('Guardar cambios'));
      expect(find.text('Escribe un teléfono de 9 dígitos.'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, '987654321');
      await tap(find.text('Guardar cambios'));
      expect(
        find.text('No se pudo guardar. Inténtalo de nuevo.'),
        findsOneWidget,
      );
      expect(find.text('  Beatriz Ríos  '), findsOneWidget);
      await tap(find.text('Guardar cambios'));
      expect(find.text('BR'), findsOneWidget);
      expect(find.text('987654321'), findsOneWidget);
      final members = CompanyMembersRepository.instance.members(session.user!);
      expect(
        members.singleWhere((m) => m.email == session.user!.email).name,
        'Beatriz Ríos',
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Welcome, Beatriz Ríos'), findsOneWidget);
      expect(find.text('BR'), findsOneWidget);
      await tap(find.text('Incidents'));
      await tap(find.byTooltip('Mi perfil'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Incidents'), findsOneWidget);
      await tap(find.byTooltip('Mi perfil'));
      await tap(find.text('Cerrar sesión'));
      await tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
      expect(session.user, isNull);
      expect(find.text('Entrar con otra cuenta'), findsOneWidget);
      expect(
        Navigator.of(tester.element(find.text('Entrar con otra cuenta')))
            .canPop(),
        isFalse,
      );
      await tap(find.text('Entrar con otra cuenta'));
      await tap(find.byTooltip('Mi perfil'));
      expect(find.text('Carlos Vega'), findsOneWidget);
      expect(find.text('Beatriz Ríos'), findsNothing);
      expect(find.text('Transporte 2'), findsOneWidget);
    },
  );
}
