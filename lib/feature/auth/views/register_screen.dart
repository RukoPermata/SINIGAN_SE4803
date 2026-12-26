// PIC: Farrel - Register Screen - FR-01

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../config/routes/app_routes.dart';
import '../../../config/theme/app_colors.dart';
import '../../../core/resource/widgets/app_logo.dart';
import '../bindings/auth_binding.dart';
import '../controllers/register_view_model.dart';

/// Register screen. The route builds one [RegisterViewModel] for this screen
/// instance; a test may inject its own. The screen disposes the model it owns.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.viewModel});

  /// Injected model; defaults to the production binding.
  final RegisterViewModel? viewModel;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  late final RegisterViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? AuthBinding.registerViewModel();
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

  Future<void> _register() async {
    if (!_formKey.currentState!.validate() || _viewModel.isSubmitting) return;

    final role = await _viewModel.submitCurrent();

    if (!mounted) return;
    if (role == null) {
      Get.snackbar(
        'Registrasi Gagal',
        _viewModel.errorMessage ?? 'Registrasi gagal',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: AppColors.error,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );
      return;
    }
    Get.offAllNamed(
      role == 'admin' ? AppRoutes.adminDashboard : AppRoutes.studentHome,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: () => Get.back(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildBrand(),
                    const SizedBox(height: 32),

                    Text(
                      'Buat Akun Baru',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Daftar untuk menggunakan layanan '
                      'peminjaman ruangan kampus.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 24),

                    _buildLabel('Nama Lengkap'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _viewModel.nameController,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'Masukkan nama lengkap',
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Nama lengkap wajib diisi';
                        }
                        return null;
                      },
                    ),

                    const SizedBox(height: 16),
                    _buildLabel('NIM / NIP'),
                    const SizedBox(height: 8),

                    TextFormField(
                      controller: _viewModel.identityController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'Masukkan NIM atau NIP',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'NIM/NIP wajib diisi';
                        }

                        return null;
                      },
                    ),

                    const SizedBox(height: 16),
                    _buildLabel('Email Kampus'),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _viewModel.emailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'nama@kampus.ac.id',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (value) {
                        final email = value?.trim() ?? '';

                        if (email.isEmpty) {
                          return 'Email kampus wajib diisi';
                        }

                        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                            .hasMatch(email)) {
                          return 'Format email belum valid';
                        }

                        return null;
                      },
                    ),

                    const SizedBox(height: 16),
                    _buildLabel('Kata Sandi'),
                    const SizedBox(height: 8),
                    Obx(
                      () => TextFormField(
                        controller: _viewModel.passwordController,
                        obscureText: _viewModel.obscurePassword.value,
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          hintText: 'Minimal 8 karakter',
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

                          if (value.length < 8) {
                            return 'Kata sandi minimal 8 karakter';
                          }

                          return null;
                        },
                      ),
                    ),

                    const SizedBox(height: 28),
                    Obx(
                      () => ElevatedButton(
                        onPressed: _viewModel.isSubmitting ? null : _register,
                        child: _viewModel.isSubmitting
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Daftar Akun'),
                      ),
                    ),

                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Flexible(
                          child: Text(
                            'Sudah punya akun?',
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ),
                        TextButton(
                          onPressed: () => Get.offNamed(AppRoutes.login),
                          child: const Text('Masuk'),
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
        const AppLogo(size: 56),
        const SizedBox(height: 10),
        const Text(
          'SINI-GAN',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 22,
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

  Widget _buildLabel(String label) {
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
