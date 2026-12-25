// PIC: Kaisar - Condition Inspection Card Widget - FR-15, FR-16, FR-17, FR-18

import 'package:flutter/material.dart';

import '../../../../config/theme/app_colors.dart';
import '../../../../core/helper/date_time_utils.dart';
import '../../../../core/resource/widgets/status_badge.dart';
import '../../../bookings/data/models/booking.dart';
import '../../controllers/inspection_presentation.dart';

export '../../controllers/inspection_presentation.dart'
    show AnalysisSource, InspectionPresentation;

/// Kartu ringkasan antrean pemeriksaan kondisi ruangan.
///
/// Renders only what [InspectionPresentation] states: the persisted inspection
/// status, the real room target and a truthful analysis line. No score, model
/// name, layout-match claim or verified badge is derived from a stored
/// prediction.
class ConditionInspectionCard extends StatelessWidget {
  const ConditionInspectionCard({
    super.key,
    required this.presentation,
    required this.onTap,
  });

  final InspectionPresentation presentation;
  final VoidCallback onTap;

  Booking get booking => presentation.booking;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 4),
              _buildScheduleInfo(),
              const SizedBox(height: 12),
              _buildThumbnailsRow(),
              const SizedBox(height: 12),
              _buildTargetRow(),
              const SizedBox(height: 8),
              _buildAnalysisSummary(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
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
        StatusBadge(
          status: presentation.badgeStatus,
          customLabel: presentation.badgeLabel,
        ),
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
          child: imageUrl != null && imageUrl.trim().isNotEmpty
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

  Widget _buildTargetRow() {
    return Row(
      children: [
        const Icon(
          Icons.grid_view_outlined,
          size: 14,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 6),
        Text(
          'Room target: ${presentation.targetLayoutLabel}',
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildAnalysisSummary() {
    final verified = presentation.inspectionStatus == 'verified';
    final flagged = presentation.inspectionStatus == 'flagged';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(
            verified
                ? Icons.check_circle_outline
                : (flagged ? Icons.flag_outlined : Icons.info_outline),
            size: 16,
            color: verified
                ? AppColors.success
                : (flagged ? AppColors.error : AppColors.warning),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              presentation.inspectionStatus == 'pending'
                  ? presentation.evidenceMessage
                  : 'Manual decision: ${presentation.badgeLabel}',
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
