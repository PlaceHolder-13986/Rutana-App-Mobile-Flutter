import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../iam/domain/company_access.dart';
import '../../iam/domain/user.dart';
import '../domain/trip.dart';

class IncidentRepository {
  IncidentRepository({
    FlutterSecureStorage? storage,
    Future<String?> Function(String key)? readValue,
    Future<void> Function(String key, String value)? writeValue,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _readValue = readValue,
       _writeValue = writeValue {
    if ((readValue == null) != (writeValue == null)) {
      throw ArgumentError('Provide both storage callbacks or neither.');
    }
  }

  static final instance = IncidentRepository();
  static const _prefix = 'rutana.incidents.v1.';
  static const types = ['Delay', 'Damage', 'Breakdown', 'Other'];

  final FlutterSecureStorage _storage;
  final Future<String?> Function(String key)? _readValue;
  final Future<void> Function(String key, String value)? _writeValue;

  String _key(User user) {
    final organization = user.organizationId?.toString();
    final company = organization == null || organization.isEmpty
        ? CompanyAccess.company(user)
        : organization;
    if (company.isEmpty) throw StateError('La sesión no tiene una empresa.');
    return '$_prefix${Uri.encodeComponent(company)}';
  }

  Future<List<TripIncident>> list(User user) async {
    final key = _key(user);
    final raw = _readValue == null
        ? await _storage.read(key: key)
        : await _readValue(key);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) {
      throw const FormatException(
        'El registro local de incidencias es inválido.',
      );
    }
    return decoded.map((item) {
      if (item is! Map) {
        throw const FormatException('La incidencia almacenada es inválida.');
      }
      return _fromJson(Map<String, dynamic>.from(item));
    }).toList();
  }

  Future<TripIncident> report(
    User user,
    Trip trip,
    TripIncident incident,
  ) async {
    if (trip.id.isEmpty ||
        incident.description.trim().isEmpty ||
        !types.contains(incident.type)) {
      throw StateError('Completa el tipo y la descripción de la incidencia.');
    }
    final incidentId =
        'inc-${DateTime.now().microsecondsSinceEpoch}-${user.id ?? 0}';
    final recorded = TripIncident(
      incident.type,
      incident.description.trim(),
      incident.stop?.trim().isEmpty == true ? null : incident.stop?.trim(),
      id: incidentId,
      reporterName: user.fullName,
      reporterEmail: CompanyAccess.email(user.email),
      routeId: trip.id,
      routeName: trip.name,
      reportedAt: DateTime.now().toUtc(),
    );
    final entries = await list(user);
    entries.add(recorded);
    await _write(user, entries);
    return recorded;
  }

  Future<TripIncident> resolve(
    User user,
    String incidentId,
    String resolution,
  ) async {
    if (!CompanyAccess.canPlan(user)) {
      throw StateError(
        'Solo un coordinador o administrador puede resolver incidencias.',
      );
    }
    final cleanResolution = resolution.trim();
    if (cleanResolution.isEmpty) {
      throw StateError('Describe cómo se resolvió la incidencia.');
    }
    final entries = await list(user);
    final index = entries.indexWhere((incident) => incident.id == incidentId);
    if (index < 0) throw StateError('No se encontró la incidencia.');
    if (entries[index].isResolved) {
      throw StateError('La incidencia ya fue resuelta.');
    }
    final updated = entries[index].copyWith(
      resolution: cleanResolution,
      resolvedBy: user.email,
    );
    entries[index] = updated;
    await _write(user, entries);
    return updated;
  }

  Future<void> _write(User user, List<TripIncident> incidents) async {
    final key = _key(user);
    final value = jsonEncode(incidents.map(_toJson).toList());
    if (_writeValue == null) {
      await _storage.write(key: key, value: value);
    } else {
      await _writeValue(key, value);
    }
  }

  Map<String, dynamic> _toJson(TripIncident incident) => {
    'id': incident.id,
    'type': incident.type,
    'description': incident.description,
    'stop': incident.stop,
    'reporterName': incident.reporterName,
    'reporterEmail': incident.reporterEmail,
    'routeId': incident.routeId,
    'routeName': incident.routeName,
    'reportedAt': incident.reportedAt.toIso8601String(),
    'resolution': incident.resolution,
    'resolvedBy': incident.resolvedBy,
  };

  TripIncident _fromJson(Map<String, dynamic> json) {
    final reportedAt = DateTime.tryParse(json['reportedAt'] as String? ?? '');
    if (reportedAt == null) {
      throw const FormatException(
        'La fecha de incidencia almacenada es inválida.',
      );
    }
    return TripIncident(
      json['type'] as String? ?? '',
      json['description'] as String? ?? '',
      json['stop'] as String?,
      id: json['id'] as String? ?? '',
      reporterName: json['reporterName'] as String? ?? '',
      reporterEmail: json['reporterEmail'] as String? ?? '',
      routeId: json['routeId'] as String? ?? '',
      routeName: json['routeName'] as String? ?? '',
      reportedAt: reportedAt,
      resolution: json['resolution'] as String?,
      resolvedBy: json['resolvedBy'] as String?,
    );
  }
}
