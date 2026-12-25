import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_typography.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/services/seasonal_logo_service.dart';
import '../domain/auth_state.dart';
import 'auth_controller.dart';

/// شاشة تسجيل الدخول وفق إطار Figma 4:612 وحالاته (11:1883، 11:1908، 11:1933، 11:1958، 11:1983).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await ref.read(authControllerProvider.notifier).signIn(
          username: _usernameController.text.trim(),
          password: _passwordController.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    final logo = ref.watch(seasonalLogoProvider);
    final authState = ref.watch(authControllerProvider);
    final isLoading = authState.status == AuthStatus.checking;
    final statusMessage = _resolveStatusMessage(authState);

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.screenMargin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // هوية شاشة الدخول (Figma 11:2067)
              Container(
                width: 104,
                height: 104,
                margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.surface,
                  border: Border.all(color: AppColors.border, width: 1.5),
                ),
                alignment: Alignment.center,
                child: ClipOval(
                  child: Image.asset(
                    logo.assetPath,
                    width: 104,
                    height: 104,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              Text(
                AppConstants.schoolName,
                style: AppTypography.screenTitle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                AppConstants.schoolSubtitle,
                style: AppTypography.secondary,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),

              // بطاقة نموذج تسجيل الدخول (Figma 11:2072)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('تسجيل الدخول', style: AppTypography.display),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'استعمل حساب العمل المسند إليك.',
                          style: AppTypography.secondary,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (statusMessage != null) ...[
                          _StatusBanner(
                            message: statusMessage,
                            isWarning: authState.status == AuthStatus.disabled,
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        Text('اسم المستخدم', style: AppTypography.label),
                        const SizedBox(height: AppSpacing.xs),
                        TextFormField(
                          controller: _usernameController,
                          enabled: !isLoading,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            hintText: 'أدخل اسم المستخدم',
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'يرجى إدخال اسم المستخدم';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text('كلمة المرور', style: AppTypography.label),
                        const SizedBox(height: AppSpacing.xs),
                        TextFormField(
                          controller: _passwordController,
                          enabled: !isLoading,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) {
                            if (!isLoading) _submit();
                          },
                          decoration: InputDecoration(
                            hintText: 'أدخل كلمة المرور',
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'إظهار كلمة المرور'
                                  : 'إخفاء كلمة المرور',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: isLoading
                                  ? null
                                  : () => setState(() =>
                                      _obscurePassword = !_obscurePassword),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'يرجى إدخال كلمة المرور';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ElevatedButton(
                          onPressed: isLoading ? null : _submit,
                          child: isLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('تسجيل الدخول'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'نسيت كلمة المرور؟ تواصل مع المعلم خالد غادة',
                style: AppTypography.secondary,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _resolveStatusMessage(AuthState state) {
    if (state.status == AuthStatus.disabled ||
        state.status == AuthStatus.sessionExpired ||
        (state.status == AuthStatus.unauthenticated &&
            state.errorMessage != null)) {
      return state.errorMessage;
    }
    return null;
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.message,
    this.isWarning = false,
  });

  final String message;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final color = isWarning ? AppColors.warning : AppColors.error;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: color, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.secondary.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
