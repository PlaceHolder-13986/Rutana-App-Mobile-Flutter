import 'package:flutter/material.dart';

import '../../iam/data/company_members_repository.dart';
import '../../iam/domain/company_access.dart';
import '../../iam/domain/company_member.dart';
import '../../iam/domain/user.dart';
import '../../routes/domain/trip.dart';
import '../../shared/widgets/rutana_app_bar.dart';
import '../data/incident_repository.dart';
import 'incident_form.dart';

class IncidentBadges extends StatelessWidget {
  const IncidentBadges({super.key, required this.incident});
  final TripIncident incident;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (incident.status) {
      IncidentStatus.reported => Colors.blue.shade800,
      IncidentStatus.attending => Colors.orange.shade900,
      IncidentStatus.resolved => Colors.green.shade800,
    };
    final severityColor = switch (incident.severity) {
      IncidentSeverity.high => Colors.red.shade800,
      IncidentSeverity.medium => Colors.orange.shade900,
      IncidentSeverity.low => Colors.green.shade800,
      null => Colors.grey.shade700,
    };
    return Wrap(
      spacing: 8,
      children: [
        Chip(
          label: Text(incident.status.label),
          avatar: Icon(Icons.circle, size: 12, color: statusColor),
        ),
        Chip(
          label: Text(incident.severity?.label ?? 'Gravedad sin registro'),
          avatar: Icon(Icons.flag_outlined, size: 16, color: severityColor),
        ),
      ],
    );
  }
}

class IncidentDetail extends StatefulWidget {
  const IncidentDetail({
    super.key,
    required this.user,
    required this.tripId,
    required this.code,
    this.openTrip,
  });

  final User user;
  final String tripId, code;
  final void Function(BuildContext, User, Trip)? openTrip;

  @override
  State<IncidentDetail> createState() => _IncidentDetailState();
}

