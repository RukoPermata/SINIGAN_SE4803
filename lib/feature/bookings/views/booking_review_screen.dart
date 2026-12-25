// PIC: Rayazka - Booking Review Screen - FR-13
// Halaman detail untuk meninjau satu permohonan peminjaman.

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../config/theme/app_text_styles.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../core/resource/widgets/status_badge.dart';
import '../../../data/repositories/session_repository.dart';
import '../bindings/booking_binding.dart';
import '../controllers/booking_review_controller.dart';
import '../data/models/booking.dart';

/// Admin dapat:
/// - Melihat detail lengkap permohonan.
/// - Menyetujui permohonan.
/// - Menolak permohonan dengan alasan wajib.
///
/// The screen resolves its booking by ID from the confirmed owner through
/// [BookingReviewController] — never from a passed snapshot — so a record
/// replaced by another admin's decision is shown as it is, a refused decision
/// keeps the screen open with its input, and the route closes only after a
/// confirmed decision.
class BookingReviewScreen extends StatefulWidget {
  const BookingReviewScreen({
    super.key,
    required this.bookingId,
    this.viewModel,
  });

  /// ID of the booking under review.
  final String bookingId;

  /// Injected route-local model; defaults to the production binding.
  final BookingReviewController? viewModel;

  @override
  State<BookingReviewScreen> createState() => _BookingReviewScreenState();
}

