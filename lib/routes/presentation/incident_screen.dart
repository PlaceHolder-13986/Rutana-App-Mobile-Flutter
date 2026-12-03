import 'package:flutter/material.dart';

import '../../iam/domain/company_access.dart';
import '../../iam/domain/user.dart';
import '../../shared/widgets/rutana_app_bar.dart';
import '../data/incident_repository.dart';
import '../data/trip_repository.dart';
import '../domain/trip.dart';

class IncidentsScreen extends StatefulWidget {
  const IncidentsScreen({super.key, required this.user});

  final User? user;

  @override
  State<IncidentsScreen> createState() => _IncidentsScreenState();
}

class _IncidentsScreenState extends State<IncidentsScreen> {
  final _incidentRepository = IncidentRepository.instance;
  final _tripRepository = TripRepository.instance;
  late Future<({List<Trip> trips, List<TripIncident> incidents})> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<({List<Trip> trips, List<TripIncident> incidents})> _load() async {
    final user = widget.user;
    if (user == null || !CompanyAccess.canRead(user)) {
      throw StateError('Inicia sesión con una cuenta de la empresa.');
    }
    final trips = await _tripRepository.list(user);
    final visibleTrips = trips
        .where((trip) => _tripRepository.canView(user, trip))
        .toList();
    final tripIds = visibleTrips.map((trip) => trip.id).toSet();
    final incidents =
        (await _incidentRepository.list(user))
            .where((incident) => tripIds.contains(incident.routeId))
            .toList()
          ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
    return (trips: visibleTrips, incidents: incidents);
  }

  void _reload() => setState(() => _data = _load());

  Future<void> _report(List<Trip> trips) async {
    final user = widget.user;
    if (user == null) return;
    final available = trips
        .where((trip) => _tripRepository.canReportIncident(user, trip))
        .toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No tienes viajes activos para reportar.'),
        ),
      );
      return;
    }
    var trip = available.first;
    var type = IncidentRepository.types.first;
    var description = '';
    String? stop;
    final form = GlobalKey<FormState>();
    final reported = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Reportar incidencia'),
        content: SizedBox(
          width: 480,
          child: StatefulBuilder(
            builder: (context, setDialogState) => Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<Trip>(
                      initialValue: trip,
                      decoration: const InputDecoration(labelText: 'Viaje'),
                      items: available
                          .map(
                            (item) => DropdownMenuItem(
                              value: item,
                              child: Text('${item.id} · ${item.name}'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() {
                            trip = value;
                            stop = null;
                          });
                        }
                      },
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: 'Tipo'),
                      items: IncidentRepository.types
                          .map(
                            (item) => DropdownMenuItem(
                              value: item,
                              child: Text(item),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) type = value;
                      },
                    ),
                    DropdownButtonFormField<String>(
                      decoration: const InputDecoration(
                        labelText: 'Parada (opcional)',
                      ),
                      items: trip.stops
                          .map(
                            (item) => DropdownMenuItem(
                              value: item.site,
                              child: Text(item.site),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => stop = value,
                    ),
                    TextFormField(
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Descripción',
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Describe lo ocurrido.'
                          : null,
                      onChanged: (value) => description = value,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, true);
            },
            child: const Text('Enviar reporte'),
          ),
        ],
      ),
    );
    if (reported != true || !mounted) return;
    try {
      await _tripRepository.report(
        user,
        trip,
        TripIncident(type, description, stop),
      );
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Incidencia guardada en este dispositivo.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo guardar la incidencia: $error')),
        );
      }
    }
  }

  Future<void> _resolve(TripIncident incident) async {
    final user = widget.user;
    if (user == null || incident.id.isEmpty) return;
    final controller = TextEditingController();
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Resolver incidencia'),
        content: Form(
          key: form,
          child: TextFormField(
            controller: controller,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Resolución'),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Describe la resolución.' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, true);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      controller.dispose();
      return;
    }
    try {
      await _incidentRepository.resolve(user, incident.id, controller.text);
      if (mounted) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('No se pudo resolver: $error')));
      }
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const RutanaAppBar(title: 'Incidencias', showProfile: false),
    body: FutureBuilder<({List<Trip> trips, List<TripIncident> incidents})>(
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
                Text(
                  'No se pudieron cargar las incidencias: ${snapshot.error}',
                ),
                TextButton(onPressed: _reload, child: const Text('Reintentar')),
              ],
            ),
          );
        }
        final data = snapshot.requireData;
        final canResolve =
            widget.user != null && CompanyAccess.canPlan(widget.user!);
        return Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Los reportes se guardan de forma segura en este dispositivo; todavía no se sincronizan con el servidor.',
              ),
            ),
            Expanded(
              child: data.incidents.isEmpty
                  ? const Center(child: Text('No hay incidencias reportadas.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: data.incidents.length,
                      itemBuilder: (context, index) {
                        final incident = data.incidents[index];
                        return Card(
                          child: ExpansionTile(
                            title: Text(
                              '${incident.type} · ${incident.routeName}',
                            ),
                            subtitle: Text(
                              '${incident.isResolved ? 'Resuelta' : 'Pendiente'} · ${incident.reportedAt.toLocal()}',
                            ),
                            children: [
                              ListTile(
                                title: Text(incident.description),
                                subtitle: Text(
                                  [
                                    'Viaje ${incident.routeId}',
                                    if (incident.stop != null)
                                      'Parada: ${incident.stop}',
                                    'Reportó: ${incident.reporterName} (${incident.reporterEmail})',
                                    if (incident.resolution != null)
                                      'Resolución: ${incident.resolution}',
                                  ].join('\n'),
                                ),
                              ),
                              if (canResolve && !incident.isResolved)
                                TextButton(
                                  onPressed: () => _resolve(incident),
                                  child: const Text('Marcar como resuelta'),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            SafeArea(
              minimum: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _report(data.trips),
                  icon: const Icon(Icons.add_alert_outlined),
                  label: const Text('Reportar incidencia'),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
