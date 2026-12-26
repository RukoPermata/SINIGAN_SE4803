import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../data/repositories/session_repository.dart';
import '../../rooms/data/models/room.dart';
import '../bindings/booking_binding.dart';
import '../controllers/booking_form_view_model.dart';
import 'booking_history_screen.dart';

/// Formulir pengajuan peminjaman ruangan (FR-06).
/// Memvalidasi tanggal, jam mulai/selesai, tujuan kegiatan, serta bentrok jadwal
/// sebelum menyimpan permohonan ke store.
///
/// The screen owns one [BookingFormViewModel] for this route instance and
/// disposes it with the screen.
class BookingFormScreen extends StatefulWidget {
  const BookingFormScreen({
    super.key,
    required this.room,
    this.initialDate,
    this.initialStart,
    this.initialEnd,
    this.viewModel,
  });

  final Room room;
  final DateTime? initialDate;
  final String? initialStart;
  final String? initialEnd;

  /// Injected model; defaults to the production binding.
  final BookingFormViewModel? viewModel;

  @override
  State<BookingFormScreen> createState() => _BookingFormScreenState();
}

class _BookingFormScreenState extends State<BookingFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _purposeController = TextEditingController();

  late final BookingFormViewModel _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller =
        widget.viewModel ??
        BookingBinding.formViewModel(
          roomId: widget.room.id,
          date: widget.initialDate ?? BookingFormViewModel.firstSelectableDate,
          startTime: widget.initialStart ?? '09:00',
          endTime: widget.initialEnd ?? '10:00',
        );
    _controller.onStart();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.ensureLoaded();
      _controller.loadUnresolved();
    });
  }

  @override
  void dispose() {
    _purposeController.dispose();
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final first = BookingFormViewModel.firstSelectableDate;
    final last = BookingFormViewModel.lastSelectableDate(first);
    var initial = DateUtils.dateOnly(_controller.date);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) _controller.setDate(picked);
  }

  Future<void> _pickTime({required bool isStart}) async {
    final current = isStart ? _controller.startTime : _controller.endTime;
    final parts = current.split(':');
    final picked = await showTimePicker(
      context: context,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
      initialTime: TimeOfDay(
        hour: int.tryParse(parts[0]) ?? 9,
        minute: int.tryParse(parts[1]) ?? 0,
      ),
    );
    if (picked != null) {
      final value = DateTimeUtils.formatTime(picked);
      if (isStart) {
        _controller.setStartTime(value);
      } else {
        _controller.setEndTime(value);
      }
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_controller.isSubmitting) return;

    // A repeat tap while a write is in flight, a blocked slot or an unresolved
    // hold all refuse locally; nothing leaves the device until the VM allows it.
    final check = _controller.checkSlot();
    if (!_controller.retriesUnresolvedAttempt && check != BookingSlotCheck.ok) {
      _showError(
        _controller.blockingMessage ?? 'The selected slot is not free.',
      );
      return;
    }

    final session = SessionRepository.generation;
    final BookingSubmitOutcome outcome;
    try {
      outcome = await _controller.submit(purpose: _purposeController.text);
    } on SessionSuperseded {
      // A completion from a superseded session must not surface as success.
      return;
    } catch (error) {
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      _showError(error.toString());
      return;
    }
    if (!mounted || !SessionRepository.isCurrent(session)) return;

    switch (outcome) {
      case BookingSubmitOutcome.confirmed:
        Get.snackbar(
          'Request Submitted',
          'Your request for ${widget.room.name} is awaiting admin approval.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: AppColors.success,
          colorText: Colors.white,
          margin: const EdgeInsets.all(16),
        );
        // Only a confirmed creation opens history.
        Get.off(() => const BookingHistoryScreen());
      case BookingSubmitOutcome.refused:
        // The draft and its purpose stay on the screen; a 409 also refreshed
        // the selected day so the new occupancy is visible.
        _showError(_controller.lastError ?? 'The request was refused.');
      case BookingSubmitOutcome.unresolved:
        // Ambiguous: the attempt stays stored under its key. Submitting the
        // identical draft again reconciles that attempt instead of creating a
        // second request.
        _showError(
          '${_controller.lastError ?? 'The request could not be confirmed.'} '
          'Retry the same draft, or recover it from History.',
        );
      case BookingSubmitOutcome.blocked:
        _showError(_controller.lastError ?? 'The selected slot is not free.');
    }
  }

  void _showError(String message) {
    Get.snackbar(
      'Validation Failed',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: AppColors.error,
      colorText: Colors.white,
      margin: const EdgeInsets.all(16),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      _controller.revision;
      return _buildScaffold(_controller);
    });
  }

  Widget _buildScaffold(BookingFormViewModel controller) {
    return Scaffold(
      appBar: AppBar(title: const Text('Request Booking')),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            _buildRoomBanner(),
            const SizedBox(height: 20),
            _label('Activity Date'),
            const SizedBox(height: 8),
            _buildPickerTile(
              icon: Icons.calendar_today_outlined,
              text: DateTimeUtils.formatDate(controller.date),
              onTap: _pickDate,
            ),
            const SizedBox(height: 12),
            _buildAvailabilityNotice(controller),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('Start Time'),
                      const SizedBox(height: 8),
                      _buildPickerTile(
                        icon: Icons.schedule,
                        text: controller.startTime,
                        onTap: () => _pickTime(isStart: true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _label('End Time'),
                      const SizedBox(height: 8),
                      _buildPickerTile(
                        icon: Icons.schedule,
                        text: controller.endTime,
                        onTap: () => _pickTime(isStart: false),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _label('Purpose'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _purposeController,
              maxLines: 4,
              maxLength: 200,
              decoration: const InputDecoration(
                hintText:
                    'e.g. Extra class tutorial, student council meeting, etc.',
              ),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (text.isEmpty) return 'Purpose is required';
                if (text.length < 5) return 'Purpose is too short';
                return null;
              },
            ),
            const SizedBox(height: 12),
            _buildInfoNote(),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _submit,
              icon: controller.isSubmitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(
                controller.isSubmitting ? 'Submitting...' : 'Submit Request',
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shows the confirmed availability state for the selected day.
  ///
  /// A draft stays editable while availability is unknown or failed; only
  /// submission is blocked, and a retry is offered on the same screen.
  Widget _buildAvailabilityNotice(BookingFormViewModel controller) {
    final check = controller.checkSlot();
    if (check == BookingSlotCheck.ok) {
      return const SizedBox.shrink();
    }
    final message = controller.blockingMessage ?? '';
    final canRetry = controller.isFailed || controller.availability == null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.event_busy_outlined,
            size: 18,
            color: AppColors.warning,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: AppColors.warning,
              ),
            ),
          ),
          if (canRetry)
            TextButton(
              onPressed: controller.reload,
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  Widget _label(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
    );
  }

  Widget _buildRoomBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.lavender.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.meeting_room_outlined, color: AppColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.room.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  widget.room.building,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPickerTile({
    required IconData icon,
    required String text,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down,
              size: 20,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoNote() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: AppColors.primary),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Your request will be reviewed by an admin. You can track its status '
              'in the History tab.',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
