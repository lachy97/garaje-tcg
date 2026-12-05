import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/auth/account.dart';
import 'package:garaje_tcg/core/auth/auth_api.dart';
import 'package:garaje_tcg/core/auth/auth_rules.dart';
import 'package:garaje_tcg/core/auth/local_auth_api.dart';
import 'package:garaje_tcg/core/auth/permissions.dart';

void main() {
  group('AuthRules', () {
    test('usuario', () {
      expect(AuthRules.validateUsername('Lachy_97'), isNull);
      expect(AuthRules.normalizeUsername('  Lachy_97 '), 'lachy_97');
      expect(AuthRules.validateUsername('ab'), isNotNull);
      expect(AuthRules.validateUsername('con espacio'), isNotNull);
      expect(AuthRules.validateUsername('niño'), isNotNull);
    });

    test('solo Gmail', () {
      expect(AuthRules.validateEmail('Lachy@Gmail.com'), isNull);
      expect(AuthRules.normalizeEmail(' Lachy@GoogleMail.com '), 'lachy@gmail.com');
      expect(AuthRules.validateEmail('lachy@nauta.cu'), isNotNull);
      expect(AuthRules.validateEmail(''), isNotNull);
    });

    test('contraseña, teléfono y código', () {
      expect(AuthRules.validatePassword('abc12345'), isNull);
      expect(AuthRules.validatePassword('abcdefgh'), isNotNull);
      expect(AuthRules.validatePassword('a1'), isNotNull);
      expect(AuthRules.validatePhone(''), isNull);
      expect(AuthRules.validatePhone('+53 5123 4567'), isNull);
      expect(AuthRules.validatePhone('abc'), isNotNull);
      expect(AuthRules.validateCode('123456'), isNull);
      expect(AuthRules.validateCode('12345'), isNotNull);
    });
  });

  group('LocalAuthApi', () {
    late DateTime now;
    late List<String> codes;
    late LocalAuthApi api;
    var admin = true;

    setUp(() {
      now = DateTime(2026, 11, 9, 10);
      codes = ['111111', '222222', '333333', '444444', '555555', '666666'];
      admin = true;
      api = LocalAuthApi(
        MemoryAuthStore(),
        now: () => now,
        newCode: () => codes.removeAt(0),
        isAdminDevice: () async => admin,
        hashIterations: 10,
      );
    });

    Future<Session> registerAndVerify(String user, String email) async {
      await api.register(username: user, email: email, password: 'clave1234', nickname: user);
      final code = (await api.outbox()).first.code;
      return api.verifyEmail(email: email, code: code);
    }

    test('registro, verificación y login con usuario o Gmail', () async {
      await api.register(
          username: 'Lachy', email: 'lachy@gmail.com', password: 'clave1234', nickname: 'Lachy');
      // Sin verificar no puede entrar.
      await expectLater(api.login(identifier: 'lachy', password: 'clave1234'),
          throwsA(isA<UnverifiedAccountException>()));
      final sent = (await api.outbox()).first;
      expect(sent.to, 'lachy@gmail.com');
      expect(sent.code, '111111');

      final s = await api.verifyEmail(email: 'lachy@gmail.com', code: '111111');
      expect(s.account.verified, isTrue);
      // Primera cuenta en el teléfono del administrador → Administrador.
      expect(s.account.role, AppRole.admin);
      expect(s.expiresAt, now.add(const Duration(days: 30)));

      final byUser = await api.login(identifier: 'LACHY', password: 'clave1234');
      expect(byUser.account.username, 'lachy');
      final byMail = await api.login(identifier: 'Lachy@gmail.com', password: 'clave1234');
      expect(byMail.account.id, byUser.account.id);
      await expectLater(api.login(identifier: 'lachy', password: 'otra12345'), throwsA(isA<AuthException>()));
    });

    test('usuario y Gmail únicos; las demás cuentas son Jugador', () async {
      await registerAndVerify('lachy', 'lachy@gmail.com');
      now = now.add(const Duration(minutes: 2));
      await expectLater(
          api.register(username: 'LACHY', email: 'otro@gmail.com', password: 'clave1234', nickname: 'x'),
          throwsA(isA<AuthException>()));
      await expectLater(
          api.register(username: 'otro', email: 'LACHY@gmail.com', password: 'clave1234', nickname: 'x'),
          throwsA(isA<AuthException>()));
      final s = await registerAndVerify('leo', 'leo@gmail.com');
      expect(s.account.role, AppRole.player);
    });

    test('código: 5 intentos, vence a los 15 min, 3 por hora', () async {
      admin = false;
      await api.register(username: 'leo', email: 'leo@gmail.com', password: 'clave1234', nickname: 'Leo');
      for (var i = 0; i < 4; i++) {
        await expectLater(api.verifyEmail(email: 'leo@gmail.com', code: '000000'),
            throwsA(isA<AuthException>()));
      }
      // El 5º fallo consume el código: ya no sirve ni el bueno.
      await expectLater(api.verifyEmail(email: 'leo@gmail.com', code: '000000'),
          throwsA(isA<AuthException>()));
      await expectLater(api.verifyEmail(email: 'leo@gmail.com', code: '111111'),
          throwsA(isA<AuthException>()));

      // Reenviar: hay que esperar 60 s.
      await expectLater(api.resendVerification('leo@gmail.com'), throwsA(isA<AuthException>()));
      now = now.add(const Duration(seconds: 61));
      await api.resendVerification('leo@gmail.com'); // 222222
      now = now.add(const Duration(minutes: 16));
      await expectLater(api.verifyEmail(email: 'leo@gmail.com', code: '222222'),
          throwsA(isA<AuthException>()));

      await api.resendVerification('leo@gmail.com'); // 333333 (3º de la hora)
      now = now.add(const Duration(seconds: 61));
      await expectLater(api.resendVerification('leo@gmail.com'), throwsA(isA<AuthException>()));
      final s = await api.verifyEmail(email: 'leo@gmail.com', code: '333333');
      expect(s.account.verified, isTrue);
    });

    test('olvido de contraseña con código', () async {
      final old = await registerAndVerify('lachy', 'lachy@gmail.com');
      now = now.add(const Duration(minutes: 2));
      final mail = await api.requestPasswordReset('lachy');
      expect(mail, 'lachy@gmail.com');
      final code = (await api.outbox()).first.code;
      expect((await api.outbox()).first.purpose, 'reset');
      await api.resetPassword(identifier: 'lachy', code: code, newPassword: 'nueva9876');
      await expectLater(api.login(identifier: 'lachy', password: 'clave1234'), throwsA(isA<AuthException>()));
      expect((await api.login(identifier: 'lachy', password: 'nueva9876')).account.username, 'lachy');
      // Las sesiones anteriores quedan cerradas.
      await expectLater(api.me(old), throwsA(isA<AuthException>()));
    });

    test('administrador: roles, vincular ficha, verificar a mano', () async {
      final adminS = await registerAndVerify('lachy', 'lachy@gmail.com');
      now = now.add(const Duration(minutes: 2));
      await api.register(username: 'leo', email: 'leo@gmail.com', password: 'clave1234', nickname: 'Leo');
      final accounts = await api.listAccounts(adminS);
      final leo = accounts.firstWhere((a) => a.username == 'leo');
      expect(leo.verified, isFalse);

      await api.verifyManually(adminS, accountId: leo.id);
      final org = await api.setRole(adminS, accountId: leo.id, role: AppRole.organizer);
      expect(org.role, AppRole.organizer);
      final linked = await api.linkPlayer(adminS, accountId: leo.id, playerId: 'p1');
      expect(linked.playerId, 'p1');
      // Una ficha solo puede tener una cuenta.
      await expectLater(api.linkPlayer(adminS, accountId: adminS.account.id, playerId: 'p1'),
          throwsA(isA<AuthException>()));
      // No puede quitarse el rol a sí mismo.
      await expectLater(api.setRole(adminS, accountId: adminS.account.id, role: AppRole.player),
          throwsA(isA<AuthException>()));

      // Un jugador no puede usar las funciones de administrador.
      final leoS = await api.login(identifier: 'leo', password: 'clave1234');
      await expectLater(api.listAccounts(leoS), throwsA(isA<AuthException>()));
      expect((await api.me(leoS)).playerId, 'p1');
    });

    test('la sesión vence a los 30 días', () async {
      final s = await registerAndVerify('lachy', 'lachy@gmail.com');
      now = now.add(const Duration(days: 31));
      expect(s.isExpired(now), isTrue);
      await expectLater(api.me(s), throwsA(isA<AuthException>()));
    });
  });

  group('Permissions', () {
    test('modo local: todo permitido', () {
      const p = Permissions.local();
      expect(p.canSeeAllPlayers, isTrue);
      expect(p.canCreateTournaments, isTrue);
      expect(p.canSeePlayerProfile('x'), isTrue);
      expect(p.canManageAccounts, isFalse); // sin cuenta no hay cuentas que gestionar
    });

    test('jugador: lo suyo y lo público (sin licencias)', () {
      const p = Permissions(role: AppRole.player, playerId: 'me');
      expect(p.canSeeRanking && p.canSeeTierList, isTrue);
      expect(p.canSeePlayerProfile('me'), isTrue);
      // Ficha pública de otros, sí; sus datos personales, no.
      expect(p.canSeePlayerProfile('otro'), isTrue);
      expect(p.canSeePersonalData('me'), isTrue);
      expect(p.canSeePersonalData('otro'), isFalse);
      expect(p.canSeeAllPlayers, isFalse);
      expect(p.canEditPlayers, isFalse);
      expect(p.canSeeDeckStats, isTrue, reason: 'ya no hay licencia: estadísticas para todos');
      expect(p.canSeeTournament(isEnrolled: true), isTrue);
      expect(p.canSeeTournament(), isFalse);
      expect(p.canCreateTournaments, isFalse);
      expect(p.canBackup, isFalse);
    });

    test('visitante (sin cuenta): solo consulta', () {
      const p = Permissions.visitor();
      expect(p.visitor, isTrue);
      expect(p.canSeeRanking && p.canSeeDeckStats, isTrue);
      expect(p.canCreateTournaments || p.canEditPlayers || p.canSeeAllPlayers || p.canBackup, isFalse);
      expect(p.canManageTournament(isOwner: true), isFalse);
      expect(p.canSeePersonalData('x'), isFalse);
    });

    test('organizador: lleva sus torneos, ve y edita las fichas; juez arbitra', () {
      const org = Permissions(role: AppRole.organizer);
      expect(org.canCreateTournaments, isTrue);
      expect(org.canManageTournament(isOwner: true), isTrue);
      expect(org.canManageTournament(isOwner: false), isFalse);
      expect(org.canSeeAllPlayers && org.canEditPlayers, isTrue);
      expect(org.canSeePersonalData('cualquiera'), isTrue, reason: 'el organizador ve el teléfono');

      const juez = Permissions(role: AppRole.judge);
      expect(juez.canReportResults(isOwner: false, isJudge: true), isTrue);
      expect(juez.canReportResults(isOwner: false), isFalse);
      expect(juez.canManageTournament(isOwner: false), isFalse);
    });

    test('versión web: el organizador lleva torneos como en Android (sin copias .gtcg)', () {
      const p = Permissions(role: AppRole.organizer, webReadOnly: true);
      expect(p.canCreateTournaments && p.canManageTournament(isOwner: true) && p.canEditPlayers, isTrue);
      expect(p.canBackup, isFalse);
      expect(p.canSeeAllPlayers && p.canSeeDeckStats, isTrue);
      expect(p.canReportResults(isOwner: false, isJudge: true), isTrue);
    });

    test('administrador con cuenta', () {
      const p = Permissions(role: AppRole.admin);
      expect(p.canSeeAllPlayers && p.canManageAccounts && p.canSeeDeckStats, isTrue);
    });

    test('fichas: cada jugador edita la suya; organizador y admin cualquiera', () {
      const p = Permissions(role: AppRole.player, playerId: 'me');
      expect(p.canEditPlayerData('me'), isTrue);
      expect(p.canEditPlayerData('otro'), isFalse);
      expect(p.editsPlayersOnServer, isTrue, reason: 'el jugador guarda en el servidor');
      const org = Permissions(role: AppRole.organizer);
      expect(org.canEditPlayerData('otro') && !org.editsPlayersOnServer, isTrue);
      const web = Permissions(role: AppRole.organizer, webReadOnly: true);
      expect(web.canEditPlayerData('otro') && !web.editsPlayersOnServer, isTrue);
      expect(const Permissions.visitor().canEditPlayerData('x'), isFalse);
    });

    test('listas del Top: la suya el jugador; todas organizador y admin', () {
      const p = Permissions(role: AppRole.player, playerId: 'me');
      expect(p.canEditDeckList('me') && !p.canEditDeckList('otro'), isTrue);
      expect(p.savesDeckListsLocally, isFalse, reason: 'el jugador la sube al servidor');
      const org = Permissions(role: AppRole.organizer);
      expect(org.canEditDeckList('otro') && org.savesDeckListsLocally, isTrue);
      const web = Permissions(role: AppRole.admin, webReadOnly: true);
      expect(web.canEditDeckList('otro') && web.savesDeckListsLocally, isTrue);
      expect(const Permissions.visitor().canEditDeckList('x'), isFalse);
    });
  });
}
