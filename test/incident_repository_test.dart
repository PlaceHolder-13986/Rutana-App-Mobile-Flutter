import 'package:flutter_test/flutter_test.dart';
import 'package:rutana_app_movil/iam/domain/user.dart';
import 'package:rutana_app_movil/routes/data/incident_repository.dart';
import 'package:rutana_app_movil/routes/domain/trip.dart';

User _user({
  int id = 1,
  String email = 'driver@example.com',
  String role = 'Driver',
  int organizationId = 7,
}) => User(
  id: id,
  fullName: 'Ana Flores',
  email: email,
  phone: '',
  company: 'Transporte',
  ruc: '12345678901',
  password: '',
  role: role,
  organizationId: organizationId,
);

Trip _trip() => Trip('route-1', '12345678901')
  ..name = 'Ruta norte'
  ..status = TripStatus.inProgress;

void main() {
  test(
    'incidents persist locally per organization and can be resolved',
    () async {
      final values = <String, String>{};
      final repository = IncidentRepository(
        readValue: (key) async => values[key],
        writeValue: (key, value) async => values[key] = value,
      );
      final actor = _user();
      final incident = await repository.report(
        actor,
        _trip(),
        TripIncident('Delay', 'Traffic on the highway', 'North depot'),
      );

      final loaded = await repository.list(actor);
      expect(loaded, hasLength(1));
      expect(loaded.single.id, incident.id);
      expect(loaded.single.routeName, 'Ruta norte');
      expect(loaded.single.reporterEmail, actor.email);
      expect(
        await repository.list(
          _user(id: 2, role: 'Administrator', organizationId: 8),
        ),
        isEmpty,
      );

      final resolved = await repository.resolve(
        _user(role: 'Administrator'),
        incident.id,
        'Route resumed.',
      );
      expect(resolved.isResolved, isTrue);
      expect(resolved.resolution, 'Route resumed.');
      expect((await repository.list(actor)).single.isResolved, isTrue);
    },
  );

  test('rejects empty or unsupported incident reports', () async {
    final repository = IncidentRepository(
      readValue: (_) async => null,
      writeValue: (_, _) async {},
    );

    await expectLater(
      repository.report(
        _user(),
        _trip(),
        TripIncident('Unknown', 'Description', null),
      ),
      throwsStateError,
    );
    await expectLater(
      repository.report(_user(), _trip(), TripIncident('Delay', '  ', null)),
      throwsStateError,
    );
  });
}