class _IncidentDetailState extends State<IncidentDetail> {
  final _repo = IncidentRepository.instance;
  late Future<IncidentEntry> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
    _repo.revision.addListener(_reload);
    CompanyMembersRepository.instance.revision.addListener(_reload);
  }

  @override
  void dispose() {
    _repo.revision.removeListener(_reload);
    CompanyMembersRepository.instance.revision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    final next = _load();
    setState(() {
      _data = next;
    });
  }

  Future<IncidentEntry> _load() async {
    final entries = await _repo.list(widget.user, tripId: widget.tripId);
    return entries.where((e) => e.code == widget.code).firstOrNull ??
        (throw StateError('La incidencia no está disponible.'));
  }

  void _action(IncidentAction action, String title, {String? field}) {
    showDialog<void>(
      context: context,
      builder: (_) => _FollowUpDialog(
        user: widget.user,
        tripId: widget.tripId,
        code: widget.code,
        action: action,
        title: title,
        field: field,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: RutanaAppBar(title: widget.code),
    body: FutureBuilder(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${snapshot.error}'),
                TextButton(onPressed: _reload, child: const Text('Reintentar')),
              ],
            ),
          );
        }
        final entry = snapshot.requireData;
        final incident = entry.incident;
        final trip = entry.trip;
        final canManage = CompanyAccess.canPlan(widget.user);
        final plate = incident.plate ?? trip.plate;
        final driver = incident.driver ?? trip.driver;
        final linkedStop = trip.stops
            .where((stop) => incident.stopId == stop.id)
            .firstOrNull;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      incident.typeLabel,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    IncidentBadges(incident: incident),
                    const SizedBox(height: 8),
                    Text(incident.description),
                    const SizedBox(height: 12),
                    Text(
                      'Suceso: ${incidentDate(context, incident.occurredAt)}',
                    ),
                    Text(
                      'Reporte: ${incidentDate(context, incident.reportedAt)}',
                    ),
                    Text('Reportó: ${incident.author ?? 'Sin registro'}'),
                    Text('Viaje: ${trip.id} · ${trip.name}'),
                    if (plate.isNotEmpty) Text('Vehículo: $plate'),
                    if (driver.isNotEmpty) Text('Conductor: $driver'),
                    if (incident.stop case final stop?) Text('Parada: $stop'),
                    if (incident.location.isNotEmpty)
                      Text('Ubicación: ${incident.location}')
                    else if (linkedStop != null &&
                        linkedStop.address.isNotEmpty)
                      Text('Dirección de la parada: ${linkedStop.address}'),
                    if (incident.deliveryContext.isNotEmpty)
                      Text(incident.deliveryContext),
                    if (incident.assigneeName case final name?)
                      Text('Responsable: $name · ${incident.assigneeEmail}'),
                    if (widget.openTrip case final open?)
                      TextButton(
                        onPressed: () => open(context, widget.user, trip),
                        child: const Text('Abrir viaje'),
                      ),
                  ],
                ),
              ),
            ),
            if (canManage)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (incident.status != IncidentStatus.resolved)
                    OutlinedButton(
                      onPressed: () =>
                          _action(IncidentAction.assign, 'Asignar responsable'),
                      child: const Text('Asignar responsable'),
                    ),
                  if (incident.status == IncidentStatus.reported)
                    FilledButton(
                      onPressed: () =>
                          _action(IncidentAction.start, 'Iniciar atención'),
                      child: const Text('Iniciar atención'),
                    ),
                  OutlinedButton(
                    onPressed: () => _action(
                      IncidentAction.comment,
                      'Agregar seguimiento',
                      field: 'Comentario o acción tomada',
                    ),
                    child: const Text('Agregar seguimiento'),
                  ),
                  if (incident.status == IncidentStatus.attending)
                    FilledButton(
                      onPressed: () => _action(
                        IncidentAction.resolve,
                        'Resolver incidencia',
                        field: 'Solución aplicada',
                      ),
                      child: const Text('Resolver incidencia'),
                    ),
                  if (incident.status == IncidentStatus.resolved)
                    FilledButton(
                      onPressed: () => _action(
                        IncidentAction.reopen,
                        'Reabrir incidencia',
                        field: 'Motivo de reapertura',
                      ),
                      child: const Text('Reabrir incidencia'),
                    ),
                ],
              ),
            const SizedBox(height: 16),
            Text(
              'Historial de seguimiento',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (incident.history.isEmpty)
              const Text('Sin eventos registrados.'),
            for (final event in incident.history.reversed)
              Card(
                child: ListTile(
                  title: Text(event.action.label),
                  subtitle: Text(
                    [
                      '${event.author} · ${incidentDate(context, event.at)}',
                      if (event.comment.isNotEmpty) event.comment,
                    ].join('\n'),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _FollowUpDialog extends StatefulWidget {
  const _FollowUpDialog({
    required this.user,
    required this.tripId,
    required this.code,
    required this.action,
    required this.title,
    this.field,
  });

  final User user;
  final String tripId, code, title;
  final IncidentAction action;
  final String? field;

  @override
  State<_FollowUpDialog> createState() => _FollowUpDialogState();
}

class _FollowUpDialogState extends State<_FollowUpDialog> {
  final _repo = IncidentRepository.instance;
  final _form = GlobalKey<FormState>();
  bool _saving = false;
  String? _error, _email;
  String _comment = '';
  late Future<List<CompanyMember>> _members = _repo.assignees(widget.user);
  bool get _assigning => widget.action == IncidentAction.assign;

  Future<void> _save() async {
    if (_saving ||
        !_form.currentState!.validate() ||
        (_assigning && _email == null)) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.followUp(
        widget.user,
        tripId: widget.tripId,
        code: widget.code,
        action: widget.action,
        comment: _comment,
        assigneeEmail: _email,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: SizedBox(
        width: 400,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_assigning)
                FutureBuilder(
                  future: _members,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const LinearProgressIndicator();
                    }
                    if (snapshot.hasError) {
                      return Column(
                        children: [
                          Text('${snapshot.error}'),
                          TextButton(
                            onPressed: () => setState(() {
                              _email = null;
                              _members = _repo.assignees(widget.user);
                            }),
                            child: const Text('Reintentar'),
                          ),
                        ],
                      );
                    }
                    return DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _email,
                      decoration: const InputDecoration(
                        labelText: 'Miembro activo',
                      ),
                      items: [
                        for (final member in snapshot.requireData)
                          DropdownMenuItem(
                            value: member.email,
                            child: Text(
                              '${member.name} · ${member.email}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _email = value),
                      validator: (value) =>
                          value == null ? 'Selecciona un responsable.' : null,
                    );
                  },
                )
              else if (widget.field case final field?)
                TextFormField(
                  enabled: !_saving,
                  decoration: InputDecoration(labelText: field),
                  maxLines: 4,
                  onChanged: (value) => _comment = value,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Completa este campo.'
                      : null,
                )
              else
                const Text('La incidencia pasará a En atención.'),
              if (_saving) const LinearProgressIndicator(),
              if (_error case final error?) Text(error),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Confirmar'),
        ),
      ],
    ),
  );
}
