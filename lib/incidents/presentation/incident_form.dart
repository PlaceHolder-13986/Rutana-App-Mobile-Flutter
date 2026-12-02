import 'package:flutter/material.dart';

import '../../iam/domain/user.dart';
import '../../routes/domain/trip.dart';
import '../../shared/widgets/rutana_app_bar.dart';
import '../data/incident_repository.dart';

String incidentDate(BuildContext context, DateTime? date) {
  if (date == null) return 'Sin registro';
  final local = date.toLocal();
  final formats = MaterialLocalizations.of(context);
  return '${formats.formatCompactDate(local)} '
      '${formats.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: true)}';
}

class IncidentForm extends StatefulWidget {
  const IncidentForm({
    super.key,
    required this.user,
    required this.trips,
    this.initialTrip,
    this.initialStop,
    this.failedDelivery = false,
  });

  final User user;
  final List<Trip> trips;
  final Trip? initialTrip;
  final Stop? initialStop;
  final bool failedDelivery;

  @override
  State<IncidentForm> createState() => _IncidentFormState();
}

class _IncidentFormState extends State<IncidentForm> {
  final _form = GlobalKey<FormState>();
  final _repo = IncidentRepository.instance;
  late final _code = _repo.newReportCode();
  late Trip? _trip = widget.initialTrip;
  late int? _stopId = widget.initialStop?.id;
  late IncidentType? _type = widget.failedDelivery
      ? IncidentType.failedDelivery
      : null;
  IncidentSeverity? _severity;
  DateTime? _occurredAt;
  String _description = '', _location = '';
  bool _saving = false;
  String? _error;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _occurredAt ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_occurredAt ?? now),
    );
    if (time == null || !mounted) return;
    setState(() {
      _occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.report(
        widget.user,
        code: _code,
        tripId: _trip!.id,
        stopId: _stopId,
        type: _type!,
        severity: _severity!,
        description: _description,
        occurredAt: _occurredAt!,
        location: _location,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    final crew = trip?.assignedTeam;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: const RutanaAppBar(title: 'Reportar incidencia'),
        body: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<Trip>(
                  initialValue: trip,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Viaje'),
                  items: [
                    for (final candidate in widget.trips)
                      DropdownMenuItem(
                        value: candidate,
                        child: Text(
                          '${candidate.id} · ${candidate.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving || widget.initialTrip != null
                      ? null
                      : (value) {
                          setState(() {
                            _trip = value;
                            _stopId = null;
                          });
                        },
                  validator: (value) =>
                      value == null ? 'Selecciona el viaje.' : null,
                ),
                if (trip != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Vehículo: ${trip.plate.isEmpty ? 'Sin asignar' : trip.plate}',
                  ),
                  Text(
                    'Conductor: ${trip.driver.isEmpty ? 'Sin asignar' : trip.driver}',
                  ),
                  if (crew != null) Text('Equipo: ${crew.name}'),
                  if (crew != null && crew.helpers.isNotEmpty)
                    Text('Ayudantes: ${crew.helpers.join(', ')}'),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey(trip?.id),
                  initialValue: _stopId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Parada (opcional)',
                  ),
                  items: [
                    const DropdownMenuItem(child: Text('Sin parada')),
                    if (trip != null)
                      for (final stop in trip.stops)
                        DropdownMenuItem(
                          value: stop.id,
                          child: Text(stop.site),
                        ),
                  ],
                  onChanged: _saving || trip == null
                      ? null
                      : (value) {
                          setState(() => _stopId = value);
                        },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<IncidentType>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: [
                    for (final type in IncidentType.values)
                      DropdownMenuItem(value: type, child: Text(type.label)),
                  ],
                  onChanged: _saving ? null : (value) => _type = value,
                  validator: (value) =>
                      value == null ? 'Selecciona el tipo.' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<IncidentSeverity>(
                  decoration: const InputDecoration(labelText: 'Gravedad'),
                  items: [
                    for (final severity in IncidentSeverity.values)
                      DropdownMenuItem(
                        value: severity,
                        child: Text(severity.label),
                      ),
                  ],
                  onChanged: _saving ? null : (value) => _severity = value,
                  validator: (value) =>
                      value == null ? 'Selecciona la gravedad.' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Descripción'),
                  minLines: 3,
                  maxLines: 6,
                  onChanged: (value) => _description = value,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Describe qué ocurrió.'
                      : null,
                ),
                const SizedBox(height: 12),
                FormField<DateTime>(
                  validator: (_) => _occurredAt == null
                      ? 'Selecciona la fecha y hora del suceso.'
                      : _occurredAt!.isAfter(DateTime.now())
                      ? 'La fecha del suceso no puede ser futura.'
                      : null,
                  builder: (field) => InkWell(
                    onTap: _saving ? null : _pickDate,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Fecha y hora del suceso',
                        errorText: field.errorText,
                        suffixIcon: const Icon(Icons.event_outlined),
                      ),
                      child: Text(incidentDate(context, _occurredAt)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Ubicación o referencia (opcional)',
                  ),
                  onChanged: (value) => _location = value,
                ),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                if (_saving) const LinearProgressIndicator(),
                FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: const Text('Guardar reporte'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
