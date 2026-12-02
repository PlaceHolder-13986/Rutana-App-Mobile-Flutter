import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rutana_app_movil/home/presentation/home_screen.dart';
import 'package:rutana_app_movil/iam/data/company_members_repository.dart';
import 'package:rutana_app_movil/incidents/data/incident_repository.dart';
import 'package:rutana_app_movil/routes/data/trip_repository.dart';
import 'package:rutana_app_movil/routes/domain/trip.dart';

import 'support/fleet_fixtures.dart';

void main() {
  test('Reportes compartidos, permisos, reintentos y seguimiento sin alterar carga', () async {
    final routes = TripRepository();
    final members = CompanyMembersRepository((_) async => []);
    final repo = IncidentRepository(routes, members);
    final admin = testUser('incidents-unit');
    final driver = testUser(admin.company, role: 'Driver');
    final trip = (await routes.list(admin)).single;
    expect(await repo.list(driver), isEmpty);
    trip.driver = driver.email;
    final ventanilla = trip.stops.last;
    trip.status = TripStatus.inProgress;
    routes.deliver(admin, trip, 1, DeliveryResult.partial, [
      13,
    ], 'Embalaje dañado');

    final token = repo.newReportCode();
    Future<String> report(int stopId) => repo.report(
      driver,
      code: token,
      tripId: trip.id,
      stopId: stopId,
      type: IncidentType.damage,
      severity: IncidentSeverity.high,
      description: 'Dos cajas con embalaje dañado',
      occurredAt: DateTime.now(),
    );
    await expectLater(report(Stop('Ajena', '', '', []).id), throwsStateError);
    final codes = await Future.wait([
      report(ventanilla.id),
      report(ventanilla.id),
    ]);
    expect(codes.first, codes.last);
    final code = codes.first;
    final all = await repo.list(admin);
    final fromTrip = await repo.list(admin, tripId: trip.id);
    expect(all.map((e) => e.code), fromTrip.map((e) => e.code));
    expect(all.where((e) => e.code == code), hasLength(1));
    expect(all.first.incident.stopId, ventanilla.id);
    expect(all.first.incident.deliveryContext, contains('2 pendientes'));
    expect((await repo.list(driver)).first.code, code);
    expect(
      (await repo.list(testUser('other-company'))).map((e) => e.code),
      isNot(contains(code)),
    );

    Future<void> act(
      IncidentAction action, {
      String comment = '',
      String? email,
    }) => repo.followUp(
      admin,
      tripId: trip.id,
      code: code,
      action: action,
      comment: comment,
      assigneeEmail: email,
    );
    await expectLater(
      repo.followUp(
        driver,
        tripId: trip.id,
        code: code,
        action: IncidentAction.start,
      ),
      throwsStateError,
    );
    await expectLater(
      act(IncidentAction.assign, email: 'foreign@example.com'),
      throwsStateError,
    );
    await act(IncidentAction.assign, email: 'coordinator@demo.pe');
    await expectLater(
      act(IncidentAction.resolve, comment: 'Sin iniciar'),
      throwsStateError,
    );
    await act(IncidentAction.start);
    await act(IncidentAction.comment, comment: 'Contacté a almacén.');
    await expectLater(
      act(IncidentAction.resolve, comment: '  '),
      throwsStateError,
    );
    await act(IncidentAction.resolve, comment: 'Se reemplazó el embalaje.');
    await expectLater(act(IncidentAction.reopen), throwsStateError);
    await act(
      IncidentAction.reopen,
      comment: 'Falta confirmación del cliente.',
    );
    final incident = (await repo.list(admin)).first.incident;
    expect(incident.assigneeEmail, 'coordinator@demo.pe');
    expect(incident.status, IncidentStatus.attending);
    expect(incident.history.map((e) => e.action), IncidentAction.values);
    expect(incident.history[4].comment, 'Se reemplazó el embalaje.');
    expect(ventanilla.cargo.single.delivered, 13);
    expect(ventanilla.pending, 2);
    expect(trip.status, TripStatus.inProgress);
  });

  testWidgets('Home y menú abren Incidents y Routes conserva el viaje', (
    tester,
  ) async {
    final admin = testUser('incidents-widgets');
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> choose<T>(String label) async {
      await tap(find.byType(DropdownButtonFormField<T>));
      await tap(find.text(label).last);
    }

    Future<void> completeReport(
      String description, {
      required bool fromTrip,
    }) async {
      if (!fromTrip) {
        await tap(find.byType(DropdownButtonFormField<Trip>));
        await tap(find.textContaining('Ate – Callao – Ventanilla').last);
      }
      await choose<int>('Ventanilla');
      await choose<IncidentType>('Retraso');
      await choose<IncidentSeverity>('Media');
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Descripción',
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, description);
      await tap(find.text('Guardar reporte'));
      expect(
        find.text('Selecciona la fecha y hora del suceso.'),
        findsOneWidget,
      );
      expect(find.text(description), findsOneWidget);
      await tap(
        find.ancestor(
          of: find.text('Fecha y hora del suceso'),
          matching: find.byType(InkWell),
        ),
      );
      await tap(find.text('OK').last);
      await tap(find.text('OK').last);
      await tap(find.text('Guardar reporte'));
    }

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          settings: RouteSettings(arguments: admin),
          builder: (_) => const HomeScreen(),
        ),
      ),
    );
    await tap(find.text('Incidents'));
    expect(find.text('Reportar incidencia'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'inexistente');
    await tester.pumpAndSettle();
    final empty = find.text('Sin resultados para la búsqueda y los filtros.');
    await tester.ensureVisible(empty);
    expect(empty, findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ABC-123');
    await tester.pumpAndSettle();
    expect(find.textContaining('Daño de carga'), findsOneWidget);
    await tap(find.text('Reportar incidencia'));
    await completeReport('Reporte desde Home', fromTrip: false);
    expect(find.text('Reporte desde Home'), findsOneWidget);
    await tap(find.byIcon(Icons.menu));
    await tap(find.text('Routes'));
    await tap(find.byTooltip('Incidencias abiertas: 2'));
    expect(find.text('Reporte desde Home'), findsOneWidget);
    expect(find.textContaining('Daño de carga'), findsOneWidget);
    await tap(find.text('Reportar incidencia'));
    final formTrip = tester.widget<DropdownButtonFormField<Trip>>(
      find.byType(DropdownButtonFormField<Trip>),
    );
    expect(formTrip.initialValue?.name, 'Ate – Callao – Ventanilla');
    await completeReport('Reporte desde Routes', fromTrip: true);
    expect(find.text('Reporte desde Routes'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.byIcon(Icons.menu));
    await tap(find.text('Incidents'));
    expect(find.text('Reporte desde Routes'), findsOneWidget);
    await choose<IncidentType>('Daño de carga');
    expect(find.text('Reporte desde Routes'), findsNothing);
    expect(find.textContaining('DEMO · Daño de carga'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
