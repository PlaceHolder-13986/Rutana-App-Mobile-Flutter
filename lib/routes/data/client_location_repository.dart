import '../../clients/domain/client.dart';
import '../../iam/domain/company_access.dart';
import '../../iam/domain/user.dart';
import '../../shared/network/api_client.dart';
import '../domain/client_location.dart';

class ClientLocationRepository {
  ClientLocationRepository({ApiClient? apiClient})
      : _apiClient = apiClient ?? ApiClient.instance;

  static final instance = ClientLocationRepository();
  final ApiClient _apiClient;
  final _companies = <String, _CompanyCatalog>{};

  static String company(User user) => CompanyAccess.company(user);

  bool canEdit(User? user) => CompanyAccess.canManage(user);

  _CompanyCatalog _catalog(User? user, {bool write = false}) {
    if (user == null ||
        company(user).isEmpty ||
        (!CompanyAccess.canRead(user) ||
            CompanyAccess.role(user) == CompanyRole.helper) ||
        (write && !canEdit(user))) {
      throw StateError('No tienes permiso para acceder al catálogo.');
    }
    return _companies.putIfAbsent(company(user), _CompanyCatalog.new);
  }

  Future<List<Client>> load(User? user) async {
    final catalog = _catalog(user);
    final clientsJson = await _apiClient.getList(
      '/api/v1/clients',
      authenticated: true,
    );
    final refreshedClients = <String, Client>{};
    for (final json in clientsJson) {
      final client = _clientFromJson(json);
      refreshedClients[client.id] = client;
    }

    final refreshedSites = <String, ClientLocation>{};
    final refreshedProximities = <String, String>{};
    await Future.wait(
      refreshedClients.values.map((client) async {
        final response = await _apiClient.getList(
          '/api/v1/locations?clientId=${Uri.encodeQueryComponent(_backendId(client.id).toString())}',
          authenticated: true,
        );
        for (final json in response) {
          final site = _siteFromJson(json, refreshedClients);
          refreshedSites[site.id] = site;
          refreshedProximities[site.id] = _proximityFromJson(json);
        }
      }),
    );

    catalog.clients
      ..clear()
      ..addAll(refreshedClients);
    catalog.sites
      ..clear()
      ..addAll(refreshedSites);
    catalog.proximities
      ..clear()
      ..addAll(refreshedProximities);
    return clients(user);
  }

  List<Client> clients(User? user) =>
      List.unmodifiable(_catalog(user).clients.values);

  Client client(User user, String id) =>
      _catalog(user).clients[id] ??
          (throw StateError('Cliente no encontrado.'));

  List<ClientLocation> sites(User user, String clientId) => List.unmodifiable(
    _catalog(user).sites.values.where((s) => s.clientId == clientId),
  );

  List<ClientLocation> allSites(User user) =>
      List.unmodifiable(_catalog(user).sites.values);

  bool hasRuc(User user, String ruc, {String? exceptId}) =>
      clients(user).any((c) => c.ruc == ruc.trim() && c.id != exceptId);

  Future<Client> saveClient(
      User user, {
        String? id,
        required String legalName,
        required String ruc,
        String tradeName = '',
        String contact = '',
        String phone = '',
        String email = '',
        String notes = '',
      }) async {
    final catalog = _catalog(user, write: true);
    final previous = id == null ? null : client(user, id);
    if (legalName.trim().isEmpty ||
        !rucPattern.hasMatch(ruc.trim()) ||
        (email.trim().isNotEmpty && !emailPattern.hasMatch(email.trim()))) {
      throw StateError('Revisa el nombre, el formato del RUC y el correo.');
    }
    if (hasRuc(user, ruc, exceptId: id)) {
      throw StateError('Este RUC ya está registrado en tu empresa.');
    }

    final body = <String, dynamic>{
      'ruc': ruc.trim(),
      'tradeName': tradeName.trim(),
      'contact': contact.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'notes': notes.trim(),
    };
    final Map<String, dynamic> response;
    if (previous == null) {
      response = await _apiClient.postJson(
        '/api/v1/clients',
        body: {
          if (user.organizationId != null)
            'organizationId': user.organizationId,
          'companyName': legalName.trim(),
          ...body,
        },
        authenticated: true,
      );
    } else {
      response = await _apiClient.putJson(
        '/api/v1/clients/${_backendId(previous.id)}',
        body: {
          'id': _backendId(previous.id),
          'name': legalName.trim(),
          'isActive': previous.active,
          ...body,
        },
        authenticated: true,
      );
    }

    final saved = _clientFromJson(response);
    catalog.clients[saved.id] = saved;
    if (previous != null && previous.id != saved.id) {
      catalog.clients.remove(previous.id);
    }
    if (previous != null && previous.legalName != saved.legalName) {
      catalog.sites.updateAll(
            (_, site) => site.clientId == saved.id
            ? site.withClientName(saved.legalName)
            : site,
      );
    }
    return saved;
  }

  Future<void> setActive(User user, String id, bool active) async {
    final catalog = _catalog(user, write: true);
    final c = client(user, id);
    await _apiClient.patchJson(
      '/api/v1/clients/${_backendId(id)}/status',
      body: {'isActive': active},
      authenticated: true,
    );
    catalog.clients[id] = Client(
      id: c.id,
      legalName: c.legalName,
      ruc: c.ruc,
      tradeName: c.tradeName,
      contact: c.contact,
      phone: c.phone,
      email: c.email,
      notes: c.notes,
      active: active,
    );
  }

