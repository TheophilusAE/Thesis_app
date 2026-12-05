import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_app/providers/auth_provider.dart';
import 'package:my_app/screens/login_screen.dart';
import 'package:my_app/services/supabase_service.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

class _MockService extends Mock implements SupabaseService {}

void main() {
  late _MockService service;

  setUp(() {
    service = _MockService();
    when(() => service.resetPassword(any())).thenAnswer((_) async {});
    when(() => service.verifyRecoveryCode(
          email: any(named: 'email'),
          code: any(named: 'code'),
        )).thenAnswer((_) async {});
    when(() => service.updatePassword(any())).thenAnswer((_) async {});
    when(() => service.signOut()).thenAnswer((_) async {});
    when(() => service.signOutThisDevice()).thenAnswer((_) async {});
  });

  Finder field(String key) =>
      find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextFormField));

  Future<void> tapText(WidgetTester tester, String label) async {
    // 'Kirim Kode' etc. can also be a title: the button is the last match.
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  Future<void> openReset(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(service: service),
        child: const MaterialApp(home: LoginScreen()),
      ),
    );
    await tapText(tester, 'Lupa Kata Sandi?');
  }

  Future<void> toCode(WidgetTester tester) async {
    await openReset(tester);
    await tester.enterText(field('email'), ' budi@example.com ');
    await tapText(tester, 'Kirim Kode');
  }

  Future<void> toPassword(WidgetTester tester) async {
    await toCode(tester);
    await tester.enterText(field('code'), '123456');
    await tapText(tester, 'Verifikasi Kode');
  }

  testWidgets('full flow returns to login with the email filled in', (tester) async {
    await toPassword(tester);
    await tester.enterText(field('password'), 'baru123');
    await tester.enterText(field('confirm'), 'baru123');
    await tapText(tester, 'Simpan Kata Sandi');

    verify(() => service.resetPassword('budi@example.com')).called(1);
    verify(() => service.verifyRecoveryCode(email: 'budi@example.com', code: '123456'))
        .called(1);
    verify(() => service.updatePassword('baru123')).called(1);
    verifyNever(() => service.signOutThisDevice());
    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('budi@example.com'), findsOneWidget);
    expect(find.textContaining('Kata sandi berhasil diubah'), findsOneWidget);
  });

  testWidgets('invalid email never reaches the server', (tester) async {
    await openReset(tester);
    await tester.enterText(field('email'), 'budi');
    await tapText(tester, 'Kirim Kode');
    expect(find.text('Format email tidak valid'), findsOneWidget);
    verifyNever(() => service.resetPassword(any()));
  });

  testWidgets('a send failure stays on the email step', (tester) async {
    when(() => service.resetPassword(any()))
        .thenThrow(const AuthException('Error sending recovery email'));
    await toCode(tester);
    expect(find.textContaining('hubungi admin gereja'), findsOneWidget);
    expect(field('email'), findsOneWidget);
    expect(field('code'), findsNothing);
  });

  testWidgets('resend is locked during the cooldown', (tester) async {
    await toCode(tester);
    await tester.tap(find.textContaining('Kirim ulang kode ('));
    await tester.pump();
    verify(() => service.resetPassword(any())).called(1);

    for (var i = 0; i < 61; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.tap(find.text('Kirim ulang kode'));
    await tester.pump();
    verify(() => service.resetPassword(any())).called(1);
  });

  testWidgets('mismatched passwords are refused', (tester) async {
    await toPassword(tester);
    await tester.enterText(field('password'), 'baru123');
    await tester.enterText(field('confirm'), 'baru124');
    await tapText(tester, 'Simpan Kata Sandi');
    expect(find.text('Kata sandi tidak sama'), findsOneWidget);
    verifyNever(() => service.updatePassword(any()));
  });

  testWidgets('leaving after verifying drops the temporary session', (tester) async {
    await toPassword(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    verify(() => service.signOutThisDevice()).called(1);
    verifyNever(() => service.updatePassword(any()));
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a small phone at 200% text without overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await toPassword(tester);
    expect(field('confirm'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
