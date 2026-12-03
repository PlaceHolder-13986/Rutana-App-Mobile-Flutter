import '../../fleet/data/fleet_repository.dart';
import 'client_location.dart';

enum TripStatus { draft, published, inProgress, completed }

enum DeliveryResult { completed, partial, failed }

class Cargo {
  String product;
  int planned;
  int delivered;
  String? deliveryId;
  Cargo(this.product, this.planned, {this.delivered = 0, this.deliveryId});
  Cargo copy() =>
      Cargo(product, planned, delivered: delivered, deliveryId: deliveryId);
}

class Stop {
  String site;
  String address;
  String contact;
  List<Cargo> cargo;
  DeliveryResult? result;
  String reason = '';
  String? locationId;
  final ClientLocation? location;

  Stop(
    this.site,
    this.address,
    this.contact,
    this.cargo, {
    this.location,
    this.locationId,
  });

  factory Stop.fromLocation(ClientLocation location, List<Cargo> cargo) => Stop(
    location.siteName,
    location.address,
    location.clientId == null && location.contactLabel.isEmpty
        ? location.clientName
        : location.contactLabel,
    cargo,
    location: location,
    locationId: location.id,
  );
  int get pending => cargo.fold(0, (sum, c) => sum + c.planned - c.delivered);
  Stop copy() =>
      Stop(
          site,
          address,
          contact,
          cargo.map((c) => c.copy()).toList(),
          location: location,
          locationId: locationId,
        )
        ..result = result
        ..reason = reason;
}

class TripIncident {
  final String type, description;
  final String? stop;
  final String id, reporterName, reporterEmail, routeId, routeName;
  final DateTime reportedAt;
  final String? resolution, resolvedBy;

  TripIncident(
    this.type,
    this.description,
    this.stop, {
    this.id = '',
    this.reporterName = '',
    this.reporterEmail = '',
    this.routeId = '',
    this.routeName = '',
    DateTime? reportedAt,
    this.resolution,
    this.resolvedBy,
  }) : reportedAt = reportedAt ?? DateTime.now();

  bool get isResolved => resolution != null;

  TripIncident copyWith({String? resolution, String? resolvedBy}) =>
      TripIncident(
        type,
        description,
        stop,
        id: id,
        reporterName: reporterName,
        reporterEmail: reporterEmail,
        routeId: routeId,
        routeName: routeName,
        reportedAt: reportedAt,
        resolution: resolution ?? this.resolution,
        resolvedBy: resolvedBy ?? this.resolvedBy,
      );
}

class Trip {
  final String id, company;
  String name = '', origin = '', plate = '', driver = '';
  String? vehicleId;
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
    ..vehicleId = vehicleId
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
