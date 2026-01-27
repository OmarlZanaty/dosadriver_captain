/*
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_input.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _auth = AuthService();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool isLogin = true;
  bool loading = false;
  bool _obscurePassword = true;

  Future<void> submit() async {
    if (loading) return;
    setState(() => loading = true);

    try {
      if (isLogin) {
        await _auth.login(
          _email.text.trim(),
          _password.text.trim(),
        );
      } else {
        await _auth.registerCaptain(
          _email.text.trim(),
          _password.text.trim(),
        );
      }
      // ✅ DO NOT NAVIGATE
      // Splash/AuthGate will handle it
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const SizedBox(height: 60),
              Image.asset('assets/logo.png', width: 140),
              const SizedBox(height: 32),
              Text(
                isLogin ? 'Welcome Back' : 'Create Captain Account',
                style: AppTextStyles.headline1,
              ),
              const SizedBox(height: 8),
              Text(
                isLogin
                    ? 'Login to continue'
                    : 'Register as Captain',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: 40),

              CustomInput(
                controller: _email,
                hintText: 'Email',
                prefixIcon: Icons.email_outlined,
              ),
              const SizedBox(height: 16),

              CustomInput(
                controller: _password,
                hintText: 'Password',
                prefixIcon: Icons.lock_outline,
                obscureText: _obscurePassword,
                suffixIcon: _obscurePassword
                    ? Icons.visibility_off
                    : Icons.visibility,
                onSuffixTap: () {
                  setState(() => _obscurePassword = !_obscurePassword);
                },
              ),

              const SizedBox(height: 24),

              PrimaryButton(
                text: isLogin ? 'Login' : 'Register',
                isLoading: loading,
                onPressed: submit,
              ),

              const SizedBox(height: 24),

              GestureDetector(
                onTap: () {
                  setState(() => isLogin = !isLogin);
                },
                child: Text(
                  isLogin
                      ? "Don't have an account? Sign up"
                      : "Already have an account? Login",
                  style: AppTextStyles.link,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
*/
