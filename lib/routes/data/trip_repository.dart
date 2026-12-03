import '../../iam/domain/user.dart';
import '../../iam/domain/company_access.dart';
import '../../iam/data/company_members_repository.dart';
import '../../fleet/data/fleet_repository.dart';
import '../../shared/network/api_client.dart';
import '../domain/trip.dart';
import 'incident_repository.dart';
import 'client_location_repository.dart';

class TripRepository {
  TripRepository({ApiClient? apiClient})
    : _api = apiClient ?? ApiClient.instance;

  static final instance = TripRepository();
  final ApiClient _api;
  final Map<String, List<Trip>> _companies = {};

  String company(User u) => CompanyAccess.company(u);
  bool canPlan(User u) => CompanyAccess.canPlan(u);

  String _orgId(User u) {
    if (u.organizationId == null) {
      throw StateError(
        'La sesión no contiene organizationId. No se puede consultar la API de rutas.',
      );
    }
    return u.organizationId.toString();
  }

  static String _id(dynamic value) {
    if (value == null)
      throw const FormatException('La API devolvió un ID nulo.');
    return '$value';
  }

  static int _int(dynamic value, String field) {
    if (value is int) return value;
    final parsed = int.tryParse('$value');
    if (parsed == null)
      throw FormatException('La API devolvió $field inválido.');
    return parsed;
  }

  static DateTime? _date(dynamic value) {
    if (value == null || '$value'.trim().isEmpty) return null;
    return DateTime.tryParse('$value');
  }

  bool canOperate(User u, Trip t) =>
      t.company == company(u) &&
      (CompanyAccess.canManage(u) ||
          (CompanyAccess.role(u) == CompanyRole.driver &&
              _sameEmail(t.driver, u.email)));

  bool _sameEmail(String a, String b) =>
      CompanyAccess.email(a) == CompanyAccess.email(b);

  bool canView(User u, Trip t) =>
      t.company == company(u) &&
      (canPlan(u) ||
          canOperate(u, t) ||
          (CompanyAccess.role(u) == CompanyRole.helper &&
              (t.assignedTeam?.helpers.any((h) => _sameEmail(h, u.email)) ??
                  false)));

  bool canReportIncident(User u, Trip t) =>
      canView(u, t) &&
      t.status != TripStatus.draft &&
      t.status != TripStatus.completed;

  void check(User u, Trip t, {bool planning = false}) {
    if (company(u).isEmpty ||
        t.company != company(u) ||
        !(planning ? canPlan(u) : canOperate(u, t))) {
      throw StateError('You do not have permission for this route.');
    }
  }

  Future<void> _refreshCatalogs(User u) async {
    if (!canPlan(u)) return;
    await Future.wait([
      ClientLocationRepository.instance.load(u),
      CompanyMembersRepository.instance.refresh(u),
      _refreshFleet(u),
    ]);
  }

  Future<void> _refreshFleet(User u) async {
    await Future.wait([
      FleetRepository.instance.refreshVehicles(u),
      FleetRepository.instance.refreshCrews(u),
    ]);
  }

  Future<List<Trip>> list(User u) async {
    if (!CompanyAccess.canRead(u)) {
      throw StateError('No tienes acceso a esta empresa.');
    }
    await _refreshCatalogs(u);
    final orgId = _orgId(u);
    final draftJson = canPlan(u)
        ? await _api.getList(
            '/api/v1/organizations/$orgId/route-drafts',
            authenticated: true,
          )
        : <Map<String, dynamic>>[];
    final publishedJson = await _api.getList(
      '/api/v1/organizations/$orgId/routes',
      authenticated: true,
    );
    final trips = <Trip>[
      for (final json in draftJson) _mapResource(u, json, draft: true),
      for (final json in publishedJson) _mapResource(u, json, draft: false),
    ];
    _companies[company(u)] = trips;
    return trips.where((t) => canView(u, t)).toList();
  }

