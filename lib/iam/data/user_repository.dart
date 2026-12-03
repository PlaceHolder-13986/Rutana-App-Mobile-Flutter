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
