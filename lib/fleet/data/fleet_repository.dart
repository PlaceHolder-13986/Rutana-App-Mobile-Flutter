import '../../iam/data/company_members_repository.dart';
import '../../iam/data/user_repository.dart';
import '../../iam/domain/company_access.dart';
import '../../iam/domain/user.dart';
import '../../routes/data/trip_repository.dart';
import '../../shared/network/api_client.dart';

enum VehicleStatus { enabled, maintenance, inactive }

String vehicleStatusLabel(VehicleStatus s) =>
    ['Habilitado', 'En mantenimiento', 'Inactivo'][s.index];

class Vehicle {
  final String id, company, plate, type, brand, model;
  final double capacity;
  final VehicleStatus status;
  const Vehicle(
      this.id,
      this.company,
      this.plate,
      this.type,
      this.brand,
      this.model,
      this.capacity,
      this.status,
      );
}

class Crew {
  final String id, company, name, driver;
  final List<String> helpers;
  final bool active;
  Crew(
      this.id,
      this.company,
      this.name,
      this.driver,
      List<String> helpers,
      this.active,
      ) : helpers = List.unmodifiable(helpers);
}

class FleetRepository {
  static final instance = FleetRepository();
  final Map<String, List<Vehicle>> _vehicles = {};
  final Map<String, List<Crew>> _crews = {};

  static String company(User u) => CompanyAccess.company(u);
  static String normalizePlate(String value) =>
      value.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  bool canEdit(User u) => CompanyAccess.canManage(u);

  void check(User u, {bool edit = false}) {
    if (!CompanyAccess.canRead(u) ||
        CompanyAccess.role(u) == CompanyRole.helper ||
        (edit && !canEdit(u))) {
      throw StateError('No tiene permisos para esta operación.');
    }
    if (company(u).isEmpty) {
      throw StateError('La sesión no tiene una empresa.');
    }
  }

  List<Vehicle> vehicles(User u) {
    check(u);
    return List.unmodifiable(_vehicles[company(u)] ?? const <Vehicle>[]);
  }

  List<Crew> crews(User u) {
    check(u);
    return List.unmodifiable(_crews[company(u)] ?? const <Crew>[]);
  }

  Future<void> refreshVehicles(User u) async {
    check(u);
    final payload = await ApiClient.instance.getList(
      'api/v1/vehicles',
      authenticated: true,
    );
    final items = payload.map((item) => _vehicleFromJson(u, item)).toList();
    _vehicles[company(u)] = items;
  }

  Future<void> refreshCrews(User u) async {
    check(u);
    final accounts = await UserRepository().usersForCompany(u);
    final emailById = <String, String>{};
    for (final account in accounts) {
      if (account.id != null && CompanyAccess.company(account) == company(u)) {
        emailById['${account.id}'] = CompanyAccess.email(account.email);
      }
    }
    final payload = await ApiClient.instance.getList(
      'api/v1/teams',
      authenticated: true,
    );
    final items = payload
        .map((item) => _crewFromJson(u, item, emailById))
        .toList();
    _crews[company(u)] = items;
  }

  Future<Vehicle> saveVehicle(
      User u, {
        String? id,
        required String plate,
        required String type,
        required String brand,
        required String model,
        required double capacity,
        required VehicleStatus status,
      }) async {
    check(u, edit: true);
    final list = vehicles(u);
    final normalized = normalizePlate(plate);
    if (normalized.isEmpty ||
        type.trim().isEmpty ||
        brand.trim().isEmpty ||
        model.trim().isEmpty ||
        !capacity.isFinite ||
        capacity <= 0) {
      throw StateError(
        'Complete los campos y use una capacidad mayor que cero.',
      );
    }
    if (list.any((v) => v.id != id && normalizePlate(v.plate) == normalized)) {
      throw StateError('La placa ya está registrada en esta empresa.');
    }
    for (final old in list.where((v) => v.id == id)) {
      final trips = TripRepository.instance.assignments(u, plate: old.plate);
      if (trips.isNotEmpty &&
          (old.status != status || normalizePlate(old.plate) != normalized)) {
        throw StateError(
          'El coordinador debe atender primero el viaje ${trips.first.id} · ${trips.first.name}.',
        );
      }
    }

    final organizationId = u.organizationId;
    if (organizationId == null) {
      throw StateError('La sesión no tiene un identificador de organización.');
    }
    final profile = <String, dynamic>{
      'plate': normalized,
      'capacityKg': capacity,
      'type': type.trim(),
      'brand': brand.trim(),
      'model': model.trim(),
    };

    late Map<String, dynamic> response;
    if (id == null) {
      response = await ApiClient.instance.postJson(
        'api/v1/vehicles',
        authenticated: true,
        body: {'organizationId': organizationId, ...profile},
      );
    } else {
      response = await ApiClient.instance.putJson(
        'api/v1/vehicles/${Uri.encodeComponent(id)}',
        authenticated: true,
        body: profile,
      );
    }

    var vehicleId = _stringValue(response['id']) ?? id;
    if (vehicleId == null) {
      await refreshVehicles(u);
      vehicleId = vehicles(u)
          .where((vehicle) => vehicle.plate == normalized)
          .firstOrNull
          ?.id;
    }
    if (vehicleId == null) {
      throw const FormatException('La API no devolvió el vehículo creado.');
    }
    await ApiClient.instance.patchJson(
      'api/v1/vehicles/${Uri.encodeComponent(vehicleId)}/state',
      authenticated: true,
      body: {'state': status.name},
    );
    await refreshVehicles(u);
    final saved =
        vehicles(u).where((v) => v.id == vehicleId).firstOrNull ??
            vehicles(u).where((v) => v.plate == normalized).firstOrNull;
    if (saved == null) {
      throw const FormatException('La API no devolvió el vehículo guardado.');
    }
    return saved;
  }