  Trip _mapResource(User u, Map<String, dynamic> json, {required bool draft}) {
    final trip = Trip(_id(json['id']), company(u));
    trip.name = json['name'] as String? ?? '';
    trip.origin = json['origin'] as String? ?? '';
    trip.routeType = json['routeType'] as String? ?? 'Reparto';
    trip.colorHex = json['colorCode'] as String? ?? '#003B70';
    trip.departure = _date(json['executionDate']);
    trip.status = draft
        ? TripStatus.draft
        : _publishedStatus(json['status'] as String?);
    trip.vehicleId = json['vehicleId'] == null ? null : _id(json['vehicleId']);
    trip.loaded = json['isLoaded'] as bool? ?? false;
    trip.dispatched = json['isDispatched'] as bool? ?? false;
    trip.pendingResolution = json['pendingResolution'] as String? ?? '';

    final vehicle = canPlan(u)
        ? FleetRepository.instance
              .vehicles(u)
              .where((v) => v.id == trip.vehicleId)
              .firstOrNull
        : null;
    trip.plate = vehicle?.plate ?? '';

    final teamJson =
        (json['teamMembers'] as List<dynamic>? ?? const <dynamic>[]);
    final memberIds = teamJson
        .whereType<Map>()
        .map((m) => _id(m['userId'] ?? m['id']))
        .toSet();
    final drivers = CompanyMembersRepository.instance.eligible(
      u,
      CompanyRole.driver,
    );
    final helpers = CompanyMembersRepository.instance.eligible(
      u,
      CompanyRole.helper,
    );
    final driverMember = drivers
        .where(
          (m) => m.userId != null && memberIds.contains(m.userId.toString()),
        )
        .firstOrNull;
    final currentUserIsAssigned =
        u.id != null && memberIds.contains(u.id.toString());
    final assignedDriver =
        driverMember?.email ??
        (CompanyAccess.role(u) == CompanyRole.driver && currentUserIsAssigned
            ? u.email
            : '');
    final assignedHelpers = <String>[
      ...helpers
          .where(
            (member) =>
                member.userId != null &&
                memberIds.contains(member.userId.toString()),
          )
          .map((member) => member.email),
      if (CompanyAccess.role(u) == CompanyRole.helper && currentUserIsAssigned)
        u.email,
    ];
    trip.driver = assignedDriver;
    if (assignedDriver.isNotEmpty || assignedHelpers.isNotEmpty) {
      trip.assignedTeam = Crew(
        'route-${trip.id}',
        company(u),
        'Equipo asignado',
        assignedDriver,
        assignedHelpers,
        true,
      );
    }

    final grouped = <String, List<Cargo>>{};
    final locationOrder = <String>[];
    for (final raw in json['deliveries'] as List<dynamic>? ?? const []) {
      if (raw is! Map) {
        throw const FormatException('La API devolvió una entrega inválida.');
      }
      final delivery = Map<String, dynamic>.from(raw);
      final locationId = _id(delivery['locationId']);
      if (!grouped.containsKey(locationId)) {
        grouped[locationId] = <Cargo>[];
        locationOrder.add(locationId);
      }
      grouped[locationId]!.add(
        Cargo(
          delivery['product'] as String? ?? '',
          _int(delivery['plannedQuantity'], 'plannedQuantity'),
          delivered: delivery['deliveredQuantity'] == null
              ? 0
              : _int(delivery['deliveredQuantity'], 'deliveredQuantity'),
          deliveryId: delivery['id'] == null ? null : _id(delivery['id']),
        ),
      );
    }

    trip.stops = locationOrder.map((locationId) {
      final location = ClientLocationRepository.instance
          .allSites(u)
          .where((s) => s.id == locationId)
          .firstOrNull;
      if (location != null) {
        return Stop.fromLocation(location, grouped[locationId]!)
          ..locationId = locationId;
      }
      return Stop(
        'Ubicación $locationId',
        '',
        '',
        grouped[locationId]!,
        locationId: locationId,
      );
    }).toList();
    return trip;
  }

  TripStatus _publishedStatus(String? status) {
    switch ((status ?? '').toLowerCase()) {
      case 'completed':
      case 'finished':
        return TripStatus.completed;
      case 'inprogress':
      case 'in_progress':
      case 'started':
        return TripStatus.inProgress;
      default:
        return TripStatus.published;
    }
  }

  Future<Trip> detail(User u, String id) async {
    final json = await _api.getJson('/api/v1/routes/$id', authenticated: true);
    await _refreshCatalogs(u);
    return _mapResource(u, json, draft: false);
  }

  List<Trip> assignments(User u, {String? plate, String? driver}) {
    if (!CompanyAccess.canRead(u)) {
      throw StateError('No tienes acceso a esta empresa.');
    }
    return (_companies[company(u)] ?? [])
        .where(
          (t) =>
              (CompanyAccess.role(u) != CompanyRole.helper || canView(u, t)) &&
              t.status != TripStatus.draft &&
              t.status != TripStatus.completed &&
              (plate == null ||
                  FleetRepository.normalizePlate(t.plate) ==
                      FleetRepository.normalizePlate(plate)) &&
              (driver == null || _sameEmail(t.driver, driver)),
        )
        .toList()
      ..sort(
        (a, b) => (a.departure ?? DateTime(2100)).compareTo(
          b.departure ?? DateTime(2100),
        ),
      );
  }

