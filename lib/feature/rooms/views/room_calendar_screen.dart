import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../bookings/views/booking_form_screen.dart';
import '../bindings/room_binding.dart';
import '../controllers/room_calendar_controller.dart';
import '../data/models/room.dart';

/// Kalender mingguan & cek jam kosong ruangan (FR-05).
///
/// Setiap slot berasal dari proyeksi occupancy server yang dikonfirmasi untuk
/// ruangan dan hari WIB terpilih; hari yang belum terkonfirmasi, gagal, atau
/// lampau tidak pernah menampilkan slot yang bisa dipesan.
class RoomCalendarScreen extends StatefulWidget {
  const RoomCalendarScreen({super.key, required this.room, this.viewModel});

  final Room room;

  /// Injected model; defaults to the production binding.
  final RoomCalendarController? viewModel;

  @override
  State<RoomCalendarScreen> createState() => _RoomCalendarScreenState();
}

class _RoomCalendarScreenState extends State<RoomCalendarScreen> {
  late final RoomCalendarController _controller;
  late final bool _ownsController;

  static const List<String> _dayNames = [
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
    'Min',
  ];

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller =
        widget.viewModel ??
        RoomBinding.calendarViewModel(roomId: widget.room.id);
    _controller.onStart();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.ensureLoaded();
    });
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final controller = _controller;
      controller.revision;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Check Free Hours'),
          actions: [
            IconButton(
              onPressed: controller.reload,
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Refresh availability',
            ),
          ],
        ),
        body: Column(
          children: [
            _buildDayStrip(controller),
            _buildLegend(),
            if (controller.isFailed)
              _buildFailure(controller)
            else if (controller.isLoading && controller.availability == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            Expanded(child: _buildSlotGrid(controller)),
          ],
        ),
      );
    });
  }

  Widget _buildDayStrip(RoomCalendarController controller) {
    final days = controller.days;
    final selected = controller.selectedDate;
    return SizedBox(
      height: 86,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        itemCount: days.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final day = days[index];
          final civil = CampusTime.formatCivil(day);
          final isSelected = civil == selected;
          return GestureDetector(
            onTap: () => controller.selectDate(civil),
            child: Container(
              width: 56,
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.primary : AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isSelected ? AppColors.primary : AppColors.border,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _dayNames[day.weekday - 1],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? Colors.white70
                          : AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${day.day}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? Colors.white : AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLegend() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          _legendDot(AppColors.success, 'Free / bookable'),
          const SizedBox(width: 16),
          _legendDot(AppColors.textSecondary, 'Booked'),
          const SizedBox(width: 16),
          _legendDot(AppColors.error, 'Closed'),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildFailure(RoomCalendarController controller) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Availability could not be loaded. Booking is disabled.',
              style: TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
          TextButton(onPressed: controller.reload, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildSlotGrid(RoomCalendarController controller) {
    final slots = <Widget>[];
    for (
      var hour = RoomCalendarController.openHour;
      hour < RoomCalendarController.closeHour;
      hour++
    ) {
      final startLabel = '${hour.toString().padLeft(2, '0')}:00';
      final endLabel = '${(hour + 1).toString().padLeft(2, '0')}:00';
      final state = controller.slotState(startLabel, endLabel);
      final bookable = state == SlotState.free;

      slots.add(
        _buildSlotRow(
          startLabel: startLabel,
          endLabel: endLabel,
          state: state,
          onTap: bookable
              ? () => _openBookingForm(controller, startLabel, endLabel)
              : null,
        ),
      );
    }

    final selectedDay = controller.selectedDay;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        Text(
          '${DateTimeUtils.formatDate(selectedDay)} • ${widget.room.name}',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        ...slots,
      ],
    );
  }

  void _openBookingForm(
    RoomCalendarController controller,
    String startLabel,
    String endLabel,
  ) {
    Get.to(
      () => BookingFormScreen(
        room: widget.room,
        initialDate: controller.selectedDay,
        initialStart: startLabel,
        initialEnd: endLabel,
      ),
    );
  }

  Widget _buildSlotRow({
    required String startLabel,
    required String endLabel,
    required SlotState state,
    required VoidCallback? onTap,
  }) {
    final Color color;
    final String statusLabel;
    switch (state) {
      case SlotState.free:
        color = AppColors.success;
        statusLabel = 'Free';
      case SlotState.booked:
        color = AppColors.textSecondary;
        statusLabel = 'Booked';
      case SlotState.closed:
        color = AppColors.error;
        statusLabel = 'Closed';
      case SlotState.past:
        color = AppColors.textSecondary;
        statusLabel = 'Past';
      case SlotState.unknown:
        color = AppColors.textSecondary;
        statusLabel = 'Unconfirmed';
    }
    final available = state == SlotState.free;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: available ? AppColors.successLight : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: available
                    ? AppColors.success.withValues(alpha: 0.4)
                    : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 92,
                  child: Text(
                    '$startLabel - $endLabel',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        statusLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                if (available)
                  const Row(
                    children: [
                      Text(
                        'Book',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.success,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: AppColors.success,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
