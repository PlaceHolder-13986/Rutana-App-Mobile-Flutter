import 'package:flutter/material.dart';

import '../../shared/widgets/rutana_app_bar.dart';
import '../data/company_members_repository.dart';
import '../data/user_repository.dart';
import '../domain/account_session.dart';
import '../domain/company_access.dart';
import '../domain/user.dart';
import 'sign_out.dart';

class ProfileScreen extends StatefulWidget {
  ProfileScreen({super.key, UserRepository? repository})
    : repository = repository ?? UserRepository();

  final UserRepository repository;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _session = AccountSession.instance;
  final _members = CompanyMembersRepository.instance;
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  User? _actor;
  late Future<User> _data;
  bool _editing = false, _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _actor = _session.user;
    _data = _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  bool get _active {
    final actor = _actor;
    return actor != null &&
        identical(actor, _session.user) &&
        CompanyAccess.canRead(actor);
  }

  Future<User> _load() async {
    if (!_active) throw const AccountSessionExpired();
    return widget.repository.profile(_actor!);
  }

  void _retry() {
    setState(() {
      _data = _load();
    });
  }

  void _edit(User user) => setState(() {
    _name.text = user.fullName;
    _phone.text = user.phone;
    _saveError = null;
    _editing = true;
  });

  void _cancel() {
    FocusScope.of(context).unfocus();
    setState(() {
      _editing = false;
      _saveError = null;
      _name.clear();
      _phone.clear();
    });
  }

  Future<void> _save() async {
    if (_saving || !_active || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final actor = _actor!;
    try {
      final updated = await widget.repository.updateProfile(
        actor,
        name: _name.text,
        phone: _phone.text,
      );
      if (!CompanyAccess.canRead(actor) || !_session.update(actor, updated)) {
        throw const AccountSessionExpired();
      }
      _members.updateOwnProfile(updated);
      if (!mounted) return;
      setState(() {
        _actor = updated;
        _data = Future.value(updated);
      });
      _cancel();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Perfil actualizado.')));
    } on AccountSessionExpired catch (error) {
      if (mounted) {
        setState(() {
          _editing = false;
          _data = Future.error(error);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = 'No se pudo guardar. Inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _expired() => _status(
    'La sesión ya no está disponible. Vuelve a iniciar sesión.',
    'Cerrar sesión',
    _signOut,
  );

  void _signOut() => confirmSignOut(context);

  Widget _status(String message, String action, VoidCallback onPressed) =>
      Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              TextButton(onPressed: onPressed, child: Text(action)),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: const RutanaAppBar(title: 'Mi perfil', showProfile: false),
      body: ListenableBuilder(
        listenable: Listenable.merge([_session.changes, _members.revision]),
        builder: (context, _) => FutureBuilder<User>(
          future: _data,
          builder: (context, snapshot) {
            if (!_active || snapshot.error is AccountSessionExpired) {
              return _expired();
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _status(
                'No se pudo cargar el perfil.',
                'Reintentar',
                _retry,
              );
            }
            return _content(context, snapshot.requireData);
          },
        ),
      ),
    ),
  );

  Widget _content(BuildContext context, User user) {
    final joined = _members.ownJoinedAt(user);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 28,
                            child: Text(profileInitials(user.fullName)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              user.fullName,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _item('Correo electrónico', user.email),
                      _item(
                        'Empresa',
                        user.company.isEmpty ? 'Sin registro' : user.company,
                      ),
                      _item(
                        'Rol',
                        CompanyAccess.role(user)?.label ?? 'Sin acceso',
                      ),
                      if (joined != null)
                        _item(
                          'Fecha de incorporación',
                          MaterialLocalizations.of(context)
                              .formatCompactDate(joined.toLocal()),
                        ),
                      if (_editing)
                        _editor()
                      else ...[
                        if (user.phone.trim().isNotEmpty)
                          _item('Teléfono', user.phone),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => _edit(user),
                          child: const Text('Editar perfil'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cuenta',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'La foto de perfil y el cambio de contraseña están pendientes de integración.',
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _saving ? null : _signOut,
                        child: const Text('Cerrar sesión'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(value),
      ],
    ),
  );

  Widget _editor() => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        TextFormField(
          controller: _name,
          enabled: !_saving,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Nombre completo'),
          validator: (value) => UserRepository.nameError(value ?? ''),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _phone,
          enabled: !_saving,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Teléfono (opcional)'),
          validator: (value) => UserRepository.phoneError(value ?? ''),
        ),
        const SizedBox(height: 12),
        if (_saveError case final error?) Text(error),
        if (_saving) const LinearProgressIndicator(),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Guardar cambios'),
            ),
            TextButton(
              onPressed: _saving ? null : _cancel,
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ],
    ),
  );
}