  Trip create(User u) {
    if (!canPlan(u) || company(u).isEmpty) {
      throw StateError('Planning permission required.');
    }
    final temp = Trip('', company(u));
    temp.name = 'Nueva ruta';
    temp.origin = '';
    temp.departure = null;
    return temp;
  }

  int? _memberId(User u, String email) {
    for (final role in [CompanyRole.driver, CompanyRole.helper]) {
      for (final member in CompanyMembersRepository.instance.eligible(
        u,
        role,
      )) {
        if (_sameEmail(member.email, email)) return member.userId;
      }
    }
    return null;
  }

  Map<String, dynamic> _saveBody(User u, Trip t) {
    if (t.name.trim().isEmpty ||
        t.origin.trim().isEmpty ||
        t.departure == null) {
      throw StateError('Provide name, origin and execution date.');
    }
    if (t.vehicleId == null) {
      throw StateError('Provide an enabled vehicle.');
    }
    final vehicle = FleetRepository.instance
        .vehicles(u)
        .where((v) => v.id == t.vehicleId && v.status == VehicleStatus.enabled)
        .firstOrNull;
    if (vehicle == null) throw StateError('Vehicle is not enabled.');
    t.vehicleId = vehicle.id;

    final teamEmails = <String>{};
    if (t.assignedTeam != null) {
      teamEmails.add(t.assignedTeam!.driver);
      teamEmails.addAll(t.assignedTeam!.helpers);
    }
    final selectedDriver = t.assignedTeam?.driver ?? t.driver;
    if (selectedDriver.isNotEmpty) teamEmails.add(selectedDriver);
    final teamMemberIds = <int>[
      for (final email in teamEmails)
        if (_memberId(u, email) case final id?) id,
    ];
    if (teamMemberIds.isEmpty) {
      throw StateError('Provide an assigned team or driver.');
    }

    final locationIds = <int>[];
    final deliveries = <Map<String, dynamic>>[];
    for (final stop in t.stops) {
      if (stop.locationId == null) {
        throw StateError('Select a CRM location for every stop.');
      }
      final locationId = int.tryParse(stop.locationId!);
      if (locationId == null) {
        throw StateError('CRM location IDs must be numeric.');
      }
      locationIds.add(locationId);
      for (final cargo in stop.cargo) {
        if (cargo.product.trim().isEmpty || cargo.planned <= 0) {
          throw StateError('Every cargo row needs a product and quantity.');
        }
        deliveries.add({
          'locationId': locationId,
          'product': cargo.product.trim(),
          'plannedQuantity': cargo.planned,
        });
      }
    }
    if (locationIds.isEmpty || deliveries.isEmpty) {
      throw StateError('Add at least one location and cargo delivery.');
    }

    return {
      'colorCode': t.colorHex,
      'vehicleId': int.parse(vehicle.id),
      'executionDate': t.departure!.toUtc().toIso8601String(),
      'locationIds': locationIds.toSet().toList(),
      'teamMemberIds': teamMemberIds,
      'name': t.name.trim(),
      'origin': t.origin.trim(),
      'routeType': t.routeType,
      'deliveries': deliveries,
    };
  }

  Future<Trip> save(User u, Trip t) async {
    check(u, t, planning: true);
    if (t.status != TripStatus.draft) {
      throw StateError('Only drafts can be edited.');
    }
    final body = _saveBody(u, t);
    var routeDraftId = t.id;
    if (t.id.isEmpty) {
      final created = await _api.postJson(
        '/api/v1/route-drafts',
        body: {
          'organizationId': int.parse(_orgId(u)),
          'colorCode': t.colorHex,
          'executionDate': t.departure!.toUtc().toIso8601String(),
          'name': t.name.trim(),
          'origin': t.origin.trim(),
          'routeType': t.routeType,
        },
        authenticated: true,
      );
      routeDraftId = _id(created['id']);
    }
    final saved = await _api.putJson(
      '/api/v1/route-drafts/$routeDraftId',
      body: body,
      authenticated: true,
    );
    final trip = _mapResource(u, saved, draft: true);
    final list = _companies.putIfAbsent(trip.company, () => []);
    final index = list.indexWhere((e) => e.id == trip.id);
    if (index < 0) {
      list.add(trip);
    } else {
      list[index] = trip;
    }
    return trip;
  }

