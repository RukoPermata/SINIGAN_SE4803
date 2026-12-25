import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../data/mock_data_store.dart';
import '../data/models/room.dart';
import '../controllers/room_catalog_controller.dart';
import 'widgets/room_card.dart';
import 'room_detail_screen.dart';

/// Katalog & pencarian ruangan kampus untuk mahasiswa (FR-03).
/// Mendukung pencarian instan nama/gedung/fasilitas, filter lantai & kapasitas,
/// serta indikator status ketersediaan tiap ruangan.
///
/// Semua penyaringan ada di [RoomCatalogController]; layar ini hanya merender.
class RoomCatalogScreen extends StatefulWidget {
  const RoomCatalogScreen({super.key, this.viewModel});

  /// Injected route-local model; defaults to the production binding.
  final RoomCatalogController? viewModel;

  @override
  State<RoomCatalogScreen> createState() => _RoomCatalogScreenState();
}

class _RoomCatalogScreenState extends State<RoomCatalogScreen> {
  late final RoomCatalogController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller =
        widget.viewModel ?? RoomCatalogController(MockDataStore.instance);
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<RoomCatalogController>(
      init: _controller,
      builder: (controller) => _buildBody(controller),
    );
  }

  Widget _buildBody(RoomCatalogController controller) {
    final rooms = controller.rooms;
    final state = controller.state;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Room Catalog'),
        automaticallyImplyLeading: false,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: _buildSearchBar(controller),
          ),
          _buildFloorFilters(controller),
          _buildStatusFilters(controller),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: _buildCapacityDropdown(controller),
          ),
          if (controller.refreshFailed)
            _buildRefreshFailed(controller)
          else if (state == RoomCatalogState.stale)
            _buildStale(controller)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: Text(
                '${rooms.length} rooms found',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          Expanded(child: _buildList(controller, state, rooms)),
        ],
      ),
    );
  }

  Widget _buildList(
    RoomCatalogController controller,
    RoomCatalogState state,
    List<Room> rooms,
  ) {
    switch (state) {
      case RoomCatalogState.loading:
        return const Center(child: CircularProgressIndicator());
      case RoomCatalogState.failed:
        return _buildMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could Not Load Rooms',
          message: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: controller.retry,
        );
      case RoomCatalogState.stale:
        if (controller.allRooms.isNotEmpty) return _buildRoomList(rooms);
        return _buildMessage(
          icon: Icons.sync_problem_outlined,
          title: 'Rooms May Be Out of Date',
          message: 'Refresh to confirm the latest rooms.',
          actionLabel: 'Refresh',
          onAction: controller.retry,
        );
      case RoomCatalogState.empty:
        return _buildMessage(
          icon: Icons.meeting_room_outlined,
          title: 'No Rooms Yet',
          message: 'The catalog is empty. Refresh to check again.',
          actionLabel: 'Refresh',
          onAction: controller.retry,
        );
      case RoomCatalogState.noMatches:
        return _buildMessage(
          icon: Icons.search_off_outlined,
          title: 'No Rooms Found',
          message: 'Try a different keyword or filter.',
          actionLabel: 'Reset Search',
          onAction: controller.resetFilters,
        );
      case RoomCatalogState.ready:
        return _buildRoomList(rooms);
    }
  }

  Widget _buildRoomList(List<Room> rooms) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: rooms.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final room = rooms[index];
        return RoomCard(
          room: room,
          onTap: () => Get.to(() => RoomDetailScreen(roomId: room.id)),
        );
      },
    );
  }

  Widget _buildRefreshFailed(RoomCatalogController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Refresh failed. Showing last confirmed rooms.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(onPressed: controller.retry, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildStale(RoomCatalogController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Showing saved rooms; not confirmed yet.',
              style: TextStyle(fontSize: 12, color: AppColors.warning),
            ),
          ),
          TextButton(onPressed: controller.retry, child: const Text('Refresh')),
        ],
      ),
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: AppColors.textSecondary),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusFilters(RoomCatalogController controller) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          for (final status in RoomCatalogController.statusOptions) ...[
            _buildStatusChip(controller, status),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusChip(RoomCatalogController controller, String status) {
    final selected = controller.statusFilter == status;
    return ChoiceChip(
      label: Text(status),
      selected: selected,
      showCheckmark: false,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: selected ? Colors.white : AppColors.textSecondary,
      ),
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      onSelected: (_) => controller.setStatusFilter(status),
    );
  }

  Widget _buildSearchBar(RoomCatalogController controller) {
    return TextField(
      controller: controller.searchController,
      onChanged: controller.setQuery,
      decoration: InputDecoration(
        hintText: 'Search room name, building, or facility...',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: controller.searchController.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18),
                onPressed: controller.clearQuery,
              )
            : null,
      ),
    );
  }

  Widget _buildFloorFilters(RoomCatalogController controller) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          _buildFloorChip(controller, label: 'All Floors', value: null),
          for (final floor in controller.floors) ...[
            const SizedBox(width: 8),
            _buildFloorChip(controller, label: 'Floor $floor', value: floor),
          ],
        ],
      ),
    );
  }

  Widget _buildFloorChip(
    RoomCatalogController controller, {
    required String label,
    required int? value,
  }) {
    final selected = controller.floor == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: selected ? Colors.white : AppColors.textSecondary,
      ),
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      onSelected: (_) => controller.setFloor(value),
    );
  }

  Widget _buildCapacityDropdown(RoomCatalogController controller) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: controller.minCapacity,
          isExpanded: true,
          icon: const Icon(
            Icons.groups_outlined,
            size: 20,
            color: AppColors.primary,
          ),
          style: const TextStyle(
            fontSize: 13,
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w500,
          ),
          items: RoomCatalogController.capacityOptions.entries
              .map(
                (e) => DropdownMenuItem<int>(
                  value: e.value,
                  child: Text('Capacity: ${e.key}'),
                ),
              )
              .toList(),
          onChanged: (value) => controller.setMinCapacity(value ?? 0),
        ),
      ),
    );
  }
}
