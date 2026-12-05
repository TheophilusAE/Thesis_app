import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_app/providers/auth_provider.dart';
import 'package:my_app/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

class _MockService extends Mock implements SupabaseService {}

void main() {
  late _MockService service;
  late AuthProvider auth;
  late StreamController<sb.AuthState> events;

  final session = sb.Session(
    accessToken: 'a',
    tokenType: 'bearer',
    user: const sb.User(
      id: 'u1',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    ),
  );
  final signedIn = sb.AuthState(sb.AuthChangeEvent.signedIn, session);

  setUp(() {
    service = _MockService();
    events = StreamController<sb.AuthState>.broadcast();
    when(() => service.onAuthStateChange()).thenAnswer((_) => events.stream);
    when(() => service.signOut()).thenAnswer((_) async {});
    when(() => service.signOutThisDevice()).thenAnswer((_) async {});
    when(() => service.updatePassword(any())).thenAnswer((_) async {});
    // Like the real client: verifying the code fires signedIn.
    when(() => service.verifyRecoveryCode(
          email: any(named: 'email'),
          code: any(named: 'code'),
        )).thenAnswer((_) async => events.add(signedIn));
    when(() => service.getUserProfile(any())).thenAnswer((_) async => {
          'id': 'u1',
          'roles': ['jemaat'],
          'membership_status': 'active',
        });
    auth = AuthProvider(service: service)..init();
  });

  tearDown(() => events.close());

  Future<bool> verifyCode() => auth.verifyResetCode(email: 'a@b.com', code: '123456');

  test('a verified code does not log the user into the app', () async {
    expect(await verifyCode(), isTrue);
    await pumpEventQueue();
    expect(auth.isLoggedIn, isFalse);
    verifyNever(() => service.getUserProfile(any()));
  });

  test('saving signs out everywhere, after which normal logins work', () async {
    await verifyCode();
    expect(await auth.completePasswordReset('baru123'), isTrue);
    verify(() => service.updatePassword('baru123')).called(1);
    verify(() => service.signOut()).called(1);
    await pumpEventQueue();
    expect(auth.isLoggedIn, isFalse);

    events.add(signedIn);
    await pumpEventQueue();
    expect(auth.isLoggedIn, isTrue);
  });

  test('a rejected password keeps the verified code for a retry', () async {
    await verifyCode();
    when(() => service.updatePassword('lama123')).thenThrow(const sb.AuthException(
      'New password should be different from the old password.',
      statusCode: '422',
    ));
    expect(await auth.completePasswordReset('lama123'), isFalse);
    expect(auth.lastMessage, contains('berbeda dari kata sandi lama'));
    verifyNever(() => service.signOut());
    expect(await auth.completePasswordReset('baru123'), isTrue);
  });

  test('a failed sign-out never reports the saved password as failed', () async {
    await verifyCode();
    when(() => service.signOut()).thenThrow(Exception('network'));
    expect(await auth.completePasswordReset('baru123'), isTrue);
  });

  test('a wrong code gives a clear message', () async {
    when(() => service.verifyRecoveryCode(
          email: any(named: 'email'),
          code: any(named: 'code'),
        )).thenThrow(const sb.AuthException(
      'Token has expired or is invalid',
      statusCode: '403',
    ));
    expect(await verifyCode(), isFalse);
    expect(auth.lastMessage, contains('Kode salah atau sudah kedaluwarsa'));
  });

  test('cancelling ends only this session and changes no password', () async {
    await verifyCode();
    await auth.cancelPasswordReset();
    verify(() => service.signOutThisDevice()).called(1);
    verifyNever(() => service.signOut());
    verifyNever(() => service.updatePassword(any()));
  });

  test('cancelling without a verified code never signs anyone out', () async {
    await auth.cancelPasswordReset();
    verifyNever(() => service.signOutThisDevice());
  });

  for (final (error, expected) in const [
    ('Email address "a@b.com" cannot be used as it is not authorized', 'hubungi admin'),
    ('Error sending recovery email', 'hubungi admin'),
    ('For security purposes, you can only request this after 42 seconds.', 'satu menit'),
    ('email rate limit exceeded', 'Terlalu banyak percobaan'),
  ]) {
    test('send failure is reported: $error', () async {
      when(() => service.resetPassword(any()))
          .thenThrow(sb.AuthException(error, statusCode: '429'));
      expect(await auth.forgotPassword('a@b.com'), isFalse);
      expect(auth.lastMessage, contains(expected));
    });
  }
}
