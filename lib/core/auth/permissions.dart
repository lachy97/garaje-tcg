import 'account.dart';

/// Qué puede ver y hacer quien usa el teléfono, según su rol y su licencia
/// (tabla "Qué ve cada uno" del plan online).
///
/// - **Modo local** (sin cuenta): el teléfono funciona como hasta ahora, como
///   el del organizador que lleva los torneos: todo permitido.
/// - Lo propio es siempre gratis: su ficha, sus torneos (abiertos o
///   terminados), el ranking y la tier list.
/// - Sin licencias (la app se paga aparte): lo que cada uno puede hacer
///   depende solo de su rol. Las estadísticas de mazos las ven todos.
/// - **Visitante** (sin cuenta): solo consulta lo público (ranking, tier
///   list, mazos y torneos terminados o con inscripción abierta).
/// - El administrador y los organizadores ven la lista de jugadores y pueden
///   editar las fichas.
class Permissions {
  const Permissions({
    required this.role,
    this.hasLicense = true,
    this.playerId,
    this.local = false,
    this.visitor = false,
    this.webReadOnly = false,
  });

  /// Sin cuenta: todo permitido (como hasta ahora).
  const Permissions.local()
      : role = AppRole.admin,
        hasLicense = true,
        playerId = null,
        local = true,
        visitor = false,
        webReadOnly = false;

  /// Sin cuenta: solo consulta.
  const Permissions.visitor()
      : role = AppRole.player,
        hasLicense = true,
        playerId = null,
        local = false,
        visitor = true,
        webReadOnly = true;

  final AppRole role;
  final bool hasLicense;

  /// Ficha vinculada a la cuenta.
  final String? playerId;
  final bool local;

  /// Entró sin cuenta (solo consulta).
  final bool visitor;

  /// Versión web. Desde la 0.4.2 hace lo mismo que la app de Android (también
  /// llevar torneos); solo faltan las copias .gtcg (archivos del teléfono).
  final bool webReadOnly;

  bool get isAdmin => local || role == AppRole.admin;
  bool get _organizer => role == AppRole.organizer;

  /// Ranking de la temporada y tier list: todos.
  bool get canSeeRanking => true;
  bool get canSeeTierList => true;

  /// Lista de todos los jugadores (pestaña Jugadores).
  bool get canSeeAllPlayers => isAdmin || _organizer;

  /// Editar fichas de jugador (también la propia): administrador y
  /// organizadores.
  bool get canEditPlayers => isAdmin || _organizer;

  /// Editar los datos de una ficha (apodo, nombre, teléfono, Konami ID; no
  /// resultados ni estadísticas): la propia, y el administrador y los
  /// organizadores cualquiera.
  bool canEditPlayerData(String id) =>
      !visitor && (isAdmin || _organizer || (playerId != null && id == playerId));

  /// Esos cambios se guardan en el servidor (no en este teléfono): el
  /// jugador y la versión web. Llegan a todos al sincronizar.
  bool get editsPlayersOnServer => !canEditPlayers;

  /// Subir o corregir la lista de mazo de un jugador del Top (torneo
  /// terminado): la suya, el jugador; cualquiera, el organizador y el
  /// administrador.
  bool canEditDeckList(String playerId) =>
      !visitor && (isAdmin || _organizer || (this.playerId != null && playerId == this.playerId));

  /// Las listas se guardan en este teléfono (organizador en Android, que las
  /// sube) o en el servidor (jugadores y la versión web).
  bool get savesDeckListsLocally => canManageTournament(isOwner: true);

  /// Ficha de un jugador: todos ven la ficha pública de cualquiera (apodo,
  /// torneos, mazos, winrate). Ver [canSeePersonalData] para lo privado.
  bool canSeePlayerProfile(String id) => true;

  /// Datos personales de una ficha (nombre, teléfono, Konami ID, notas) y sus
  /// penalizaciones: la propia, el administrador y los organizadores.
  bool canSeePersonalData(String id) =>
      isAdmin || role == AppRole.organizer || (playerId != null && id == playerId);

  /// Estadísticas de todos los mazos (matriz de enfrentamientos y ficha de
  /// cada mazo).
  bool get canSeeDeckStats => true;

  /// Partidas oficiales fuera de torneo: crear sesiones, emparejar y anotar
  /// resultados (las ve todo el mundo).
  bool get canManageOfficial => !visitor && (isAdmin || _organizer);

  /// Crear torneos y llevar los propios.
  bool get canCreateTournaments => isAdmin || _organizer;

  /// Ver un torneo: el administrador todos; el organizador los suyos; el
  /// juez aquellos donde lo añadieron; el jugador aquellos donde está (o
  /// estuvo) inscrito.
  bool canSeeTournament({
    bool isOwner = false,
    bool isJudge = false,
    bool isEnrolled = false,
  }) =>
      isAdmin || isOwner || isJudge || isEnrolled;

  /// Configurar el torneo (inscripción, rondas, cerrar…): su organizador.
  bool canManageTournament({required bool isOwner}) =>
      isAdmin || (_organizer && isOwner);

  /// Reportar resultados y poner penalizaciones: el organizador del torneo y
  /// sus jueces.
  bool canReportResults({required bool isOwner, bool isJudge = false}) =>
      canManageTournament(isOwner: isOwner) || isJudge;

  /// Inscribir: el organizador solo busca jugadores dentro de la inscripción
  /// de su torneo (ve el nombre, no la ficha).
  bool canSearchPlayersToEnroll({required bool isOwner}) => canManageTournament(isOwner: isOwner);

  /// Copias .gtcg: el administrador y los organizadores (en Android: en la
  /// web no hay archivos del teléfono).
  bool get canBackup => !webReadOnly && (isAdmin || role == AppRole.organizer);

  /// Cuentas: el administrador todas (y sus roles); el organizador las de su
  /// comunidad y cambia las de jugadores, ayudantes y árbitros (confirmar,
  /// vincular ficha, código de contraseña, borrar y dar o quitar esos roles).
  bool get canManageAccounts => !local && !visitor && (isAdmin || _organizer);

  /// Puede cambiar la cuenta [target] (no la propia para borrarla: eso lo
  /// impide la pantalla). El organizador, las de jugador, ayudante o árbitro.
  bool canManageAccount(AppRole target) =>
      !local && (isAdmin || (_organizer && communityRoles.contains(target)));

  /// Roles que el organizador gestiona en su comunidad: jugador, ayudante y
  /// árbitro (el de organizador y el de administrador, solo el administrador;
  /// un organizador por comunidad).
  static const communityRoles = [AppRole.player, AppRole.helper, AppRole.judge];

  /// Todos los roles: solo el administrador.
  bool get canChangeRoles => isAdmin && !local;

  /// Roles que puede dar: el administrador, todos; el organizador, Jugador o
  /// Ayudante (como mucho 2 ayudantes por comunidad; lo comprueba el
  /// servidor).
  List<AppRole> get rolesToGive => canChangeRoles
      ? AppRole.values
      : _organizer
          ? communityRoles
          : const [];

  /// Ve con qué mazo juega cada uno en un torneo sin terminar: el
  /// administrador, los organizadores y sus jueces ([judging]). El ayudante
  /// que juega ese torneo, no ([enrolled]). Terminado, todos.
  bool canSeeTournamentDecks({required bool finished, required bool judging, bool enrolled = false}) =>
      finished || isAdmin || _organizer || (judging && !(role == AppRole.helper && enrolled));
}
