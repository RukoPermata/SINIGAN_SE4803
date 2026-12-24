import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../shared/data/mock_data_store.dart';
import 'widgets/room_card.dart';
import '../controllers/room_catalog_controller.dart';
import 'room_detail_screen.dart';

/// Katalog & pencarian ruangan kampus untuk mahasiswa (FR-03).
/// Mendukung pencarian instan nama/gedung/fasilitas, filter lantai & kapasitas,
/// serta indikator status ketersediaan tiap ruangan.
///
/// Semua penyaringan ada di [RoomCatalogController]; layar ini hanya merender.
class RoomCatalogScreen extends StatefulWidget {
  const RoomCatalogScreen({super.key});

  @override
  State<RoomCatalogScreen> createState() => _RoomCatalogScreenState();
}

class _RoomCatalogScreenState extends State<RoomCatalogScreen> {
  late final RoomCatalogController _controller;

  @override
  void initState() {
    super.initState();
    _controller = RoomCatalogController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<MockDataStore>(
      init: MockDataStore.instance,
      builder: (_) => GetBuilder<RoomCatalogController>(
        init: _controller,
        builder: (controller) => _buildBody(controller),
      ),
    );
  }

  Widget _buildBody(RoomCatalogController controller) {
    final rooms = controller.rooms;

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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: _buildCapacityDropdown(controller),
          ),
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
          Expanded(
            child: rooms.isEmpty
                ? _buildEmpty(controller)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: rooms.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final room = rooms[index];
                      return RoomCard(
                        room: room,
                        onTap: () => Get.to(() => RoomDetailScreen(room: room)),
                      );
                    },
                  ),
          ),
        ],
      ),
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

  Widget _buildEmpty(RoomCatalogController controller) {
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
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            const Text(
              'Try a different keyword or filter.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: controller.resetFilters,
              child: const Text('Reset Search'),
            ),
          ],
        ),
      ),
    );
  }
}
