import 'package:sqflite/sqflite.dart';

import '../../shared/database/database_helper.dart';
import '../domain/user.dart';
import '../domain/account_session.dart';
import '../domain/company_access.dart';

class UserRepository {
  Future<List<User>> usersForCompany(User requester) async {
    if (!CompanyAccess.canPlan(requester)) return [];
    final db = await DatabaseHelper.openDb();
    final useRuc = requester.ruc.trim().isNotEmpty;
    final rows = await db.query(
      'users',
      columns: ['id', 'full_name', 'email', 'phone', 'company', 'ruc', 'role'],
      where: useRuc
          ? 'TRIM(ruc) = ?'
          : "TRIM(COALESCE(ruc, '')) = '' AND TRIM(company) = ?",
      whereArgs: [CompanyAccess.company(requester)],
    );
    return rows.map(User.fromMap).toList();
  }

  static const _profileColumns = [
    'id',
    'full_name',
    'email',
    'phone',
    'company',
    'ruc',
    'role',
  ];

  static String? nameError(String value) =>
      value.trim().isEmpty ? 'Escribe tu nombre completo.' : null;

  static String? phoneError(String value) =>
      value.trim().isEmpty || RegExp(r'^[0-9]{9}$').hasMatch(value.trim())
      ? null
      : 'Escribe un teléfono de 9 dígitos.';

  static void _requireAccount(User actor) {
    if (actor.id == null || !CompanyAccess.canRead(actor)) {
      throw const AccountSessionExpired();
    }
  }

  static const _accountWhere =
      "id = ? AND email = ? AND "
      "COALESCE(TRIM(ruc), '') = ? AND COALESCE(TRIM(company), '') = ?";

  List<Object?> _accountArgs(User actor) => [
    actor.id,
    CompanyAccess.email(actor.email),
    actor.ruc.trim(),
    actor.company.trim(),
  ];

  Future<User> _readProfile(DatabaseExecutor db, User actor) async {
    _requireAccount(actor);
    final rows = await db.query(
      'users',
      columns: _profileColumns,
      where: _accountWhere,
      whereArgs: _accountArgs(actor),
      limit: 1,
    );
    _requireAccount(actor);
    if (rows.isEmpty) throw const AccountSessionExpired();
    return User.fromMap(rows.single);
  }

  Future<User> profile(User actor) async {
    _requireAccount(actor);
    return _readProfile(await DatabaseHelper.openDb(), actor);
  }

  Future<User> updateProfile(
    User actor, {
    required String name,
    required String phone,
  }) async {
    _requireAccount(actor);
    final error = nameError(name) ?? phoneError(phone);
    if (error != null) throw ArgumentError(error);
    final db = await DatabaseHelper.openDb();
    return db.transaction((tx) async {
      _requireAccount(actor);
      final count = await tx.update(
        'users',
        {'full_name': name.trim(), 'phone': phone.trim()},
        where: _accountWhere,
        whereArgs: _accountArgs(actor),
      );
      if (count != 1) throw const AccountSessionExpired();
      return _readProfile(tx, actor);
    });
  }

  Future<User?> signIn(String email, String password) async {
    final db = await DatabaseHelper.openDb();
    final rows = await db.query(
      'users',
      columns: _profileColumns,
      where: 'email = ? AND password = ?',
      whereArgs: [CompanyAccess.email(email), password],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final user = User.fromMap(rows.first);
    if (CompanyAccess.accessRemoved(user)) {
      throw const CompanyAccessRevoked();
    }
    return user;
  }

  Future<bool> register(User user) async {
    final db = await DatabaseHelper.openDb();
    try {
      await db.insert(
        'users',
        user.toMap()..remove('id'),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      return true;
    } on DatabaseException {
      return false;
    }
  }
}
