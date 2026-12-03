import 'package:flutter/foundation.dart';

import '../../fleet/data/fleet_repository.dart';
import '../../routes/data/trip_repository.dart';
import '../../shared/network/api_client.dart';
import '../domain/company_access.dart';
import '../domain/company_member.dart';
import '../domain/user.dart';
import 'user_repository.dart';

class CompanyMembersRepository {
  static final instance = CompanyMembersRepository(
    UserRepository().usersForCompany,
  );

  CompanyMembersRepository(this._loadAccounts, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Future<List<User>> Function(User) _loadAccounts;
  final DateTime Function() _now;
  final _companies = <String, _Memberships>{};
  final revision = ValueNotifier(0);

  static final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  void updateOwnProfile(User user) {
    final role = CompanyAccess.role(user);
    if (role == null) return;
    final company = _companies.putIfAbsent(
      CompanyAccess.company(user),
      _Memberships.new,
    );
    final email = CompanyAccess.email(user.email);
    final member = company.members[email];
    company.members[email] = CompanyMember(
      email: member?.email ?? email,
      name: user.fullName,
      phone: user.phone,
      userId: user.id,
      role: member?.role ?? role,
      active: member?.active ?? user.isActive,
      hasAccount: true,
      joinedAt: member?.joinedAt,
    );
    revision.value++;
  }

  _Memberships _company(User actor) {
    final key = CompanyAccess.company(actor);
    if (key.isEmpty) throw StateError('La sesión no tiene una empresa.');
    return _companies.putIfAbsent(key, _Memberships.new);
  }

  void requireAdmin(User? actor) {
    if (!CompanyAccess.canManage(actor)) {
      throw StateError(
        'Solo los administradores activos pueden gestionar usuarios.',
      );
    }
  }

  CompanyMember? _fromUser(User user) {
    final role = CompanyRole.fromCode(user.role);
    if (role == null) return null;
    return CompanyMember(
      userId: user.id,
      email: CompanyAccess.email(user.email),
      name: user.fullName,
      phone: user.phone,
      role: role,
      active: user.isActive,
      hasAccount: true,
    );
  }

  CompanyInvitation _fromInvitation(Map<String, dynamic> json) {
    final role = CompanyRole.fromCode(json['role'] as String? ?? '');
    if (role == null) {
      throw const FormatException(
        'La API devolvió un rol de invitación inválido.',
      );
    }
    final status = switch ((json['status'] as String? ?? '').toLowerCase()) {
      'pending' => InvitationStatus.pending,
      'accepted' => InvitationStatus.accepted,
      'cancelled' || 'canceled' => InvitationStatus.cancelled,
      'expired' => InvitationStatus.expired,
      _ => throw const FormatException(
        'La API devolvió un estado de invitación inválido.',
      ),
    };
    final createdAt = DateTime.parse(json['createdAt'] as String);
    final expiresAt = DateTime.parse(json['expiresAt'] as String);
    return CompanyInvitation(
      id: '${json['id']}',
      email: CompanyAccess.email(json['userEmail'] as String? ?? ''),
      name: [
        json['userName'] as String? ?? '',
        json['userSurname'] as String? ?? '',
      ].where((part) => part.isNotEmpty).join(' '),
      role: role,
      createdAt: createdAt,
      expiresAt: expiresAt,
      status: status,
    );
  }

  Future<void> refresh(User actor) async {
    if (!CompanyAccess.canPlan(actor)) {
      throw StateError(
        'No tienes permiso para consultar el personal de la empresa.',
      );
    }
    final company = _company(actor);
    final accountsFuture = _loadAccounts(actor);
    final invitationsFuture = CompanyAccess.canManage(actor)
        ? ApiClient.instance.getList(
            'api/v1/invitations/organization',
            authenticated: true,
          )
        : Future.value(<Map<String, dynamic>>[]);
    final results = await Future.wait<Object>([
      accountsFuture,
      invitationsFuture,
    ]);

    company.members
      ..clear()
      ..addEntries(
        (results[0] as List<User>)
            .map(_fromUser)
            .whereType<CompanyMember>()
            .map((member) => MapEntry(member.email, member)),
      );
    company.invitations
      ..clear()
      ..addEntries(
        (results[1] as List<Map<String, dynamic>>).map((json) {
          final invitation = _fromInvitation(json);
          return MapEntry(invitation.id, invitation);
        }),
      );
    revision.value++;
  }

  List<CompanyMember> members(User actor) {
    requireAdmin(actor);
    return List.unmodifiable(_company(actor).members.values);
  }

  List<CompanyInvitation> invitations(User actor) {
    requireAdmin(actor);
    return List.unmodifiable(
      _company(actor).invitations.values.toList().reversed,
    );
  }

  InvitationStatus status(CompanyInvitation invitation) =>
      invitation.statusAt(_now());

  List<CompanyMember> eligible(User actor, CompanyRole role) {
    if (!CompanyAccess.canPlan(actor)) return [];
    return _company(actor).members.values
        .where((member) => member.active && member.role == role)
        .toList();
  }

  bool validStaff(User actor, String email, CompanyRole role) {
    if (email.trim().isEmpty) return false;
    final member = _company(actor).members[CompanyAccess.email(email)];
    return member != null && member.active && member.role == role;
  }

  String staffLabel(
    User actor,
    String email,
    CompanyRole assignmentRole, {
    bool history = false,
  }) {
    if (email.isEmpty || !CompanyAccess.canRead(actor)) return email;
    final member = _company(actor).members[CompanyAccess.email(email)];
    if (member == null) return email;
    final label = member.name.isEmpty || member.name == member.email
        ? member.email
        : '${member.name} · ${member.email}';
    return '$label · ${(history ? assignmentRole : member.role).label}';
  }

  String? invitationError(User actor, String value) {
    requireAdmin(actor);
    final email = CompanyAccess.email(value);
    if (!emailPattern.hasMatch(email)) return 'Ingresa un correo válido.';
    final company = _company(actor);
    if (company.members.containsKey(email)) {
      return 'Este correo ya pertenece a la empresa. Revisa su acceso en Usuarios.';
    }
    if (company.invitations.values.any(
      (i) => i.email == email && status(i) == InvitationStatus.pending,
    )) {
      return 'Ya existe una invitación pendiente para este correo.';
    }
    return null;
  }

  Future<void> invite(
    User actor,
    String email,
    CompanyRole role,
    String name,
  ) async {
    requireAdmin(actor);
    await refresh(actor);
    final error = invitationError(actor, email);
    if (error != null) throw StateError(error);
    if (role == CompanyRole.administrator) {
      throw StateError(
        'No se puede invitar una cuenta de administrador desde la app.',
      );
    }
    final response = await ApiClient.instance.postJson(
      'api/v1/invitations',
      authenticated: true,
      body: {'userEmail': CompanyAccess.email(email), 'role': role.code},
    );
    final invitation = _fromInvitation(response);
    _company(actor).invitations[invitation.id] = invitation;
    revision.value++;
  }

  Future<void> resolveInvitation(
    User actor,
    String id, {
    required bool accept,
  }) async {
    requireAdmin(actor);
    if (accept) {
      throw StateError(
        'La invitación se acepta cuando el usuario invitado se registra en la app con el RUC de la empresa.',
      );
    }
    await ApiClient.instance.delete(
      'api/v1/invitations/$id/cancel',
      authenticated: true,
    );
    await refresh(actor);
  }

  Future<void> changeAccess(
    User actor,
    String email,
    CompanyRole role,
    bool active,
  ) async {
    requireAdmin(actor);
    await refresh(actor);
    requireAdmin(actor);
    final company = _company(actor);
    final key = CompanyAccess.email(email);
    final member = company.members[key];
    if (member == null || member.userId == null) {
      throw StateError('No se encontró la cuenta del miembro en el backend.');
    }
    if (role == CompanyRole.administrator && role != member.role) {
      throw StateError('El rol de administrador se gestiona desde el backend.');
    }
    if (member.role == CompanyRole.administrator &&
        (!active || role != member.role)) {
      throw StateError(
        'No se puede cambiar el acceso del administrador desde la app.',
      );
    }
    if (member.active &&
        (!active || role != member.role) &&
        !company.members.values.any(
          (m) =>
              m.email != key && m.active && m.role == CompanyRole.administrator,
        )) {
      throw StateError(
        'La empresa debe conservar al menos un administrador activo.',
      );
    }
    if (!active || role != member.role) {
      final trip = TripRepository.instance
          .assignments(actor)
          .where(
            (t) =>
                (CompanyAccess.email(t.driver) == key &&
                    (!active || role != CompanyRole.driver)) ||
                ((t.assignedTeam?.helpers.any(
                          (h) => CompanyAccess.email(h) == key,
                        ) ??
                        false) &&
                    (!active || role != CompanyRole.helper)),
          )
          .firstOrNull;
      if (trip != null) {
        throw StateError(
          'Atiende primero el viaje ${trip.id} · ${trip.name} en Routes. La asignación requiere a este miembro.',
        );
      }
      final team = FleetRepository.instance
          .crews(actor)
          .where(
            (c) =>
                c.active &&
                ((CompanyAccess.email(c.driver) == key &&
                        (!active || role != CompanyRole.driver)) ||
                    (c.helpers.any((h) => CompanyAccess.email(h) == key) &&
                        (!active || role != CompanyRole.helper))),
          )
          .firstOrNull;
      if (team != null) {
        throw StateError(
          'Reemplaza primero a este miembro en el equipo ${team.name} desde Vehicles and teams.',
        );
      }
    }

    if (role != member.role) {
      await ApiClient.instance.putJson(
        'api/v1/users/${member.userId}/role',
        authenticated: true,
        body: {'role': role.code},
      );
    }
    if (active != member.active) {
      await ApiClient.instance.patchJson(
        'api/v1/users/${member.userId}/access',
        authenticated: true,
        body: {'isActive': active},
      );
    }
    await refresh(actor);
  }
}

class _Memberships {
  final members = <String, CompanyMember>{};
  final invitations = <String, CompanyInvitation>{};
}
