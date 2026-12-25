import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/network/api_transport.dart';
import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../data/mock_data_store.dart';
import '../../../data/repositories/session_repository.dart';
import '../../rooms/data/models/room.dart';
import '../bindings/booking_binding.dart';
import '../controllers/booking_form_view_model.dart';
import 'booking_history_screen.dart';

/// Formulir pengajuan peminjaman ruangan (FR-06).
/// Memvalidasi tanggal, jam mulai/selesai, tujuan kegiatan, serta bentrok jadwal
/// sebelum menyimpan permohonan ke store.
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

  /// Injected route-local model; defaults to the production binding.
  final BookingFormViewModel? viewModel;

  @override
  State<BookingFormScreen> createState() => _BookingFormScreenState();
}

class _BookingFormScreenState extends State<BookingFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _purposeController = TextEditingController();

  late final BookingFormViewModel _controller;
  late final bool _ownsController;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    final today = CampusTime.wibNow();
    _controller =
        widget.viewModel ??
        BookingBinding.formViewModel(
          roomId: widget.room.id,
          date:
              widget.initialDate ??
              DateTime(today.year, today.month, today.day),
          startTime: widget.initialStart ?? '09:00',
          endTime: widget.initialEnd ?? '10:00',
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.ensureLoaded();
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
    final today = CampusTime.wibNow();
    final picked = await showDatePicker(
      context: context,
      initialDate: _controller.date,
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: today.add(const Duration(days: 60)),
    );
    if (picked != null) _controller.setDate(picked);
  }

  Future<void> _pickTime({required bool isStart}) async {
    final current = isStart ? _controller.startTime : _controller.endTime;
    final parts = current.split(':');
    final picked = await showTimePicker(
      context: context,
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
    if (!_formKey.currentState!.validate() || _isSubmitting) return;

    if (_controller.isUncertain) {
      _showError(
        'The previous submission could not be confirmed. '
        'Retry from History before submitting again.',
      );
      return;
    }

    final check = _controller.checkSlot();
    if (check != BookingSlotCheck.ok) {
      _showError(
        _controller.blockingMessage ?? 'The selected slot is not free.',
      );
      return;
    }

    final session = SessionRepository.generation;
    setState(() => _isSubmitting = true);
    try {
      await MockDataStore.instance.submitBooking(
        room: widget.room,
        date: _controller.date,
        startTime: _controller.startTime,
        endTime: _controller.endTime,
        purpose: _purposeController.text.trim(),
      );

      // A completion from a superseded session must not surface as success.
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      Get.snackbar(
        'Request Submitted',
        'Your request for ${widget.room.name} is awaiting admin approval.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: AppColors.success,
        colorText: Colors.white,
        margin: const EdgeInsets.all(16),
      );

      Get.off(() => const BookingHistoryScreen());
    } on ApiException catch (error) {
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      // A timeout or offline outcome is ambiguous: block a repeat create so a
      // lost reply can never become a second request. A definite refusal
      // (validation/conflict/auth) keeps the draft editable for a fresh try.
      if (error.kind == ApiErrorKind.timeout ||
          error.kind == ApiErrorKind.offline) {
        _controller.markUncertain();
      }
      _showError(error.toString());
    } catch (error) {
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      _controller.markUncertain();
      _showError(error.toString());
    } finally {
      if (mounted && SessionRepository.isCurrent(session)) {
        setState(() => _isSubmitting = false);
      }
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
    return GetBuilder<BookingFormViewModel>(
      key: ObjectKey(_controller),
      init: _controller,
      global: false,
      builder: (controller) => _buildScaffold(controller),
    );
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
              onPressed: _isSubmitting ? null : _submit,
              icon: _isSubmitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(_isSubmitting ? 'Submitting...' : 'Submit Request'),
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