  Future<Crew> saveCrew(
      User u, {
        String? id,
        required String name,
        required String driver,
        required List<String> helpers,
        required bool active,
        required Set<String> drivers,
        required Set<String> helperOptions,
      }) async {
    check(u, edit: true);
    final normalizedDriver = CompanyAccess.email(driver);
    final normalizedHelpers = helpers.map(CompanyAccess.email).toList();
    if (name.trim().isEmpty ||
        !CompanyMembersRepository.instance.validStaff(
          u,
          normalizedDriver,
          CompanyRole.driver,
        ) ||
        normalizedHelpers.any(
              (h) => !CompanyMembersRepository.instance.validStaff(
            u,
            h,
            CompanyRole.helper,
          ),
        ) ||
        !drivers.map(CompanyAccess.email).contains(normalizedDriver) ||
        normalizedHelpers.any(
              (h) => !helperOptions.map(CompanyAccess.email).contains(h),
        ) ||
        {normalizedDriver, ...normalizedHelpers}.length !=
            normalizedHelpers.length + 1) {
      throw StateError(
        'Indique nombre y conductor válidos, sin repetir personas.',
      );
    }

    final accounts = await UserRepository().usersForCompany(u);
    final userByEmail = <String, User>{};
    final emailById = <String, String>{};
    for (final account in accounts) {
      if (account.id != null && CompanyAccess.company(account) == company(u)) {
        final email = CompanyAccess.email(account.email);
        userByEmail[email] = account;
        emailById['${account.id}'] = email;
      }
    }
    final driverAccount = userByEmail[normalizedDriver];
    final helperAccounts = normalizedHelpers
        .map((email) => userByEmail[email])
        .toList();
    if (driverAccount?.id == null ||
        CompanyRole.fromCode(driverAccount!.role) != CompanyRole.driver ||
        !driverAccount.isActive ||
        helperAccounts.any(
              (account) =>
          account == null ||
              account.id == null ||
              CompanyRole.fromCode(account.role) != CompanyRole.helper ||
              !account.isActive,
        )) {
      throw StateError(
        'El conductor y los ayudantes deben ser cuentas activas de la empresa con el rol correcto.',
      );
    }

    final body = <String, dynamic>{
      'name': name.trim(),
      'driverUserId': driverAccount.id,
      'helperUserIds': helperAccounts.map((account) => account!.id).toList(),
      'isActive': active,
    };
    final response = id == null
        ? await ApiClient.instance.postJson(
      'api/v1/teams',
      authenticated: true,
      body: body,
    )
        : await ApiClient.instance.putJson(
      'api/v1/teams/${Uri.encodeComponent(id)}',
      authenticated: true,
      body: body,
    );
    final teamId = _stringValue(response['id']) ?? id;

    await refreshCrews(u);
    final saved =
        crews(u).where((crew) => crew.id == teamId).firstOrNull ??
            crews(u)
                .where(
                  (crew) =>
              crew.name == name.trim() &&
                  crew.driver == normalizedDriver &&
                  crew.helpers.toSet().containsAll(normalizedHelpers) &&
                  normalizedHelpers.toSet().containsAll(crew.helpers),
            )
                .firstOrNull;
    if (saved == null) {
      throw const FormatException('La API no devolvió el equipo guardado.');
    }
    return saved;
  }

  Vehicle _vehicleFromJson(User u, Map<String, dynamic> json) {
    final id = _stringValue(json['id']);
    final state = (json['state'] as String? ?? '').toLowerCase();
    final status = switch (state) {
      'enabled' => VehicleStatus.enabled,
      'maintenance' => VehicleStatus.maintenance,
      'inactive' || 'disabled' => VehicleStatus.inactive,
      _ => throw FormatException('Estado de vehículo no reconocido: $state.'),
    };
    if (id == null) throw const FormatException('El vehículo no tiene id.');
    return Vehicle(
      id,
      company(u),
      json['plate'] as String? ?? '',
      json['type'] as String? ?? '',
      json['brand'] as String? ?? '',
      json['model'] as String? ?? '',
      _doubleValue(json['capacityKg'], 'capacityKg'),
      status,
    );
  }

  Crew _crewFromJson(
      User u,
      Map<String, dynamic> json,
      Map<String, String> emailById,
      ) {
    final id = _stringValue(json['id']);
    final driverId = _stringValue(json['driverUserId']);
    final helperIds = json['helperUserIds'];
    if (id == null || driverId == null || helperIds is! List) {
      throw const FormatException('La API devolvió un equipo incompleto.');
    }
    String emailFor(String userId) {
      final email = emailById[userId];
      if (email == null) {
        throw FormatException(
          'No se encontró el correo de la cuenta $userId en la empresa.',
        );
      }
      return email;
    }

    return Crew(
      id,
      company(u),
      json['name'] as String? ?? '',
      emailFor(driverId),
      helperIds.map((value) {
        final helperId = _stringValue(value);
        if (helperId == null) {
          throw const FormatException('La API devolvió un ayudante inválido.');
        }
        return emailFor(helperId);
      }).toList(),
      json['isActive'] as bool? ?? false,
    );
  }

  static String? _stringValue(Object? value) => value?.toString();

  static double _doubleValue(Object? value, String field) {
    final result = value is num ? value.toDouble() : double.tryParse('$value');
    if (result == null || !result.isFinite) {
      throw FormatException('La API devolvió un valor inválido para $field.');
    }
    return result;
  }
}