  Future<ClientLocation> saveSite(
      User user,
      String clientId, {
        String? id,
        required String name,
        required String address,
        String department = '',
        String province = '',
        String district = '',
        String reference = '',
        String contact = '',
        String phone = '',
        double? latitude,
        double? longitude,
        bool active = true,
      }) async {
    final catalog = _catalog(user, write: true);
    client(user, clientId);
    final previous = id == null ? null : catalog.sites[id];
    if (id != null && previous?.clientId != clientId) {
      throw StateError('Sede no encontrada para este cliente.');
    }
    if (name.trim().isEmpty ||
        address.trim().isEmpty ||
        (latitude == null) != (longitude == null) ||
        (latitude != null && !validCoordinate(latitude, 90)) ||
        (longitude != null && !validCoordinate(longitude, 180))) {
      throw StateError('Revisa el nombre, la dirección y las coordenadas.');
    }

    final proximity = id == null ? 'close' : catalog.proximities[id] ?? 'close';
    final body = <String, dynamic>{
      'clientId': _backendId(clientId),
      'name': name.trim(),
      'address': address.trim(),
      'latitude': latitude,
      'longitude': longitude,
      'proximity': proximity,
      'isActive': active,
      'department': department.trim(),
      'province': province.trim(),
      'district': district.trim(),
      'reference': reference.trim(),
      'contact': contact.trim(),
      'phone': phone.trim(),
    };
    final response = id == null
        ? await _apiClient.postJson(
      '/api/v1/locations',
      body: body,
      authenticated: true,
    )
        : await _apiClient.putJson(
      '/api/v1/locations/${_backendId(id)}',
      body: {'id': _backendId(id), ...body},
      authenticated: true,
    );
    final saved = _siteFromJson(response, catalog.clients);
    catalog.sites[saved.id] = saved;
    catalog.proximities[saved.id] = _proximityFromJson(response);
    if (id != null && saved.id != id) {
      catalog.sites.remove(id);
      catalog.proximities.remove(id);
    }
    return saved;
  }

  String? inactiveReason(User user, ClientLocation snapshot) {
    if (snapshot.clientId == null ||
        CompanyAccess.role(user) == CompanyRole.helper) {
      return null;
    }
    final catalog = _catalog(user);
    final owner = catalog.clients[snapshot.clientId];
    if (owner == null || !owner.active) {
      return 'Cliente inactivo o no disponible';
    }
    final site = catalog.sites[snapshot.id];
    if (site == null || site.clientId != owner.id || !site.isActive) {
      return 'Sede inactiva o no disponible';
    }
    return null;
  }

  static final rucPattern = RegExp(r'^\d{11}$');
  static final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  static bool validCoordinate(double value, double limit) =>
      value.isFinite && value.abs() <= limit;

  static Client _clientFromJson(Map<String, dynamic> json) => Client(
    id: _stringId(json['id'], 'id'),
    legalName: _stringValue(json['name']),
    ruc: _stringValue(json['ruc']),
    tradeName: _stringValue(json['tradeName']),
    contact: _stringValue(json['contact']),
    phone: _stringValue(json['phone']),
    email: _stringValue(json['email']),
    notes: _stringValue(json['notes']),
    active: json['isActive'] as bool? ?? true,
  );

  static ClientLocation _siteFromJson(
      Map<String, dynamic> json,
      Map<String, Client> clients,
      ) {
    final id = _stringId(json['id'], 'id');
    final clientId = _stringId(json['clientId'], 'clientId');
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    return ClientLocation(
      id: id,
      clientId: clientId,
      clientName: clients[clientId]?.legalName ?? '',
      siteName: _stringValue(json['name']),
      address: _stringValue(json['address']),
      department: _stringValue(json['department']),
      province: _stringValue(json['province']),
      district: _stringValue(json['district']),
      reference: _stringValue(json['reference']),
      contact: _stringValue(json['contact']),
      phone: _stringValue(json['phone']),
      latitude: latitude is num ? latitude.toDouble() : null,
      longitude: longitude is num ? longitude.toDouble() : null,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  static String _proximityFromJson(Map<String, dynamic> json) {
    final value = _stringValue(json['proximity']).toLowerCase();
    return const {'close', 'mid', 'far'}.contains(value) ? value : 'close';
  }

  static String _stringId(Object? value, String field) {
    final id = _integerValue(value, field);
    return id.toString();
  }

  static int _backendId(String id) => _integerValue(id, 'id');

  static int _integerValue(Object? value, String field) {
    if (value is int) return value;
    if (value is num && value.isFinite && value == value.roundToDouble()) {
      return value.toInt();
    }
    if (value is String) {
      final parsed = int.tryParse(value);
      if (parsed != null) return parsed;
    }
    throw FormatException('La API devolvió un $field inválido.');
  }

  static String _stringValue(Object? value) => value?.toString() ?? '';
}

class _CompanyCatalog {
  final clients = <String, Client>{};
  final sites = <String, ClientLocation>{};
  final proximities = <String, String>{};
}