class _BookingReviewScreenState extends State<BookingReviewScreen> {
  late final BookingReviewController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller =
        widget.viewModel ?? BookingBinding.reviewController(widget.bookingId);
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
    return GetBuilder<BookingReviewController>(
      key: ObjectKey(_controller),
      init: _controller,
      global: false,
      builder: (controller) => _buildScaffold(controller),
    );
  }

  Widget _buildScaffold(BookingReviewController controller) {
    final booking = controller.booking;
    if (booking == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Request Detail')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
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
                  'Request Not Found',
                  style: AppTextStyles.sectionTitle,
                ),
                const SizedBox(height: 8),
                Text(
                  'This request is no longer in the confirmed list.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Request Detail')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStatusSection(booking),
            const SizedBox(height: 20),
            _buildApplicantSection(booking),
            const SizedBox(height: 16),
            _buildBookingSection(booking),
            const SizedBox(height: 16),
            _buildPurposeSection(booking),
            if (booking.rejectionReason != null) ...[
              const SizedBox(height: 16),
              _buildRejectionReasonSection(booking),
            ],
            if (controller.lastError != null) ...[
              const SizedBox(height: 16),
              _buildErrorSection(controller),
            ],
            const SizedBox(height: 28),
            _buildActionButtons(controller, booking),
          ],
        ),
      ),
    );
  }

  /// Menampilkan status booking saat ini.
  Widget _buildStatusSection(Booking booking) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.assignment_outlined,
            color: AppColors.primary,
            size: 28,
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text('Request Status', style: AppTextStyles.cardTitle),
          ),
          StatusBadge(
            status: booking.status.value,
            customLabel: booking.status.label,
          ),
        ],
      ),
    );
  }

  /// Menampilkan identitas pemohon.
  Widget _buildApplicantSection(Booking booking) {
    return _ReviewSection(
      title: 'Applicant Information',
      icon: Icons.person_outline,
      children: [
        _DetailRow(label: 'Name', value: booking.userName),
        _DetailRow(label: 'Student ID', value: booking.userNim),
      ],
    );
  }

  /// Menampilkan informasi ruangan dan jadwal.
  Widget _buildBookingSection(Booking booking) {
    return _ReviewSection(
      title: 'Booking Information',
      icon: Icons.meeting_room_outlined,
      children: [
        _DetailRow(label: 'Room', value: booking.roomName),
        _DetailRow(label: 'Building', value: booking.building),
        _DetailRow(
          label: 'Date',
          value: DateTimeUtils.formatDateLong(booking.date),
        ),
        _DetailRow(
          label: 'Time',
          value: '${booking.startTime} - ${booking.endTime}',
        ),
      ],
    );
  }

  /// Menampilkan tujuan kegiatan.
  Widget _buildPurposeSection(Booking booking) {
    return _ReviewSection(
      title: 'Purpose',
      icon: Icons.description_outlined,
      children: [Text(booking.purpose, style: AppTextStyles.body)],
    );
  }

  /// Menampilkan alasan penolakan jika booking pernah ditolak.
  Widget _buildRejectionReasonSection(Booking booking) {
    return _ReviewSection(
      title: 'Rejection Reason',
      icon: Icons.info_outline,
      children: [
        Text(
          booking.rejectionReason!,
          style: AppTextStyles.body.copyWith(color: AppColors.error),
        ),
      ],
    );
  }

  /// Menampilkan kegagalan keputusan terakhir; layar tetap terbuka.
  Widget _buildErrorSection(BookingReviewController controller) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        controller.lastError!,
        style: const TextStyle(fontSize: 12, color: AppColors.error),
      ),
    );
  }

  /// Menampilkan tombol aksi approve dan reject.
  ///
  /// Tombol hanya muncul ketika status booking masih pending, dan dinonaktifkan
  /// selama keputusan masih menunggu konfirmasi server.
  Widget _buildActionButtons(
    BookingReviewController controller,
    Booking booking,
  ) {
    if (booking.status != BookingStatus.pending) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          'This request has already been processed.',
          textAlign: TextAlign.center,
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: controller.isDeciding
                ? null
                : () => _approveBooking(controller),
            icon: const Icon(Icons.check),
            label: Text(
              controller.isDeciding ? 'Approving...' : 'Approve Request',
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: controller.isDeciding
                ? null
                : () => _rejectBooking(controller),
            icon: const Icon(Icons.close),
            label: const Text('Reject Request'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.error,
              side: const BorderSide(color: AppColors.error),
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Menampilkan dialog konfirmasi approve.
  Future<void> _approveBooking(BookingReviewController controller) async {
    final shouldApprove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Approve Request?'),
          content: const Text('This request will be marked as approved.'),
          actions: [
            SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevatedButton(
                    onPressed: () {
                      Navigator.pop(dialogContext, true);
                    },
                    child: const Text('Approve'),
                  ),
                  Center(
                    child: TextButton(
                      onPressed: () {
                        Navigator.pop(dialogContext, false);
                      },
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );

    if (shouldApprove != true || controller.isDeciding) {
      return;
    }

    final session = SessionRepository.generation;
    final ReviewDecisionOutcome outcome;
    try {
      outcome = await controller.approve();
    } on SessionSuperseded {
      return;
    } catch (error) {
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      _showError('Could not approve: $error');
      return;
    }
    // A completion from a superseded session must not surface as success.
    if (!mounted || !SessionRepository.isCurrent(session)) return;
    if (outcome == ReviewDecisionOutcome.confirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Request approved successfully.')),
      );
      Navigator.pop(context, true);
      return;
    }
    _showError(
      controller.lastError == null
          ? 'Could not approve this request.'
          : 'Could not approve: ${controller.lastError}',
    );
  }

  /// Menampilkan dialog input alasan penolakan.
  Future<void> _rejectBooking(BookingReviewController controller) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) =>
          _RejectReasonDialog(initialReason: controller.rejectionReason),
    );

    if (reason == null || reason.isEmpty || controller.isDeciding) {
      return;
    }
    // The entered reason is kept on a refusal so a retry does not lose it.
    controller.setRejectionReason(reason);

    final session = SessionRepository.generation;
    final ReviewDecisionOutcome outcome;
    try {
      outcome = await controller.reject();
    } on SessionSuperseded {
      return;
    } catch (error) {
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      _showError('Could not reject: $error');
      return;
    }
    if (!mounted || !SessionRepository.isCurrent(session)) return;
    if (outcome == ReviewDecisionOutcome.confirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Request rejected successfully.')),
      );
      Navigator.pop(context, true);
      return;
    }
    _showError(
      controller.lastError == null
          ? 'Could not reject this request.'
          : 'Could not reject: ${controller.lastError}',
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }
}

/// Dialog untuk menginput alasan penolakan booking.
class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog({this.initialReason = ''});

  /// A reason kept from an earlier refused attempt.
  final String initialReason;

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  late final TextEditingController _reasonController = TextEditingController(
    text: widget.initialReason,
  );
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      actionsAlignment: MainAxisAlignment.center,
      title: const Text('Reject Request'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _reasonController,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Rejection reason',
            hintText: 'Enter a rejection reason...',
            alignLabelWithHint: true,
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'A rejection reason is required.';
            }

            if (value.trim().length < 5) {
              return 'Reason must be at least 5 characters.';
            }

            return null;
          },
        ),
      ),
      actions: [
        SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton(
                onPressed: () {
                  if (_formKey.currentState!.validate()) {
                    Navigator.pop(context, _reasonController.text.trim());
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.error,
                ),
                child: const Text('Reject'),
              ),
              Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.pop(context);
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                  ),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// buat mengelompokkan informasi detail.
class _ReviewSection extends StatelessWidget {
  const _ReviewSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColors.primary, size: 22),
              const SizedBox(width: 8),
              Text(title, style: AppTextStyles.cardTitle),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

//buat detail booking.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 80, child: Text(label, style: AppTextStyles.caption)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