  Future<Trip> publish(User u, Trip t) async {
    check(u, t, planning: true);
    if (t.status != TripStatus.draft) {
      throw StateError('Only drafts can be published.');
    }
    final saved = await save(u, t);
    final published = await _api.patchJson(
      '/api/v1/route-drafts/${saved.id}/status',
      body: {'status': 'published'},
      authenticated: true,
    );
    final trip = _mapResource(u, published, draft: false);
    trip.status = TripStatus.published;
    final companyTrips = _companies.putIfAbsent(company(u), () => []);
    companyTrips.removeWhere((item) => item.id == saved.id);
    companyTrips.add(trip);
    return trip;
  }

  Future<Trip> publishFromPlanning(User u, Trip t) => publish(u, t);

  Future<void> delete(User u, Trip t) async {
    check(u, t, planning: true);
    await _api.delete('/api/v1/route-drafts/${t.id}', authenticated: true);
    _companies[company(u)]?.removeWhere((e) => e.id == t.id);
  }

  Future<void> confirmLoad(User u, Trip t) async {
    check(u, t, planning: true);
    await _api.postJson(
      '/api/v1/routes/${t.id}/load-confirmation',
      authenticated: true,
    );
    t.loaded = true;
  }

  Future<void> dispatch(User u, Trip t) async {
    check(u, t, planning: true);
    await _api.postJson('/api/v1/routes/${t.id}/dispatch', authenticated: true);
    t.dispatched = true;
  }

  Future<void> start(User u, Trip t) async {
    check(u, t);
    await _api.postJson('/api/v1/routes/${t.id}/start', authenticated: true);
    t.status = TripStatus.inProgress;
  }

  Future<void> deliver(
    User u,
    Trip t,
    int index,
    DeliveryResult result,
    List<int> quantities,
    String reason,
  ) async {
    check(u, t);
    if (t.status != TripStatus.inProgress) {
      throw StateError('Start the trip first.');
    }
    final stop = t.stops[index];
    if (stop.result != null || quantities.length != stop.cargo.length) {
      throw StateError('Delivery already recorded.');
    }
    final planned = stop.cargo.fold(0, (a, c) => a + c.planned);
    final total = quantities.fold(0, (a, b) => a + b);
    if (quantities.any((q) => q < 0)) {
      throw StateError('Delivered quantity cannot be negative.');
    }
    if (result != DeliveryResult.completed && reason.trim().isEmpty) {
      throw StateError('Reason is required for partial or failed delivery.');
    }
    if (result == DeliveryResult.completed && total != planned) {
      throw StateError('Completed quantity must equal planned quantity.');
    }
    for (var i = 0; i < stop.cargo.length; i++) {
      final cargo = stop.cargo[i];
      if (cargo.deliveryId == null) {
        throw StateError('This route delivery has no API delivery ID.');
      }
      await _api.postJson(
        '/api/v1/routes/${t.id}/deliveries/${cargo.deliveryId}/result',
        body: {'deliveredQuantity': quantities[i], 'reason': reason.trim()},
        authenticated: true,
      );
      cargo.delivered = quantities[i];
    }
    stop.result = result;
    stop.reason = reason.trim();
  }

  Future<void> close(User u, Trip t, String resolution) async {
    check(u, t);
    if (t.status != TripStatus.inProgress ||
        t.stops.any((s) => s.result == null)) {
      throw StateError('Record all delivery results before closing.');
    }
    if (t.pending > 0 && resolution.trim().isEmpty) {
      throw StateError('Document pending cargo disposition.');
    }
    await _api.postJson(
      '/api/v1/routes/${t.id}/complete',
      body: {'pendingResolution': resolution.trim()},
      authenticated: true,
    );
    t.pendingResolution = resolution.trim();
    t.status = TripStatus.completed;
  }

  Future<void> returnToDraft(User u, Trip t) async {
    throw StateError(
      'The API does not expose a route return-to-draft operation.',
    );
  }

  Future<void> report(User u, Trip t, TripIncident incident) async {
    if (!canReportIncident(u, t)) {
      throw StateError('No tienes permiso para reportar en este viaje.');
    }
    final stored = await IncidentRepository.instance.report(u, t, incident);
    t.incidents.add(stored);
  }

  bool canAssignCrew(User u, Crew crew) =>
      crew.company == company(u) &&
      crew.active &&
      CompanyMembersRepository.instance.validStaff(
        u,
        crew.driver,
        CompanyRole.driver,
      ) &&
      crew.helpers.every(
        (h) => CompanyMembersRepository.instance.validStaff(
          u,
          h,
          CompanyRole.helper,
        ),
      );
}
