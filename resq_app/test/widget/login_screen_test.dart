import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:resq_link/features/auth/providers/auth_provider.dart';
import 'package:resq_link/features/auth/screens/forgot_password_screen.dart';
import 'package:resq_link/features/auth/screens/login_screen.dart';

void main() {
  testWidgets('LoginScreen renders fields and sign in button', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [ChangeNotifierProvider(create: (_) => AuthProvider())],
        child: const MaterialApp(home: LoginScreen()),
      ),
    );

    expect(find.text('ResQ'), findsOneWidget);
    expect(find.text('Email or Mobile Number'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });

  testWidgets(
    'ForgotPasswordScreen accepts a contact before requesting a code',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [ChangeNotifierProvider(create: (_) => AuthProvider())],
          child: const MaterialApp(home: ForgotPasswordScreen()),
        ),
      );

      expect(find.text('Email or Mobile Number'), findsOneWidget);
      expect(find.text('Request Recovery Code'), findsOneWidget);
    },
  );
}
