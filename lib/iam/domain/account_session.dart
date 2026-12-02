import 'package:flutter/foundation.dart';

import 'user.dart';

class AccountSession {
  AccountSession._();

  static final instance = AccountSession._();

  final _user = ValueNotifier<User?>(null);

  ValueListenable<User?> get changes => _user;
  User? get user => _user.value;

  void start(User user) => _user.value = user;

  bool update(User previous, User updated) {
    if (!identical(user, previous)) return false;
    _user.value = updated;
    return true;
  }

  void end() => _user.value = null;
}

class AccountSessionExpired implements Exception {
  const AccountSessionExpired();
}
