// PIC: Kaisar - Room Condition Detail Screen - FR-15, FR-16, FR-17, FR-18

import 'package:flutter/material.dart';

import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../core/resource/widgets/status_badge.dart';
import '../../../data/mock_data_store.dart';
import '../../../data/repositories/session_repository.dart';
import '../../bookings/data/models/booking.dart';
import 'widgets/condition_inspection_card.dart';

/// Layar rincian pemeriksaan kondisi ruangan & evaluasi model Computer Vision
class RoomConditionDetailScreen extends StatefulWidget {
  const RoomConditionDetailScreen({super.key, required this.booking});

  final Booking booking;

  @override
  State<RoomConditionDetailScreen> createState() =>
      _RoomConditionDetailScreenState();
}

class _RoomConditionDetailScreenState extends State<RoomConditionDetailScreen> {
  bool _submitting = false;

  Booking get booking => widget.booking;

  Future<void> _submitDecision(bool isApproved) async {
    if (_submitting) return;
    final session = SessionRepository.generation;
    final message = isApproved
        ? 'Room condition for ${booking.roomName} verified.'
        : 'A layout mismatch report for ${booking.roomName} has been recorded.';

    setState(() => _submitting = true);
    try {
      await MockDataStore.instance.inspectBooking(
        booking.id,
        isApproved ? 'verified' : 'flagged',
        notes: message,
      );
    } catch (error) {
      // A refused or ambiguous inspection keeps the screen open and reports
      // the failure; no success is announced and nothing is dismissed.
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not record inspection: $error'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }
    if (mounted && SessionRepository.isCurrent(session)) {
      setState(() => _submitting = false);
    }

    // Discard the completion if the screen unmounted or the session changed.
    if (!mounted || !SessionRepository.isCurrent(session)) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isApproved ? AppColors.success : AppColors.error,
        duration: const Duration(seconds: 2),
      ),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final targetLayout =
        MockDataStore.instance.getRoomById(booking.roomId)?.targetLayout ??
        'Standard';
    final evaluation = CvLayoutEvaluator.evaluate(
      predictedLayout: booking.predictedLayout,
      cvConfidence: booking.cvConfidence,
      targetLayout: targetLayout,
    );
    final predictedLabel = evaluation.hasPrediction
        ? booking.predictedLayout!.trim()
        : 'Not analyzed yet';
    final confidenceLabel = evaluation.hasPrediction
        ? '${((booking.cvConfidence ?? 0.0) * 100).toStringAsFixed(1)}%'
        : '-';

    return Scaffold(
      appBar: AppBar(title: Text('Inspection ${booking.roomName}')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeaderCard(),
            const SizedBox(height: 20),
            _buildPhotoComparisonSection(),
            const SizedBox(height: 20),
            _buildCvMetricsCard(
              predicted: predictedLabel,
              target: targetLayout,
              confidence: confidenceLabel,
              evaluation: evaluation,
            ),
            if (booking.inspectionStatus.toLowerCase() != 'pending') ...[
              const SizedBox(height: 16),
              _buildInspectionRecordCard(),
            ],
            const SizedBox(height: 28),
            _buildActionButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  booking.roomName,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.lavender,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  booking.building,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Requester: ${booking.userName} (${booking.userNim})',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Schedule: ${DateTimeUtils.formatDate(booking.date)} • ${booking.startTime} - ${booking.endTime}',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Purpose: ${booking.purpose}',
            style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoComparisonSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Room Photo Documentation',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Visual comparison of the room before and after the activity.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildDetailPhotoBox(
                title: 'Before',
                subtitle: 'Key handover',
                imageUrl: booking.beforePhotoUrl,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildDetailPhotoBox(
                title: 'After',
                subtitle: 'Student checkout',
                imageUrl: booking.afterPhotoUrl,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDetailPhotoBox({
    required String title,
    required String subtitle,
    required String? imageUrl,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            color: AppColors.background,
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 130,
            width: double.infinity,
            child: imageUrl != null && imageUrl.isNotEmpty
                ? Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) =>
                        _buildPlaceholder(),
                  )
                : _buildPlaceholder(),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      color: AppColors.lavender,
      alignment: Alignment.center,
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.image_outlined, size: 28, color: AppColors.primary),
          SizedBox(height: 4),
          Text(
            'No photo available',
            style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildCvMetricsCard({
    required String predicted,
    required String target,
    required String confidence,
    required ({
      bool hasPrediction,
      bool autoSupported,
      bool isMatching,
      String badgeStatus,
      String badgeLabel,
      String summaryText,
      String noteText,
    })
    evaluation,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: evaluation.isMatching
              ? AppColors.success.withValues(alpha: 0.3)
              : AppColors.warning.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Computer Vision Analysis',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge(
                status: evaluation.badgeStatus,
                customLabel: evaluation.badgeLabel,
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          _buildRow('Inference Model', 'MobileNetV3-Small (Binary)'),
          const SizedBox(height: 6),
          _buildRow('Detected Condition', predicted),
          const SizedBox(height: 6),
          _buildRow('Target Layout', target),
          const SizedBox(height: 6),
          _buildRow('Confidence Score', confidence),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              evaluation.noteText,
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInspectionRecordCard() {
    final isVerified = booking.inspectionStatus.toLowerCase() == 'verified';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isVerified ? AppColors.successLight : AppColors.errorLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isVerified ? Icons.verified_outlined : Icons.flag_outlined,
            size: 18,
            color: isVerified ? AppColors.success : AppColors.error,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isVerified
                      ? 'Current Status: Verified'
                      : 'Current Status: Flagged',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isVerified ? AppColors.success : AppColors.error,
                  ),
                ),
                if (booking.inspectionNotes != null &&
                    booking.inspectionNotes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    booking.inspectionNotes!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          onPressed: _submitting ? null : () => _submitDecision(true),
          child: const Text('Mark Room Verified'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: _submitting ? null : () => _submitDecision(false),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.error,
            side: const BorderSide(color: AppColors.error),
          ),
          child: const Text('Flag for Rearrangement'),
        ),
      ],
    );
  }
}
