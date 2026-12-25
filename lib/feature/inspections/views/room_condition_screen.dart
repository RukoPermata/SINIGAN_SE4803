// PIC: Kaisar - Room Condition Screen (Queue List) - FR-15, FR-16, FR-17, FR-18

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../bindings/inspection_binding.dart';
import '../controllers/inspection_queue_controller.dart';
import 'room_condition_detail_screen.dart';
import 'widgets/condition_inspection_card.dart';

/// Layar utama antrean pemeriksaan kondisi ruangan (Triage Queue).
///
/// Reads only the confirmed booking and room owners through
/// [InspectionQueueController]; the screen renders, it never queries and holds
/// no local completion set. Waiting, actionable, verified and flagged records
/// are separate lists, and each card shows the persisted status and the real
/// room target instead of a guessed score.
class RoomConditionScreen extends StatefulWidget {
  const RoomConditionScreen({super.key, this.viewModel});

  /// Injected route-local model; defaults to the production binding.
  final InspectionQueueController? viewModel;

  @override
  State<RoomConditionScreen> createState() => _RoomConditionScreenState();
}

class _RoomConditionScreenState extends State<RoomConditionScreen> {
  late final InspectionQueueController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller = widget.viewModel ?? InspectionBinding.queueController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  void _openDetail(BuildContext context, InspectionPresentation presentation) {
    Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            RoomConditionDetailScreen(bookingId: presentation.booking.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<InspectionQueueController>(
      key: ObjectKey(_controller),
      init: _controller,
      global: false,
      builder: (controller) => DefaultTabController(
        length: InspectionQueueSection.values.length,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Room Condition Review'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                onPressed: controller.reload,
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh queue',
              ),
            ],
            bottom: TabBar(
              isScrollable: true,
              indicatorColor: AppColors.primary,
              labelColor: AppColors.primary,
              unselectedLabelColor: AppColors.textSecondary,
              tabs: [
                for (final section in InspectionQueueSection.values)
                  Tab(
                    text:
                        '${section.tabLabel} '
                        '(${controller.countOf(section)})',
                  ),
              ],
            ),
          ),
          body: Column(
            children: [
              if (controller.refreshFailed) _buildRefreshFailed(controller),
              Expanded(
                child: TabBarView(
                  children: [
                    for (final section in InspectionQueueSection.values)
                      _buildSection(controller, section),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRefreshFailed(InspectionQueueController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Refresh failed. Showing last confirmed records.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(onPressed: controller.reload, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildSection(
    InspectionQueueController controller,
    InspectionQueueSection section,
  ) {
    switch (controller.state) {
      case InspectionQueueState.failed:
        return _buildMessage(
          icon: Icons.cloud_off_outlined,
          title: 'Could Not Load Inspections',
          message: 'Check your connection and try again.',
          actionLabel: 'Retry',
          onAction: controller.reload,
        );
      case InspectionQueueState.stale:
        return _buildMessage(
          icon: Icons.sync_problem_outlined,
          title: 'Records Not Confirmed Yet',
          message: 'Refresh to confirm the latest inspections.',
          actionLabel: 'Refresh',
          onAction: controller.reload,
        );
      case InspectionQueueState.empty:
        return _buildMessage(
          icon: Icons.fact_check_outlined,
          title: 'No inspections yet',
          message: 'Approved room sessions will appear here.',
          actionLabel: 'Refresh',
          onAction: controller.reload,
        );
      case InspectionQueueState.ready:
        final items = controller.section(section);
        if (items.isEmpty) {
          return _buildMessage(
            icon: Icons.fact_check_outlined,
            title: section.description,
            message: _emptyHint(section),
            actionLabel: 'Refresh',
            onAction: controller.reload,
          );
        }
        return RefreshIndicator(
          onRefresh: controller.reload,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 14),
            itemBuilder: (context, index) {
              final presentation = items[index];
              return ConditionInspectionCard(
                presentation: presentation,
                onTap: () => _openDetail(context, presentation),
              );
            },
          ),
        );
    }
  }

  String _emptyHint(InspectionQueueSection section) {
    switch (section) {
      case InspectionQueueSection.waiting:
        return 'No pending record is missing a confirmed photo pair.';
      case InspectionQueueSection.actionable:
        return 'No booking has both photos ready for review.';
      case InspectionQueueSection.verified:
        return 'No room session has been verified yet.';
      case InspectionQueueSection.flagged:
        return 'No room session has been flagged yet.';
    }
  }

  Widget _buildMessage({
    required IconData icon,
    required String title,
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
  }) {
    return ListView(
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
                  Icon(icon, size: 48, color: AppColors.textSecondary),
                  const SizedBox(height: 12),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(onPressed: onAction, child: Text(actionLabel)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
