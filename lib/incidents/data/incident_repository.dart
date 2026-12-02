import 'package:flutter/foundation.dart';

import '../../iam/data/company_members_repository.dart';
import '../../iam/domain/company_access.dart';
import '../../iam/domain/company_member.dart';
import '../../iam/domain/user.dart';
import '../../routes/data/trip_repository.dart';
import '../../routes/domain/trip.dart';

typedef IncidentEntry = ({Trip trip, TripIncident incident, String code});

class IncidentRepository {
  IncidentRepository(this._trips, this._members);

  static final instance = IncidentRepository(
    TripRepository.instance,
    CompanyMembersRepository.instance,
  );

  final TripRepository _trips;
  final CompanyMembersRepository _members;
  final revision = ValueNotifier(0);
  int _sequence = 0;

  String newReportCode() => 'INC-${++_sequence}';

  bool canReport(User user, Trip trip) => _trips.canView(user, trip);

  Future<List<Trip>> trips(User user) => _trips.list(user);

  Future<List<IncidentEntry>> list(User user, {String? tripId}) async {
    final trips = await _trips.list(user);
    return [
      for (final trip in trips)
        if ((tripId == null || trip.id == tripId) && _trips.canView(user, trip))
          for (final (index, incident) in trip.incidents.indexed)
            (trip: trip, incident: incident, code: _code(trip, index)),
    ]..sort(
      (a, b) => (b.incident.reportedAt?.microsecondsSinceEpoch ?? 0).compareTo(
        a.incident.reportedAt?.microsecondsSinceEpoch ?? 0,
      ),
    );
  }

  String _code(Trip trip, int index) =>
      trip.incidents[index].id ?? 'INC-${trip.id}-H${index + 1}';

  String _author(User user) =>
      user.fullName.trim().isEmpty ? user.email : user.fullName;

  Future<String> report(
    User user, {
    required String code,
    required String tripId,
    int? stopId,
    required IncidentType type,
    required IncidentSeverity severity,
    required String description,
    required DateTime occurredAt,
    String location = '',
  }) async {
    final trips = await _trips.list(user);
    final trip = trips.where((t) => t.id == tripId).firstOrNull;
    if (trip == null || !canReport(user, trip)) {
      throw StateError('El viaje ya no está disponible para reportar.');
    }
    if (!RegExp(r'^INC-[0-9]+$').hasMatch(code)) {
      throw StateError('El identificador de la solicitud no es válido.');
    }
    final reportCode = 'INC-${trip.id}-${code.substring(4)}';
    final existing = trip.incidents
        .where((incident) => incident.id == reportCode)
        .firstOrNull;
    if (existing != null) {
      if (existing.authorEmail != CompanyAccess.email(user.email)) {
        throw StateError('El código del reporte ya está en uso.');
      }
      return reportCode;
    }
    final now = DateTime.now().toUtc();
    if (description.trim().isEmpty || occurredAt.isAfter(now)) {
      throw StateError('Indica una descripción y una fecha de suceso válida.');
    }
    final stop = trip.stops.where((s) => s.id == stopId).firstOrNull;
    if (stopId != null && stop == null) {
      throw StateError('Selecciona una parada que pertenezca al viaje.');
    }
    final author = _author(user);
    trip.incidents.add(
      TripIncident(
        type.label,
        description.trim(),
        stop?.site,
        id: reportCode,
        stopId: stop?.id,
        severity: severity,
        occurredAt: occurredAt.toUtc(),
        reportedAt: now,
        author: author,
        authorEmail: CompanyAccess.email(user.email),
        plate: trip.plate,
        driver: trip.driver,
        location: location.trim(),
        deliveryContext: stop == null || stop.result == null
            ? ''
            : [
                if (stop.result == DeliveryResult.failed) 'Entrega fallida',
                if (stop.reason.isNotEmpty) stop.reason,
                for (final cargo in stop.cargo)
                  '${cargo.product}: ${cargo.delivered}/${cargo.planned} entregadas, '
                      '${cargo.planned - cargo.delivered} pendientes',
              ].join('\n'),
        history: List.unmodifiable([
          IncidentEvent(IncidentAction.report, author, now),
        ]),
      ),
    );
    revision.value++;
    return reportCode;
  }

  Future<List<CompanyMember>> assignees(User user) async {
    await _members.refresh(user);
    if (!CompanyAccess.canPlan(user)) {
      throw StateError('No tienes permiso para asignar responsables.');
    }
    return [
      for (final role in CompanyRole.values) ..._members.eligible(user, role),
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<void> followUp(
    User user, {
    required String tripId,
    required String code,
    required IncidentAction action,
    String comment = '',
    String? assigneeEmail,
  }) async {
    final candidates = action == IncidentAction.assign
        ? await assignees(user)
        : null;
    final trips = await _trips.list(user);
    if (!CompanyAccess.canPlan(user)) {
      throw StateError('No tienes permiso para gestionar incidencias.');
    }
    final trip = trips.where((t) => t.id == tripId).firstOrNull;
    if (trip == null || !_trips.canView(user, trip)) {
      throw StateError('La incidencia no está disponible.');
    }
    final index = trip.incidents.indexed
        .where((entry) => _code(trip, entry.$1) == code)
        .firstOrNull
        ?.$1;
    if (index == null) {
      throw StateError('La incidencia no está disponible.');
    }
    final incident = trip.incidents[index];
    final next = switch ((incident.status, action)) {
      (IncidentStatus.reported, IncidentAction.start) =>
        IncidentStatus.attending,
      (IncidentStatus.attending, IncidentAction.resolve) =>
        IncidentStatus.resolved,
      (IncidentStatus.resolved, IncidentAction.reopen) =>
        IncidentStatus.attending,
      (_, IncidentAction.comment) => incident.status,
      (_, IncidentAction.assign)
          when incident.status != IncidentStatus.resolved =>
        incident.status,
      _ => throw StateError('La acción no corresponde al estado actual.'),
    };
    final note = comment.trim();
    if ((action == IncidentAction.resolve ||
            action == IncidentAction.reopen ||
            action == IncidentAction.comment) &&
        note.isEmpty) {
      throw StateError('Completa el comentario, solución o motivo.');
    }
    final assignee = candidates
        ?.where(
          (m) =>
              m.email == assigneeEmail &&
              _members
                  .eligible(user, m.role)
                  .any((active) => active.email == m.email),
        )
        .firstOrNull;
    if (action == IncidentAction.assign && assignee == null) {
      throw StateError('Selecciona un miembro activo de la empresa.');
    }
    trip.incidents[index] = incident.followUp(
      IncidentEvent(
        action,
        _author(user),
        DateTime.now().toUtc(),
        comment: assignee == null
            ? note
            : '${assignee.name} · ${assignee.email}',
      ),
      next,
      email: assignee?.email,
      name: assignee?.name,
    );
    revision.value++;
  }
}
