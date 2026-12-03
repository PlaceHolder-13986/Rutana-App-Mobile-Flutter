import '../../shared/network/api_client.dart';
import '../domain/user.dart';
import '../domain/company_access.dart';

class RegistrationResult {
  const RegistrationResult({
    required this.email,
    required this.verificationRequired,
  });

  final String email;
  final bool verificationRequired;
}

class UserRepository {
  static final _phonePattern = RegExp(r'^\d{9}$');

  static String? nameError(String value) {
    if (value.trim().split(RegExp(r'\s+')).length < 2) {
      return 'Escribe tu nombre y apellido.';
    }
    return null;
  }

  static String? phoneError(String value) =>
      value.trim().isNotEmpty && !_phonePattern.hasMatch(value.trim())
          ? 'Escribe un teléfono de 9 dígitos.'
          : null;

  Future<User> profile(User actor) async {
    final id = actor.id;
    if (id == null) throw StateError('La sesión no tiene un ID de usuario.');
    final json = await ApiClient.instance.getJson(
      'api/v1/users/$id',
      authenticated: true,
    );
    final profile = User.fromApiJson(
      json,
      company: actor.company,
      ruc: actor.ruc,
    );
    return profile.copyWith(token: actor.token);
  }

  Future<User> updateProfile(
      User actor, {
        required String name,
        required String phone,
      }) async {
    final id = actor.id;
    if (id == null) throw StateError('La sesión no tiene un ID de usuario.');
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) {
      throw StateError('Escribe tu nombre y apellido.');
    }
    final json = await ApiClient.instance.putJson(
      'api/v1/users/me/profile',
      authenticated: true,
      body: {
        'name': parts.first,
        'surname': parts.skip(1).join(' '),
        'phone': phone.trim(),
      },
    );
    return User.fromApiJson(
      json,
      company: actor.company,
      ruc: actor.ruc,
    ).copyWith(token: actor.token);
  }

  Future<List<User>> usersForCompany(User requester) async {
    if (!CompanyAccess.canPlan(requester)) return [];
    final accounts = await ApiClient.instance.getList(
      'api/v1/users/organization',
      authenticated: true,
    );
    return accounts
        .map(
          (account) => User.fromApiJson(
        account,
        company: requester.company,
        ruc: requester.ruc,
      ),
    )
        .toList(growable: false);
  }

  Future<User?> signIn(String email, String password) async {
    final response = await ApiClient.instance.postJson(
      'api/v1/authentication/sign-in',
      body: {'email': email.trim().toLowerCase(), 'password': password},
    );
    final user = User.fromAuthenticatedJson(response);
    final token = user.token;
    if (token == null || token.isEmpty) {
      throw const FormatException('La API no devolvió un token de acceso.');
    }
    await ApiClient.instance.saveToken(token);
    return user;
  }

  Future<RegistrationResult> register(User user) async {
    final response = await ApiClient.instance.postJson(
      'api/v1/authentication/sign-up',
      body: {
        'fullName': user.fullName,
        'email': user.email.trim().toLowerCase(),
        'phone': user.phone,
        'password': user.password,
        'company': user.company,
        'ruc': user.ruc,
      },
    );
    return RegistrationResult(
      email: response['email'] as String? ?? user.email,
      verificationRequired: response['verificationRequired'] as bool? ?? true,
    );
  }

  Future<void> signOut() => ApiClient.instance.clearSession();
}
