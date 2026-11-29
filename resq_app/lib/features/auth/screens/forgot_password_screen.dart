import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../../../widgets/custom_button.dart';
import '../../../widgets/custom_textfield.dart';
import '../../../core/constants/app_colors.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({Key? key}) : super(key: key);

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _identifierController = TextEditingController();
  final _otpController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  int _stage = 0;
  int _resendSeconds = 0;
  bool _loading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String? _resetToken;
  Timer? _resendTimer;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _identifierController.dispose();
    _otpController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? AppColors.severityCritical
            : AppColors.success,
      ),
    );
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  bool _isValidIdentifier(String value) {
    final identifier = value.trim();
    final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
    final phoneDigits = identifier.replaceAll(RegExp(r'[\s().-]'), '');
    final phonePattern = RegExp(r'^(?:\+91|0091)?[6-9]\d{9}$');
    return emailPattern.hasMatch(identifier) ||
        phonePattern.hasMatch(phoneDigits);
  }

  Future<void> _requestRecoveryCode() async {
    final identifier = _identifierController.text.trim();
    if (!_isValidIdentifier(identifier)) {
      _showSnack(
        'Enter a valid email address or Indian mobile number.',
        isError: true,
      );
      return;
    }

    setState(() => _loading = true);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final requestReceived = await authProvider.forgotPassword(identifier);
    if (!mounted) return;
    setState(() => _loading = false);

    if (!requestReceived) {
      _showSnack(
        authProvider.errorMessage ??
            'The recovery request could not be processed.',
        isError: true,
      );
      return;
    }

    setState(() => _stage = 1);
    _startResendCountdown();
  }

  Future<void> _verifyRecoveryCode() async {
    if (!RegExp(r'^\d{6}$').hasMatch(_otpController.text.trim())) {
      _showSnack('Enter the six-digit recovery code.', isError: true);
      return;
    }

    setState(() => _loading = true);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = await authProvider.verifyResetOtp(
      _identifierController.text.trim(),
      _otpController.text.trim(),
    );
    if (!mounted) return;
    setState(() => _loading = false);

    if (token == null) {
      _showSnack(
        authProvider.errorMessage ?? 'The recovery code could not be verified.',
        isError: true,
      );
      return;
    }

    setState(() {
      _resetToken = token;
      _stage = 2;
    });
  }

  Future<void> _resetPassword() async {
    final newPassword = _passwordController.text;
    if (newPassword.length < 6 || newPassword.length > 128) {
      _showSnack(
        'Password must be between 6 and 128 characters.',
        isError: true,
      );
      return;
    }
    if (newPassword != _confirmPasswordController.text) {
      _showSnack('Passwords do not match.', isError: true);
      return;
    }

    final resetToken = _resetToken;
    if (resetToken == null) {
      _showSnack('Verify your recovery code first.', isError: true);
      return;
    }

    setState(() => _loading = true);
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final success = await authProvider.resetPassword(
      _identifierController.text.trim(),
      resetToken,
      newPassword,
    );
    if (!mounted) return;
    setState(() => _loading = false);

    if (success) {
      _showSnack('Password reset successful. You can now log in.');
      Navigator.pop(context);
    } else {
      _showSnack(
        authProvider.errorMessage ?? 'The password could not be reset.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final instruction = switch (_stage) {
      0 => 'Enter your registered email address or Indian mobile number.',
      1 => 'If an account exists, a recovery code may arrive at your contact. This response does not confirm delivery.',
      _ => 'Choose a new password for your account.',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Reset Password')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Forgot Your Password?',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              instruction,
              style: const TextStyle(fontSize: 14, color: Colors.white70),
            ),
            const SizedBox(height: 24),
            CustomTextField(
              controller: _identifierController,
              labelText: 'Email or Mobile Number',
              prefixIcon: Icons.alternate_email,
              keyboardType: TextInputType.text,
              enabled: _stage == 0,
            ),
            if (_stage == 1) ...[
              const SizedBox(height: 24),
              CustomTextField(
                controller: _otpController,
                labelText: 'Six-digit Recovery Code',
                prefixIcon: Icons.lock_clock_outlined,
                keyboardType: TextInputType.number,
              ),
            ],
            if (_stage == 2) ...[
              const SizedBox(height: 24),
              CustomTextField(
                controller: _passwordController,
                labelText: 'New Password',
                prefixIcon: Icons.lock_outline,
                obscureText: _obscurePassword,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _confirmPasswordController,
                labelText: 'Confirm New Password',
                prefixIcon: Icons.lock_outline,
                obscureText: _obscureConfirmPassword,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureConfirmPassword
                        ? Icons.visibility_off
                        : Icons.visibility,
                  ),
                  onPressed: () => setState(
                    () => _obscureConfirmPassword = !_obscureConfirmPassword,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            if (_stage == 0)
              CustomButton(
                text: 'Request Recovery Code',
                isLoading: _loading,
                onPressed: _requestRecoveryCode,
              )
            else if (_stage == 1)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CustomButton(
                    text: 'Verify Code',
                    isLoading: _loading,
                    onPressed: _verifyRecoveryCode,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _loading || _resendSeconds > 0
                        ? null
                        : _requestRecoveryCode,
                    child: Text(
                      _resendSeconds > 0
                          ? 'Resend code in ${_resendSeconds}s'
                          : 'Resend recovery code',
                    ),
                  ),
                ],
              )
            else
              CustomButton(
                text: 'Reset Password',
                isLoading: _loading,
                onPressed: _resetPassword,
              ),
          ],
        ),
      ),
    );
  }
}
