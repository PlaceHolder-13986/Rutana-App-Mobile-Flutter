import 'package:flutter/material.dart';

import '../../iam/data/company_members_repository.dart';
import '../../iam/domain/user.dart';
import '../../routes/domain/trip.dart';
import 'incident_detail.dart';
import '../data/incident_repository.dart';
import 'incident_form.dart';

class IncidentsScreen extends StatefulWidget {
  const IncidentsScreen({
    super.key,
    required this.user,
    this.trip,
    this.openTrip,
  });

  final User? user;
  final Trip? trip;
  final void Function(BuildContext, User, Trip)? openTrip;

  @override
  State<IncidentsScreen> createState() => _IncidentsScreenState();
}

class _IncidentsScreenState extends State<IncidentsScreen> {
  final _repo = IncidentRepository.instance;
  late Future<({List<Trip> trips, List<IncidentEntry> entries})> _data;
  final _search = TextEditingController();
  String _query = '';
  IncidentStatus? _status;
  IncidentType? _type;
  IncidentSeverity? _severity;

  @override
  void initState() {
    super.initState();
    _data = _load();
    _repo.revision.addListener(_reload);
    CompanyMembersRepository.instance.revision.addListener(_reload);
  }

  @override
  void dispose() {
    _search.dispose();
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

  Future<({List<Trip> trips, List<IncidentEntry> entries})> _load() async {
    final user = widget.user;
    if (user == null) {
      throw StateError('Inicia sesión para consultar incidencias.');
    }
    final entries = await _repo.list(user, tripId: widget.trip?.id);
    final allTrips = await _repo.trips(user);
    return (
      trips: allTrips
          .where(
            (t) =>
                (widget.trip == null || widget.trip!.id == t.id) &&
                _repo.canReport(user, t),
          )
          .toList(),
      entries: entries,
    );
  }

  Widget _filter<T>(
    String label,
    List<T> options,
    String Function(T) name,
    T? selected,
    ValueChanged<T?> change,
  ) => SizedBox(
    width: 165,
    child: DropdownButtonFormField<T>(
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        const DropdownMenuItem(child: Text('Todos')),
        for (final value in options)
          DropdownMenuItem(
            value: value,
            child: Text(name(value), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: change,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done &&
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${snapshot.error}', textAlign: TextAlign.center),
              TextButton(onPressed: _reload, child: const Text('Reintentar')),
            ],
          ),
        );
      }
      final data = snapshot.requireData;
      final entries = data.entries.where((entry) {
        final incident = entry.incident;
        return (_status == null || _status == incident.status) &&
            (_severity == null || _severity == incident.severity) &&
            (_type == null || _type == incident.category) &&
            '${entry.code} ${incident.description} ${entry.trip.id} ${incident.plate ?? entry.trip.plate}'
                .toLowerCase()
                .contains(_query);
      }).toList();
      return ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: entries.isEmpty ? 2 : entries.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Datos de demostración · guardados en memoria'),
                if (widget.trip != null)
                  Text(
                    'Incidencias abiertas: ${entries.where((e) => e.incident.status != IncidentStatus.resolved).length}',
                  ),
                if (data.trips.isNotEmpty)
                  FilledButton.icon(
                    onPressed: () => Navigator.push<bool>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => IncidentForm(
                          user: widget.user!,
                          trips: data.trips,
                          initialTrip: widget.trip == null
                              ? null
                              : data.trips.single,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('Reportar incidencia'),
                  )
                else
                  const Text('No hay viajes disponibles para reportar.'),
                if (widget.trip == null) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    decoration: const InputDecoration(
                      labelText: 'Código, descripción, viaje o placa',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _filter(
                        'Estado',
                        IncidentStatus.values,
                        (s) => s.label,
                        _status,
                        (s) => setState(() => _status = s),
                      ),
                      _filter(
                        'Tipo',
                        IncidentType.values,
                        (t) => t.label,
                        _type,
                        (t) => setState(() => _type = t),
                      ),
                      _filter(
                        'Gravedad',
                        IncidentSeverity.values,
                        (s) => s.label,
                        _severity,
                        (s) => setState(() => _severity = s),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
              ],
            );
          }
          if (entries.isEmpty) {
            return Text(
              data.entries.isEmpty
                  ? 'Aún no hay incidencias reportadas.'
                  : 'Sin resultados para la búsqueda y los filtros.',
            );
          }
          final entry = entries[index - 1];
          final incident = entry.incident;
          final plate = incident.plate ?? entry.trip.plate;
          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => IncidentDetail(
                    user: widget.user!,
                    tripId: entry.trip.id,
                    code: entry.code,
                    openTrip: widget.openTrip,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.code} · ${incident.typeLabel}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      incident.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    IncidentBadges(incident: incident),
                    Text(
                      [entry.trip.id, if (plate.isNotEmpty) plate].join(' · '),
                    ),
                    Text(
                      '${incidentDate(context, incident.reportedAt)} · ${incident.author ?? 'Autor sin registro'}',
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
