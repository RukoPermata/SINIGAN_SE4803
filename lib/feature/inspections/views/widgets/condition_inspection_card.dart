// PIC: Kaisar - Condition Inspection Card Widget - FR-15, FR-16, FR-17, FR-18

import 'package:flutter/material.dart';

import '../../../../config/theme/app_colors.dart';
import '../../../../core/helper/date_time_utils.dart';
import '../../../../core/resource/widgets/status_badge.dart';
import '../../../bookings/data/models/booking.dart';

/// Helper evaluasi hasil prediksi Computer Vision (Normal vs Non_Normal / Standard).
class CvLayoutEvaluator {
  CvLayoutEvaluator._();

  /// Ambang batas keyakinan minimum agar hasil prediksi otomatis dianggap cocok.
  static const double confidenceThreshold = 0.70;

  static bool isAutoTargetSupported(String targetLayout) {
    final normalized = targetLayout.trim().toLowerCase();
    return normalized == 'normal' ||
        normalized == 'standard' ||
        normalized == 'standar';
  }

  static bool isTidyPrediction(String? predictedLayout) {
    if (predictedLayout == null) return false;
    final normalized = predictedLayout.trim().toLowerCase();
    return normalized == 'normal' ||
        normalized == 'standard' ||
        normalized == 'standar';
  }

  /// Mengembalikan status evaluasi yang konsisten antara kartu antrean dan layar detail.
  static ({
    bool hasPrediction,
    bool autoSupported,
    bool isMatching,
    String badgeStatus,
    String badgeLabel,
    String summaryText,
    String noteText,
  })
  evaluate({
    required String? predictedLayout,
    required double? cvConfidence,
    required String targetLayout,
  }) {
    final hasPrediction =
        predictedLayout != null && predictedLayout.trim().isNotEmpty;
    final autoSupported = isAutoTargetSupported(targetLayout);

    if (!hasPrediction) {
      return (
        hasPrediction: false,
        autoSupported: autoSupported,
        isMatching: false,
        badgeStatus: 'pending',
        badgeLabel: 'Awaiting Photo',
        summaryText: 'AI MobileNetV3: No analysis yet',
        noteText: 'Note: Upload the after photo to run MobileNetV3 layout classification, or verify manually.',
      );
    }

    final confidence = cvConfidence ?? 0.0;
    final confidencePct = (confidence * 100).toStringAsFixed(1);
    final label = predictedLayout.trim();

    if (!autoSupported) {
      return (
        hasPrediction: true,
        autoSupported: false,
        isMatching: false,
        badgeStatus: 'pending',
        badgeLabel: 'Manual Review',
        summaryText: 'AI MobileNetV3: $label ($confidencePct%) • Manual check',
        noteText:
            'Note: Automated CV verification currently supports Standard/Normal rooms only (room target is $targetLayout). Please inspect manually.',
      );
    }

    final isTidy = isTidyPrediction(label);
    final isConfident = confidence >= confidenceThreshold;
    final isMatching = isTidy && isConfident;

    String noteText;
    if (isMatching) {
      noteText = 'Note: Detected room condition is Normal/Standard with confidence above 70%.';
    } else if (isTidy && !isConfident) {
      noteText =
          'Note: Detected as $label, but model confidence ($confidencePct%) is below 70%. Manual admin verification is recommended.';
    } else {
      noteText =
          'Note: A Non-Normal or rearranged layout ($label) was detected. Manual admin verification is recommended.';
    }

    return (
      hasPrediction: true,
      autoSupported: true,
      isMatching: isMatching,
      badgeStatus: isMatching ? 'approved' : 'pending',
      badgeLabel: isMatching ? 'Layout Matches' : 'Needs Review',
      summaryText: 'AI MobileNetV3: $label ($confidencePct%)',
      noteText: noteText,
    );
  }
}

/// Kartu ringkasan antrean pemeriksaan kondisi ruangan.
class ConditionInspectionCard extends StatelessWidget {
  const ConditionInspectionCard({
    super.key,
    required this.booking,
    required this.targetLayout,
    required this.onTap,
  });

  final Booking booking;
  final String targetLayout;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final evaluation = CvLayoutEvaluator.evaluate(
      predictedLayout: booking.predictedLayout,
      cvConfidence: booking.cvConfidence,
      targetLayout: targetLayout,
    );

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(evaluation.badgeStatus, evaluation.badgeLabel),
              const SizedBox(height: 4),
              _buildScheduleInfo(),
              const SizedBox(height: 12),
              _buildThumbnailsRow(),
              const SizedBox(height: 12),
              _buildAiSummaryBadge(
                evaluation.summaryText,
                evaluation.isMatching,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(String cvStatus, String cvLabel) {
    final inspection = booking.inspectionStatus.toLowerCase();
    final String badgeStatus;
    final String badgeLabel;

    if (inspection == 'verified') {
      badgeStatus = 'approved';
      badgeLabel = 'Verified';
    } else if (inspection == 'flagged') {
      badgeStatus = 'rejected';
      badgeLabel = 'Flagged';
    } else {
      badgeStatus = cvStatus;
      badgeLabel = cvLabel;
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            booking.roomName,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        StatusBadge(status: badgeStatus, customLabel: badgeLabel),
      ],
    );
  }

  Widget _buildScheduleInfo() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${booking.building} • ${DateTimeUtils.formatDate(booking.date)} (${booking.startTime} - ${booking.endTime})',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          'Requester: ${booking.userName} (${booking.userNim})',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildThumbnailsRow() {
    return Row(
      children: [
        Expanded(
          child: _buildThumbnailBox(
            label: 'Before Photo',
            imageUrl: booking.beforePhotoUrl,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildThumbnailBox(
            label: 'After Photo',
            imageUrl: booking.afterPhotoUrl,
          ),
        ),
      ],
    );
  }

  Widget _buildThumbnailBox({
    required String label,
    required String? imageUrl,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 4),
        Container(
          height: 80,
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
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
    );
  }

  Widget _buildPlaceholder() {
    return Container(
      color: AppColors.lavender,
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_outlined,
        size: 24,
        color: AppColors.primary,
      ),
    );
  }

  Widget _buildAiSummaryBadge(String summaryText, bool isMatching) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            isMatching
                ? Icons.check_circle_outline
                : Icons.warning_amber_rounded,
            size: 16,
            color: isMatching ? AppColors.success : AppColors.warning,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              summaryText,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const Icon(
            Icons.chevron_right,
            size: 18,
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}
