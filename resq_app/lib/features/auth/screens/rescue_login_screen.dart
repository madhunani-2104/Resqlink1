import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_textfield.dart';
import '../providers/auth_provider.dart';
import 'rescue_register_screen.dart';
import '../../rescue_team/screens/rescue_team_portal_screen.dart';

class RescueLoginScreen extends StatefulWidget {
  static const routeName = '/rescue-login';

  const RescueLoginScreen({Key? key}) : super(key: key);

  @override
  State<RescueLoginScreen> createState() => _RescueLoginScreenState();
}

class _RescueLoginScreenState extends State<RescueLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _identifierController = TextEditingController();
  final _passwordController = TextEditingController();

  Future<void> _submitLogin() async {
    if (!_formKey.currentState!.validate()) return;

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final success = await authProvider.rescueLogin(
      _identifierController.text.trim(),
      _passwordController.text,
    );

    if (!mounted) return;

    if (success) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const RescueTeamPortalScreen()),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            authProvider.errorMessage ?? 'Rescue team login failed',
          ),
          backgroundColor: AppColors.primary,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Rescue Team Login')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  const Icon(
                    Icons.shield_rounded,
                    size: 76,
                    color: AppColors.headerBlue,
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Rescue Team Portal',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 28),
                  CustomTextField(
                    controller: _identifierController,
                    labelText: 'Team Email or Mobile Number',
                    prefixIcon: Icons.alternate_email,
                    keyboardType: TextInputType.text,
                    validator: (value) {
                      final identifier = value?.trim() ?? '';
                      final emailPattern = RegExp(
                        r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                      );
                      final phonePattern = RegExp(
                        r'^(?:\+91|0091)?[6-9]\d{9}$',
                      );
                      final phone = identifier.replaceAll(
                        RegExp(r'[\s().-]'),
                        '',
                      );
                      return emailPattern.hasMatch(identifier) ||
                              phonePattern.hasMatch(phone)
                          ? null
                          : 'Enter a valid email or Indian mobile number';
                    },
                  ),
                  const SizedBox(height: 16),
                  CustomTextField(
                    controller: _passwordController,
                    labelText: 'Password',
                    prefixIcon: Icons.lock_outline,
                    obscureText: true,
                    validator: (val) =>
                        val != null && val.length >= 6 && val.length <= 128
                        ? null
                        : 'Password must be 6-128 characters',
                  ),
                  const SizedBox(height: 24),
                  CustomButton(
                    text: 'Enter Rescue Dashboard',
                    isLoading: authProvider.status == AuthStatus.authenticating,
                    onPressed: _submitLogin,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => Navigator.pushNamed(
                      context,
                      RescueRegisterScreen.routeName,
                    ),
                    child: const Text('Register Rescue Team Account'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
