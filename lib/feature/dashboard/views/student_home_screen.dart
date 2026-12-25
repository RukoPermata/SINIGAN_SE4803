// PIC: Farrel - Student Home Screen - FR-02

import 'package:flutter/material.dart';

import '../../shared/views/app_navigation.dart';
import '../../profile/controllers/student_profile_view_model.dart';

/// Shell navigasi mahasiswa.
///
/// Tab dan halamannya dibangun otomatis dari [AppNavigation] sesuai peran,
/// sehingga daftar navigasi dan daftar halaman tidak mungkin bergeser.
class StudentHomeScreen extends StatelessWidget {
  const StudentHomeScreen({super.key, this.profileViewModel});

  final StudentProfileViewModel? profileViewModel;

  @override
  Widget build(BuildContext context) => AppShell(
    role: UserRole.student,
    studentProfileViewModel: profileViewModel,
  );
}
