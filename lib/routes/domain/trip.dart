import '../../fleet/data/fleet_repository.dart';
import 'client_location.dart';

enum TripStatus { draft, published, inProgress, completed }

enum DeliveryResult { completed, partial, failed }

class Cargo {
  String product;
  int planned;
  int delivered;
  Cargo(this.product, this.planned, {this.delivered = 0});
  Cargo copy() => Cargo(product, planned, delivered: delivered);
}

class Stop {
  String site;
  String address;
  String contact;
  List<Cargo> cargo;
  DeliveryResult? result;
  String reason = '';
  final ClientLocation? location;

  static int _sequence = 0;
  final int id;

  Stop(this.site, this.address, this.contact, this.cargo, {this.location})
    : id = ++_sequence;

  Stop._copy(
    this.site,
    this.address,
    this.contact,
    this.cargo,
    this.location,
    this.id,
  );

  factory Stop.fromLocation(ClientLocation location, List<Cargo> cargo) => Stop(
    location.siteName,
    location.address,
    location.clientId == null && location.contactLabel.isEmpty
        ? location.clientName
        : location.contactLabel,
    cargo,
    location: location,
  );
  int get pending => cargo.fold(0, (sum, c) => sum + c.planned - c.delivered);
  Stop copy() =>
      Stop._copy(
          site,
          address,
          contact,
          cargo.map((c) => c.copy()).toList(),
          location,
          id,
        )
        ..result = result
        ..reason = reason;
}

enum IncidentType {
  breakdown('Avería del vehículo'),
  delay('Retraso'),
  damage('Daño de carga'),
  failedDelivery('Entrega fallida'),
  accident('Accidente'),
  other('Otro');

  const IncidentType(this.label);
  final String label;

  static IncidentType? fromLabel(String value) => switch (value) {
    'Breakdown' => breakdown,
    'Delay' => delay,
    'Damage' => damage,
    'Other' => other,
    _ => values.where((type) => type.label == value).firstOrNull,
  };
}

enum IncidentSeverity {
  low('Baja'),
  medium('Media'),
  high('Alta');

  const IncidentSeverity(this.label);
  final String label;
}

enum IncidentStatus {
  reported('Reportada'),
  attending('En atención'),
  resolved('Resuelta');

  const IncidentStatus(this.label);
  final String label;
}

enum IncidentAction {
  report('Reporte registrado'),
  assign('Responsable asignado'),
  start('Atención iniciada'),
  comment('Seguimiento agregado'),
  resolve('Incidencia resuelta'),
  reopen('Incidencia reabierta');

  const IncidentAction(this.label);
  final String label;
}

class IncidentEvent {
  const IncidentEvent(this.action, this.author, this.at, {this.comment = ''});

  final IncidentAction action;
  final String author, comment;
  final DateTime at;
}

class TripIncident {
  const TripIncident(
    this.type,
    this.description,
    this.stop, {
    this.id,
    this.severity,
    this.occurredAt,
    this.reportedAt,
    this.author,
    this.authorEmail,
    this.plate,
    this.driver,
    this.stopId,
    this.location = '',
    this.deliveryContext = '',
    this.status = IncidentStatus.reported,
    this.assigneeEmail,
    this.assigneeName,
    this.history = const [],
  });

  final String type, description;
  final String? id, stop, author, plate, driver, assigneeEmail, assigneeName;
  final String? authorEmail;
  final int? stopId;
  final String location, deliveryContext;
  final DateTime? occurredAt, reportedAt;
  final IncidentSeverity? severity;
  final IncidentStatus status;
  final List<IncidentEvent> history;

  IncidentType? get category => IncidentType.fromLabel(type);
  String get typeLabel => category?.label ?? type;

  TripIncident followUp(
    IncidentEvent event,
    IncidentStatus nextStatus, {
    String? email,
    String? name,
  }) => TripIncident(
    type,
    description,
    stop,
    id: id,
    severity: severity,
    occurredAt: occurredAt,
    reportedAt: reportedAt,
    author: author,
    authorEmail: authorEmail,
    plate: plate,
    driver: driver,
    stopId: stopId,
    location: location,
    deliveryContext: deliveryContext,
    status: nextStatus,
    assigneeEmail: email ?? assigneeEmail,
    assigneeName: name ?? assigneeName,
    history: List.unmodifiable([...history, event]),
  );
}

class Trip {
  final String id, company;
  String name = '', origin = '', plate = '', driver = '';
  ClientLocation? originLocation;
  String routeType = 'Reparto';
  String colorHex = '#003B70';
  DateTime? departure;
  TripStatus status = TripStatus.draft;
  bool loaded = false, dispatched = false;
  String pendingResolution = '';
  List<Stop> stops = [];
  List<ClientLocation> selectedLocations = [];
  Crew? assignedTeam;
  List<TripIncident> incidents = [];

  Trip(this.id, this.company);

  int get pending => stops.fold(0, (sum, s) => sum + s.pending);

  Trip copy() => Trip(id, company)
    ..name = name
    ..origin = origin
    ..originLocation = originLocation
    ..plate = plate
    ..driver = driver
    ..routeType = routeType
    ..colorHex = colorHex
    ..departure = departure
    ..status = status
    ..loaded = loaded
    ..dispatched = dispatched
    ..pendingResolution = pendingResolution
    ..stops = stops.map((s) => s.copy()).toList()
    ..selectedLocations = List.of(selectedLocations)
    ..assignedTeam = assignedTeam
    ..incidents = List.of(incidents);
}
