import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../config/theme/app_text_styles.dart';
import '../../../core/resource/widgets/app_logo.dart';
import '../../rooms/data/models/room.dart';
import '../../shared/views/app_navigation.dart';
import '../../rooms/views/room_detail_screen.dart';
import '../controllers/student_home_controller.dart';

/// Isi tab "Home" mahasiswa (FR-02): sapaan, banner, filter lantai, dan
/// kartu-kartu ruangan yang bisa dibuka ke detail.
///
/// Semua keputusan (lantai aktif, daftar ruangan) ada di
/// [StudentHomeTabController]; widget hanya merender hasilnya.
class StudentHomeTab extends StatefulWidget {
  const StudentHomeTab({super.key});

  @override
  State<StudentHomeTab> createState() => _StudentHomeTabState();
}

class _StudentHomeTabState extends State<StudentHomeTab> {
  late final StudentHomeTabController _controller;

  @override
  void initState() {
    super.initState();
    _controller = StudentHomeTabController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _openCatalog() => AppShellScope.of(context).selectTab('Explore');

  @override
  Widget build(BuildContext context) {
    return GetBuilder<StudentHomeTabController>(
      init: _controller,
      builder: (controller) => _buildContent(controller),
    );
  }

  Widget _buildContent(StudentHomeTabController controller) {
    final rooms = controller.rooms;

    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildHeader(),
                const SizedBox(height: 28),
                _buildGreeting(controller),
                const SizedBox(height: 22),
                _buildReservationBanner(),
                const SizedBox(height: 28),
                _buildSectionHeader(
                  title: 'Quick Reservation',
                  action: 'See all',
                  onTap: _openCatalog,
                ),
                const SizedBox(height: 14),
                _buildFloorFilters(controller),
                const SizedBox(height: 18),
                SizedBox(
                  height: 285,
                  child: rooms.isEmpty
                      ? _buildEmptyRooms()
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: rooms.length,
                          separatorBuilder: (context, index) =>
                              const SizedBox(width: 16),
                          itemBuilder: (context, index) {
                            return InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RoomDetailScreen(
                                    roomId: rooms[index].id,
                                  ),
                                ),
                              ),
                              child: _buildRoomCard(rooms[index]),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 28),
                _buildBookingTip(),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        const AppLogo(size: 44),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SINI-GAN',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              Text(
                'Campus Room Booking',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.lavender,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.notifications_none_rounded,
            color: AppColors.primary,
          ),
        ),
      ],
    );
  }

  Widget _buildGreeting(StudentHomeTabController controller) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(controller.greeting, style: AppTextStyles.pageTitle),
        const SizedBox(height: 6),
        Text(
          'Temukan ruangan yang pas untuk kegiatanmu hari ini.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildReservationBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pesan Ruangan',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Pilih ruangan, atur jadwal, lalu ajukan peminjaman dalam hitungan detik.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.event_available_rounded,
              color: Colors.white,
              size: 30,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String action,
    required VoidCallback onTap,
  }) {
    return Row(
      children: [
        Expanded(child: Text(title, style: AppTextStyles.sectionTitle)),
        TextButton(onPressed: onTap, child: Text(action)),
      ],
    );
  }

  Widget _buildFloorFilters(StudentHomeTabController controller) {
    final selected = controller.selectedFloor;
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: controller.floorLabels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final label = controller.floorLabels[index];
          final isSelected =
              (label == 'All Floors' && selected == null) ||
              (label != 'All Floors' && controller.selectedFloorLabel == label);
          return ChoiceChip(
            label: Text(label),
            selected: isSelected,
            onSelected: (_) => controller.selectFloor(label),
            selectedColor: AppColors.primary,
            labelStyle: TextStyle(
              color: isSelected ? Colors.white : AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
            backgroundColor: AppColors.surface,
            side: BorderSide(
              color: isSelected ? AppColors.primary : AppColors.border,
            ),
            showCheckmark: false,
          );
        },
      ),
    );
  }

  Widget _buildRoomCard(Room room) {
    return Container(
      width: 220,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 110,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.lavender,
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.meeting_room_outlined,
              size: 42,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            room.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.cardTitle,
          ),
          const SizedBox(height: 4),
          Text(
            '${room.building} • Lantai ${room.floor}',
            style: AppTextStyles.caption,
          ),
          const Spacer(),
          Row(
            children: [
              const Icon(
                Icons.people_outline_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 4),
              Text('${room.capacity} orang', style: AppTextStyles.caption),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyRooms() {
    return Center(
      child: Text(
        'Belum ada ruangan aktif di lantai ini.',
        style: AppTextStyles.caption,
      ),
    );
  }

  Widget _buildBookingTip() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.lavender,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const Icon(Icons.lightbulb_outline_rounded, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Tip: ajukan peminjaman minimal 1 hari sebelum pemakaian ruangan.',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
