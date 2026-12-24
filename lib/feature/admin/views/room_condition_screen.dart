// PIC: Kaisar - Room Condition Screen (Queue List) - FR-15, FR-16, FR-17, FR-18

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../config/theme/app_colors.dart';
import '../../shared/data/mock_data_store.dart';
import '../../shared/data/models/booking.dart';
import 'widgets/condition_inspection_card.dart';
import 'room_condition_detail_screen.dart';

/// Layar utama antrean pemeriksaan kondisi ruangan (Triage Queue).
class RoomConditionScreen extends StatelessWidget {
  const RoomConditionScreen({super.key});

  void _openDetail(BuildContext context, Booking booking) {
    Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RoomConditionDetailScreen(booking: booking),
      ),
    );
  }

  bool _isEligibleForInspection(Booking booking) {
    final hasPhotos =
        (booking.beforePhotoUrl?.isNotEmpty ?? false) ||
        (booking.afterPhotoUrl?.isNotEmpty ?? false);
    final alreadyInspected = booking.inspectionStatus.toLowerCase() != 'pending';
    return booking.status == BookingStatus.approved ||
        hasPhotos ||
        alreadyInspected;
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<MockDataStore>(
      init: MockDataStore.instance,
      builder: (store) {
        final eligibleBookings = store.bookings
            .where(_isEligibleForInspection)
            .toList();

        final pendingReview = eligibleBookings
            .where((b) => b.inspectionStatus.toLowerCase() == 'pending')
            .toList();

        final completedReview = eligibleBookings
            .where((b) => b.inspectionStatus.toLowerCase() != 'pending')
            .toList();

        return DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Room Condition Review'),
              automaticallyImplyLeading: false,
              bottom: TabBar(
                indicatorColor: AppColors.primary,
                labelColor: AppColors.primary,
                unselectedLabelColor: AppColors.textSecondary,
                tabs: [
                  Tab(text: 'Needs Verification (${pendingReview.length})'),
                  Tab(text: 'Done (${completedReview.length})'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                _buildBookingList(
                  context: context,
                  store: store,
                  items: pendingReview,
                  emptyMessage:
                      'No room sessions need verification right now.',
                ),
                _buildBookingList(
                  context: context,
                  store: store,
                  items: completedReview,
                  emptyMessage: 'No verified booking sessions yet.',
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBookingList({
    required BuildContext context,
    required MockDataStore store,
    required List<Booking> items,
    required String emptyMessage,
  }) {
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: store.syncFromServer,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: 360,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.fact_check_outlined,
                        size: 48,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        emptyMessage,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: store.syncFromServer,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        separatorBuilder: (context, index) => const SizedBox(height: 14),
        itemBuilder: (context, index) {
          final booking = items[index];
          final targetLayout =
              store.getRoomById(booking.roomId)?.targetLayout ?? 'Standard';
          return ConditionInspectionCard(
            booking: booking,
            targetLayout: targetLayout,
            onTap: () => _openDetail(context, booking),
          );
        },
      ),
    );
  }
}
