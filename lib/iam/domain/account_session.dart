import 'package:flutter/foundation.dart';

import 'user.dart';

class AccountSession {
  AccountSession._();

  static final instance = AccountSession._();
  final changes = ValueNotifier<int>(0);
  User? _user;

  User? get user => _user;

  void start(User user) {
    _user = user;
    changes.value++;
  }

  bool update(User expected, User updated) {
    if (!identical(_user, expected)) return false;
    _user = updated;
    changes.value++;
    return true;
  }

  void end() {
    _user = null;
    changes.value++;
  }
}
