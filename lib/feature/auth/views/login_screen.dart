// PIC: Farrel - Login Screen - FR-01, FR-20

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/routes/app_routes.dart';
import '../../../config/theme/app_colors.dart';
import '../../../core/resource/widgets/app_logo.dart';
import '../../../data/repositories/session_repository.dart';
import '../bindings/auth_binding.dart';
import '../controllers/login_view_model.dart';

/// Login screen. The route builds one [LoginViewModel] for this screen
/// instance; a test may inject its own. The screen disposes the model it owns.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.viewModel});

  /// Injected model; defaults to the production binding.
  final LoginViewModel? viewModel;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();

  late final LoginViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? AuthBinding.loginViewModel();
    _viewModel.onStart();
  }

  @override
  void dispose() {
    if (_ownsViewModel) {
      _viewModel.onClose();
      _viewModel.dispose();
    }
    super.dispose();
  }

  Future<void> _submitLogin() async {
    if (!_formKey.currentState!.validate() || _viewModel.isSubmitting) return;
    final role = await _viewModel.submitCurrent();
    if (!mounted) return;
    if (role == null) {
      Get.snackbar(
        'Login Failed',
        _viewModel.errorMessage ?? 'Login gagal',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: AppColors.error,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
      return;
    }
    Get.offNamed(
      role == 'admin' ? AppRoutes.adminDashboard : AppRoutes.studentHome,
    );
  }

  void _openRegister() {
    Get.toNamed(AppRoutes.register);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildBrand(),
                    const SizedBox(height: 40),

                    Obx(
                      () =>
                          SessionRepository.instance.status ==
                              SessionStatus.unavailable
                          ? Padding(
                              padding: const EdgeInsets.only(bottom: 20),
                              child: _SessionUnavailableCard(
                                onRetry:
                                    SessionRepository.instance.retryRestore,
                                onLogout: SessionRepository.instance.logout,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),

                    Text(
                      'Welcome Back!',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Masuk untuk mulai memesan ruangan kampus.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 28),

                    const _FieldLabel('Email atau NIM/NIP'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _viewModel.identityController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'Masukkan email atau NIM/NIP',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Email atau NIM/NIP wajib diisi';
                        }
                        return null;
                      },
                    ),

                    const SizedBox(height: 20),
                    const _FieldLabel('Kata Sandi'),
                    const SizedBox(height: 8),
                    Obx(
                      () => TextFormField(
                        controller: _viewModel.passwordController,
                        obscureText: _viewModel.obscurePassword.value,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          hintText: 'Masukkan kata sandi',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: _viewModel.obscurePassword.value
                                ? 'Tampilkan kata sandi'
                                : 'Sembunyikan kata sandi',
                            onPressed: _viewModel.toggleObscurePassword,
                            icon: Icon(
                              _viewModel.obscurePassword.value
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Kata sandi wajib diisi';
                          }
                          return null;
                        },
                      ),
                    ),

                    const SizedBox(height: 24),
                    Obx(
                      () => ElevatedButton(
                        onPressed: _viewModel.isSubmitting
                            ? null
                            : _submitLogin,
                        child: _viewModel.isSubmitting
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Masuk'),
                      ),
                    ),

                    const SizedBox(height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Flexible(
                          child: Text(
                            'Belum punya akun?',
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ),
                        TextButton(
                          onPressed: _openRegister,
                          child: const Text('Daftar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrand() {
    return Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.20),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const AppLogo(size: 64),
        ),
        const SizedBox(height: 12),
        const Text(
          'SINI-GAN',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Campus Room Booking',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
      ],
    );
  }
}

class _SessionUnavailableCard extends StatelessWidget {
  const _SessionUnavailableCard({
    required this.onRetry,
    required this.onLogout,
  });

  final Future<void> Function() onRetry;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Sesi belum terverifikasi',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Server tidak dapat dihubungi. Coba lagi atau keluar untuk masuk '
            'ulang.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: onRetry,
                  child: const Text('Coba Lagi'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: onLogout,
                  child: const Text('Keluar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
        fontSize: 13,
      ),
    );
  }
}
