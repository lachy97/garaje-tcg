/// Cuentas y roles (preparación para Garage TCG online).
///
/// Por ahora el "servidor" es una simulación dentro del teléfono
/// ([LocalAuthApi]); cuando exista el servidor real solo cambia la
/// implementación de [AuthApi], no estos modelos.
library;

/// Comunidad por defecto. Cada cuenta (y más adelante cada dato) lleva su
/// comunidad desde el principio para poder añadir otras sin rehacer la base.
const kDefaultCommunity = 'garaje';

/// Rol de una cuenta. El administrador lo asigna.
enum AppRole {
  /// Todo: ver todos los jugadores y fichas, asignar roles, licencias…
  admin('Administrador'),

  /// Lleva torneos (con licencia activa).
  organizer('Organizador'),

  /// Ayuda en los torneos donde el organizador lo añade (usa la licencia del
  /// organizador del torneo).
  judge('Árbitro'),

  /// Ayudante (como mucho 2 por comunidad): juez de todos los torneos en
  /// juego, sin que el organizador lo añada, y además puede jugarlos (no
  /// arbitra su propia mesa ni ve los mazos ajenos del torneo que juega).
  helper('Ayudante'),

  /// Toda la comunidad.
  player('Jugador');

  const AppRole(this.label);
  final String label;

  static AppRole fromName(String? name) =>
      AppRole.values.firstWhere((r) => r.name == name, orElse: () => AppRole.player);
}

/// Datos públicos de una cuenta (lo que el servidor devuelve; nunca la
/// contraseña).
class Account {
  const Account({
    required this.id,
    required this.username,
    required this.email,
    required this.nickname,
    required this.role,
    required this.createdAt,
    this.phone,
    this.alias,
    this.playerId,
    this.playedBefore,
    this.verified = false,
    this.communityId = kDefaultCommunity,
  });

  final String id;

  /// Usuario único (se compara sin mayúsculas).
  final String username;

  /// Gmail, único y verificado.
  final String email;
  /// Nombre (obligatorio): es lo que se muestra en toda la app. El campo
  /// se llama `nickname` por compatibilidad con el servidor y la base.
  final String nickname;

  /// Apodo (opcional).
  final String? alias;
  final String? phone;
  final AppRole role;

  /// Ficha de jugador vinculada (la vincula el administrador).
  final String? playerId;

  /// Al crear la cuenta dijo si ya jugó en la comunidad: true = espera a que
  /// un organizador le vincule su ficha; false = se le creó una ficha nueva;
  /// null = cuenta de antes de la pregunta.
  final bool? playedBefore;
  final bool verified;
  final String communityId;
  final DateTime createdAt;

  Account copyWith({
    AppRole? role,
    String? playerId,
    bool clearPlayer = false,
    bool? verified,
    String? nickname,
    String? alias,
    String? phone,
  }) =>
      Account(
        id: id,
        username: username,
        email: email,
        nickname: nickname ?? this.nickname,
        alias: alias ?? this.alias,
        phone: phone ?? this.phone,
        role: role ?? this.role,
        playerId: clearPlayer ? null : (playerId ?? this.playerId),
        playedBefore: playedBefore,
        verified: verified ?? this.verified,
        communityId: communityId,
        createdAt: createdAt,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'username': username,
        'email': email,
        'nickname': nickname,
        'alias': alias,
        'phone': phone,
        'role': role.name,
        'playerId': playerId,
        'playedBefore': playedBefore,
        'verified': verified,
        'communityId': communityId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Account.fromJson(Map<String, Object?> j) => Account(
        id: j['id']! as String,
        username: j['username']! as String,
        email: j['email']! as String,
        nickname: (j['nickname'] as String?) ?? j['username']! as String,
        alias: j['alias'] as String?,
        phone: j['phone'] as String?,
        role: AppRole.fromName(j['role'] as String?),
        playerId: j['playerId'] as String?,
        playedBefore: j['playedBefore'] as bool?,
        verified: (j['verified'] as bool?) ?? false,
        communityId: (j['communityId'] as String?) ?? kDefaultCommunity,
        createdAt: DateTime.parse(j['createdAt']! as String),
      );
}

/// Sesión iniciada en el teléfono. Dura [AuthRules.sessionDays] días y
/// funciona sin conexión.
class Session {
  const Session({required this.token, required this.account, required this.expiresAt});

  final String token;
  final Account account;
  final DateTime expiresAt;

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  Session withAccount(Account a) => Session(token: token, account: a, expiresAt: expiresAt);

  Map<String, Object?> toJson() => {
        'token': token,
        'account': account.toJson(),
        'expiresAt': expiresAt.toIso8601String(),
      };

  factory Session.fromJson(Map<String, Object?> j) => Session(
        token: j['token']! as String,
        account: Account.fromJson((j['account']! as Map).cast<String, Object?>()),
        expiresAt: DateTime.parse(j['expiresAt']! as String),
      );
}

/// Error de cuentas con un mensaje para mostrar tal cual.
class AuthException implements Exception {
  const AuthException(this.message, {this.status});
  final String message;

  /// Código HTTP del servidor (401 = sesión no válida). null = sin respuesta.
  final int? status;

  /// La sesión ya no vale en el servidor (vencida, anulada o cuenta borrada):
  /// solo entonces se cierra la sesión del teléfono.
  bool get sessionInvalid => status == 401 || status == 404;

  @override
  String toString() => message;
}
