// PIC: Fityah - Room Management Screen - FR-10

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/network/api_transport.dart';
import '../../../config/theme/app_colors.dart';
import '../../../config/theme/app_text_styles.dart';
import '../bindings/room_binding.dart';
import '../data/models/room.dart';
import '../controllers/room_management_view_model.dart';
import 'widgets/room_form_sheet.dart';
import 'widgets/room_management_card.dart';

/// Layar utama pengelolaan master data ruangan kampus (FR-10).
///
/// The screen owns one [RoomManagementViewModel] for this route instance and
/// disposes it with the screen.
class RoomManagementScreen extends StatefulWidget {
  const RoomManagementScreen({super.key, this.viewModel});

  /// Injected model; defaults to the production binding.
  final RoomManagementViewModel? viewModel;

  @override
  State<RoomManagementScreen> createState() => _RoomManagementScreenState();
}

class _RoomManagementScreenState extends State<RoomManagementScreen> {
  late final RoomManagementViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? RoomBinding.managementViewModel();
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

  Set<String> get _pendingToggles => _viewModel.pendingToggles;
  Set<String> get _pendingDeletes => _viewModel.pendingDeletes;

  Future<void> _setRoomActive(Room room, bool active) async {
    if (_pendingToggles.contains(room.id)) return;
    _pendingToggles.add(room.id);
    try {
      await _viewModel.setRoomActive(room.id, active);
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            active
                ? 'Room ${room.name} is now Active (bookable).'
                : 'Room ${room.name} is now Inactive.',
          ),
          duration: const Duration(seconds: 2),
          backgroundColor: active ? AppColors.success : AppColors.error,
        ),
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to update ${room.name}: ${error.message}'),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) _pendingToggles.remove(room.id);
    }
  }

  void _showRoomFormModal({Room? room}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => RoomFormSheet(
        room: room,
        onSave: (savedRoom) async {
          if (room != null) {
            await _viewModel.updateRoom(savedRoom);
            if (!mounted) return;
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Room ${savedRoom.name} updated.'),
                backgroundColor: AppColors.success,
              ),
            );
          } else {
            await _viewModel.addRoom(savedRoom);
            if (!mounted) return;
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Room ${savedRoom.name} added.'),
                backgroundColor: AppColors.success,
              ),
            );
          }
        },
      ),
    );
  }

  Future<void> _confirmDeleteRoom(Room room) async {
    if (_pendingDeletes.contains(room.id)) return;
    var busy = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Delete Room?'),
          content: Text(
            'Are you sure you want to delete "${room.name}" (${room.building}) from the room master data?',
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                minimumSize: const Size(80, 36),
              ),
              onPressed: busy
                  ? null
                  : () async {
                      if (!_pendingDeletes.add(room.id)) return;
                      final route = ModalRoute.of(ctx)!;
                      final navigator = Navigator.of(ctx);
                      setDialogState(() => busy = true);
                      try {
                        await _viewModel.deleteRoom(room.id);
                        if (!mounted || !route.isCurrent) return;
                        navigator.pop(true);
                      } on ApiException catch (error) {
                        if (!mounted || !route.isCurrent) return;
                        if (error.kind == ApiErrorKind.conflict) {
                          navigator.pop(false);
                          await _showDeleteConflict(room, error);
                          return;
                        }
                        setDialogState(() => busy = false);
                        ScaffoldMessenger.of(context).hideCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Failed to delete ${room.name}: ${error.message}',
                            ),
                            backgroundColor: AppColors.error,
                          ),
                        );
                      } finally {
                        _pendingDeletes.remove(room.id);
                      }
                    },
              child: busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Hapus'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Room ${room.name} deleted.'),
        backgroundColor: AppColors.textPrimary,
      ),
    );
  }

  Future<void> _showDeleteConflict(Room room, ApiException error) async {
    final deactivate = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Room Cannot Be Deleted'),
        content: Text(
          '${error.message}\n\nDeactivate "${room.name}" instead so it is no longer bookable?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Close'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              minimumSize: const Size(80, 36),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (deactivate == true && mounted) {
      try {
        await _viewModel.setRoomActive(room.id, false);
      } on ApiException catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Failed to deactivate ${room.name}: ${error.message}',
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Room Management'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Add Room',
            icon: const Icon(
              Icons.add_circle_outline,
              color: AppColors.primary,
            ),
            onPressed: () => _showRoomFormModal(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'room_management_fab',
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text(
          'Add Room',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        onPressed: () => _showRoomFormModal(),
      ),
      body: Obx(() {
        final controller = _viewModel;
        controller.revision;
        final totalRooms = controller.totalRooms;
        final activeRooms = controller.activeRooms;
        final inactiveRooms = controller.inactiveRooms;
        final buildings = controller.buildings;
        final filteredRooms = controller.filteredRooms;

        return CustomScrollView(
          slivers: [
            // 1. Ringkasan Statistik
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: _buildStatisticsOverview(
                  total: totalRooms,
                  active: activeRooms,
                  inactive: inactiveRooms,
                ),
              ),
            ),

            // 2. Kontrol Pencarian & Filter
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSearchBar(controller),
                    const SizedBox(height: 10),
                    _buildFilterRow(controller, buildings),
                  ],
                ),
              ),
            ),

            // 3. Header Hasil / Informasi Jumlah
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Room List (${filteredRooms.length})',
                      style: AppTextStyles.cardTitle.copyWith(fontSize: 15),
                    ),
                    if (controller.hasActiveFilters)
                      InkWell(
                        onTap: controller.resetFilters,
                        child: const Text(
                          'Reset Filter',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 4. Daftar Kartu Ruangan atau Kondisi Kosong
            if (filteredRooms.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyState(controller),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final room = filteredRooms[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: RoomManagementCard(
                        room: room,
                        toggling: _pendingToggles.contains(room.id),
                        onToggle: (val) => _setRoomActive(room, val),
                        onEdit: () => _showRoomFormModal(room: room),
                        onDelete: () => _confirmDeleteRoom(room),
                      ),
                    );
                  }, childCount: filteredRooms.length),
                ),
              ),
          ],
        );
      }),
    );
  }

  /// Ringkasan statistik 3 metrik utama: Total, Aktif, dan Nonaktif.
  Widget _buildStatisticsOverview({
    required int total,
    required int active,
    required int inactive,
  }) {
    return Row(
      children: [
        Expanded(
          child: _buildStatItem(
            label: 'Total Rooms',
            count: total,
            icon: Icons.meeting_room_outlined,
            bgColor: AppColors.lavender.withValues(alpha: 0.45),
            accentColor: AppColors.primary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildStatItem(
            label: 'Active',
            count: active,
            icon: Icons.check_circle_outline,
            bgColor: AppColors.successLight,
            accentColor: AppColors.success,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildStatItem(
            label: 'Inactive',
            count: inactive,
            icon: Icons.cancel_outlined,
            bgColor: AppColors.errorLight,
            accentColor: AppColors.error,
          ),
        ),
      ],
    );
  }

  Widget _buildStatItem({
    required String label,
    required int count,
    required IconData icon,
    required Color bgColor,
    required Color accentColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: accentColor,
                ),
              ),
              Icon(icon, size: 20, color: accentColor),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: accentColor.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  /// Kolom pencarian ruangan
  Widget _buildSearchBar(RoomManagementViewModel controller) {
    return TextField(
      controller: controller.searchController,
      onChanged: controller.setSearchQuery,
      decoration: InputDecoration(
        hintText: 'Search room name, building, facility...',
        hintStyle: const TextStyle(
          fontSize: 13,
          color: AppColors.textSecondary,
        ),
        prefixIcon: const Icon(
          Icons.search,
          color: AppColors.textSecondary,
          size: 20,
        ),
        suffixIcon: controller.searchController.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18),
                onPressed: controller.clearSearchQuery,
              )
            : null,
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
      ),
    );
  }

  /// Filter baris: status chips dan building selector dropdown
  Widget _buildFilterRow(
    RoomManagementViewModel controller,
    List<String> availableBuildings,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Status filter chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildStatusChip(controller, 'All'),
              const SizedBox(width: 8),
              _buildStatusChip(controller, 'Active'),
              const SizedBox(width: 8),
              _buildStatusChip(controller, 'Inactive'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Gedung selector
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: availableBuildings.contains(controller.buildingFilter)
                  ? controller.buildingFilter
                  : RoomManagementViewModel.allOption,
              isExpanded: true,
              icon: const Icon(
                Icons.apartment,
                size: 20,
                color: AppColors.primary,
              ),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
              items: availableBuildings.map((building) {
                return DropdownMenuItem<String>(
                  value: building,
                  child: Text(
                    building == 'All'
                        ? '🏢 All Campus Buildings'
                        : '🏢 $building',
                  ),
                );
              }).toList(),
              onChanged: (newBuilding) {
                if (newBuilding != null) {
                  controller.setBuildingFilter(newBuilding);
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatusChip(RoomManagementViewModel controller, String status) {
    final isSelected = controller.statusFilter == status;
    Color activeBg;
    Color activeText;

    if (status == 'Active') {
      activeBg = AppColors.successLight;
      activeText = AppColors.success;
    } else if (status == 'Inactive') {
      activeBg = AppColors.errorLight;
      activeText = AppColors.error;
    } else {
      activeBg = AppColors.lavender;
      activeText = AppColors.primary;
    }

    return ChoiceChip(
      label: Text(status),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) controller.setStatusFilter(status);
      },
      selectedColor: activeBg,
      backgroundColor: AppColors.surface,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? activeText : AppColors.textSecondary,
      ),
      side: BorderSide(
        color: isSelected
            ? activeText.withValues(alpha: 0.5)
            : AppColors.border,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      showCheckmark: false,
    );
  }

  /// Kartu data master ruangan

  /// Tampilan jika hasil filter/pencarian kosong
  Widget _buildEmptyState(RoomManagementViewModel controller) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_outlined,
              size: 56,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 12),
            const Text(
              'No Rooms Found',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'No rooms match your keyword or filter.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                minimumSize: const Size(140, 40),
              ),
              onPressed: controller.resetFilters,
              child: const Text('Reset Search'),
            ),
          ],
        ),
      ),
    );
  }
}
