class User {
  final int? id;
  final String fullName;
  final String email;
  final String phone;
  final String company;
  final String ruc;
  final String password;
  final String role;
  final String? token;
  final int? organizationId;
  final bool isActive;

  const User({
    this.id,
    required this.fullName,
    required this.email,
    required this.phone,
    required this.company,
    required this.ruc,
    required this.password,
    required this.role,
    this.token,
    this.organizationId,
    this.isActive = true,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'full_name': fullName,
      'email': email,
      'phone': phone,
      'company': company,
      'ruc': ruc,
      'password': password,
      'role': role,
    };
  }

  factory User.fromMap(Map<String, dynamic> map) {
    return User(
      id: map['id'] as int?,
      fullName: map['full_name'] as String,
      email: map['email'] as String,
      phone: map['phone'] as String? ?? '',
      company: map['company'] as String? ?? '',
      ruc: map['ruc'] as String? ?? '',
      password: map['password'] as String,
      role: map['role'] as String,
    );
  }

  factory User.fromAuthenticatedJson(Map<String, dynamic> json) {
    final firstName = json['name'] as String? ?? '';
    final surname = json['surname'] as String? ?? '';
    return User(
      id: json['id'] as int?,
      fullName: '$firstName $surname'.trim(),
      email: json['email'] as String,
      phone: json['phone'] as String? ?? '',
      company: json['company'] as String? ?? '',
      ruc: json['ruc'] as String? ?? '',
      password: '',
      role: json['role'] as String,
      token: json['token'] as String?,
      organizationId: json['organizationId'] as int?,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  factory User.fromApiJson(
      Map<String, dynamic> json, {
        String company = '',
        String ruc = '',
      }) {
    final fullName =
        json['fullName'] as String? ??
            '${json['name'] as String? ?? ''} ${json['surname'] as String? ?? ''}'
                .trim();
    return User(
      id: json['id'] as int?,
      fullName: fullName,
      email: json['email'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      company: company,
      ruc: ruc,
      password: '',
      role: json['role'] as String? ?? '',
      organizationId: json['organizationId'] as int?,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  User copyWith({
    String? fullName,
    String? phone,
    String? company,
    String? ruc,
    String? role,
    String? token,
    int? organizationId,
    bool? isActive,
  }) => User(
    id: id,
    fullName: fullName ?? this.fullName,
    email: email,
    phone: phone ?? this.phone,
    company: company ?? this.company,
    ruc: ruc ?? this.ruc,
    password: '',
    role: role ?? this.role,
    token: token ?? this.token,
    organizationId: organizationId ?? this.organizationId,
    isActive: isActive ?? this.isActive,
  );
}
