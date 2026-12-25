// PIC: Kaisar - Room Condition Detail Screen - FR-15, FR-16, FR-17, FR-18

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../../core/resource/widgets/status_badge.dart';
import '../../../data/repositories/session_repository.dart';
import '../bindings/inspection_binding.dart';
import '../controllers/inspection_detail_controller.dart';
import '../controllers/inspection_presentation.dart';

/// Layar rincian pemeriksaan kondisi ruangan.
///
/// Resolves its record **by ID** from the confirmed owners through
/// [InspectionDetailController] and applies the queue's evidence and prediction
/// rules: the decision is enabled only after both photos of the **same**
/// confirmed revision have displayed, a changed pair resets both checks, and
/// nothing about the stored analysis is presented as a score, a model name or a
/// verification. Manual review works without any analysis.
class RoomConditionDetailScreen extends StatefulWidget {
  const RoomConditionDetailScreen({
    super.key,
    required this.bookingId,
    this.viewModel,
  });

  /// ID of the booking under inspection.
  final String bookingId;

  /// Injected route-local model; defaults to the production binding.
  final InspectionDetailController? viewModel;

  @override
  State<RoomConditionDetailScreen> createState() =>
      _RoomConditionDetailScreenState();
}

class _RoomConditionDetailScreenState extends State<RoomConditionDetailScreen> {
  late final InspectionDetailController _controller;
  late final bool _ownsController;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.viewModel == null;
    _controller =
        widget.viewModel ??
        InspectionBinding.detailController(widget.bookingId);
    _notesController = TextEditingController(text: _controller.notes);
  }

  @override
  void dispose() {
    _notesController.dispose();
    if (_ownsController) {
      _controller.onClose();
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _submitDecision(String inspectionStatus) async {
    if (!_controller.canSubmitDecision) return;
    final session = SessionRepository.generation;
    final isVerified = inspectionStatus == 'verified';
    final message = isVerified
        ? 'Room condition for ${_controller.booking?.roomName ?? 'the room'} verified.'
        : 'A layout mismatch report for ${_controller.booking?.roomName ?? 'the room'} has been recorded.';

    final InspectionDecisionOutcome outcome;
    try {
      outcome = await _controller.submitDecision(inspectionStatus);
    } on SessionSuperseded {
      return;
    } catch (error) {
      if (!mounted || !SessionRepository.isCurrent(session)) return;
      _showError('Could not record inspection: $error');
      return;
    }
    // Discard the completion if the screen unmounted or the session changed.
    if (!mounted || !SessionRepository.isCurrent(session)) return;

    switch (outcome) {
      case InspectionDecisionOutcome.confirmed:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: isVerified ? AppColors.success : AppColors.error,
            duration: const Duration(seconds: 2),
          ),
        );
        Navigator.pop(context, true);
        return;
      case InspectionDecisionOutcome.alreadyDecided:
        // A decision is persisted: it is shown as final, never retried.
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This record already has a recorded decision.'),
          ),
        );
        return;
      case InspectionDecisionOutcome.unresolved:
        _showError(
          'Could not confirm the decision. Both photos were reloaded — review '
          'them again and decide explicitly.',
        );
        return;
      case InspectionDecisionOutcome.refused:
        _showError(
          'Could not record inspection: '
          '${_controller.lastError ?? 'the server refused the request.'}',
        );
        return;
      case InspectionDecisionOutcome.blocked:
        _showError(_controller.lastError ?? 'A decision is not possible yet.');
        return;
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppColors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<InspectionDetailController>(
      key: ObjectKey(_controller),
      init: _controller,
      global: false,
      builder: (controller) {
        final presentation = controller.presentation;
        if (presentation == null) return _buildMissing();
        return _buildScaffold(controller, presentation);
      },
    );
  }

  Widget _buildMissing() {
    return Scaffold(
      appBar: AppBar(title: const Text('Inspection')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(
                Icons.search_off_outlined,
                size: 56,
                color: AppColors.textSecondary,
              ),
              SizedBox(height: 12),
              Text(
                'Record Not Found',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'This booking is no longer in the confirmed list.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScaffold(
    InspectionDetailController controller,
    InspectionPresentation presentation,
  ) {
    final booking = presentation.booking;
    return Scaffold(
      appBar: AppBar(
        title: Text('Inspection ${booking.roomName}'),
        actions: [
          IconButton(
            onPressed: controller.isSubmitting ? null : controller.reload,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Reload this record',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeaderCard(presentation),
            const SizedBox(height: 20),
            _buildPhotoComparisonSection(controller, presentation),
            const SizedBox(height: 20),
            _buildAnalysisCard(presentation),
            if (presentation.isDecided) ...[
              const SizedBox(height: 16),
              _buildInspectionRecordCard(presentation),
            ],
            const SizedBox(height: 20),
            _buildNotesField(controller),
            const SizedBox(height: 16),
            _buildDecisionState(controller, presentation),
            const SizedBox(height: 12),
            _buildActionButtons(controller, presentation),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderCard(InspectionPresentation presentation) {
    final booking = presentation.booking;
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
              StatusBadge(
                status: presentation.badgeStatus,
                customLabel: presentation.badgeLabel,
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

  Widget _buildPhotoComparisonSection(
    InspectionDetailController controller,
    InspectionPresentation presentation,
  ) {
    final revision = controller.displayedRevision;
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
        Text(
          revision == null
              ? 'The server has not confirmed this photo pair yet.'
              : 'Both photos must display from the same confirmed pair before a '
                    'decision.',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildPhotoBox(
                controller,
                side: InspectionPhotoSide.before,
                title: 'Before',
                subtitle: 'Key handover',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildPhotoBox(
                controller,
                side: InspectionPhotoSide.after,
                title: 'After',
                subtitle: 'Student checkout',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPhotoBox(
    InspectionDetailController controller, {
    required InspectionPhotoSide side,
    required String title,
    required String subtitle,
  }) {
    final url = controller.photoUrl(side);
    final state = side == InspectionPhotoSide.before
        ? controller.beforeState
        : controller.afterState;
    final revision = controller.displayedRevision;
    final attempt = controller.attemptFor(side);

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
            child: _buildPhotoContent(
              controller,
              side: side,
              url: url,
              state: state,
              revision: revision,
              attempt: attempt,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoContent(
    InspectionDetailController controller, {
    required InspectionPhotoSide side,
    required String? url,
    required EvidenceImageState state,
    required String? revision,
    required int attempt,
  }) {
    if (url == null || revision == null) {
      return _buildPlaceholder('No photo available');
    }
    if (state == EvidenceImageState.failed) {
      return _buildRetry(side);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.network(
          url,
          key: ValueKey('${side.name}:$revision:$attempt'),
          fit: BoxFit.cover,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return _buildPlaceholder('Loading photo...');
          },
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                controller.markImageLoaded(side, revision: revision, url: url);
              });
              return child;
            }
            return _buildPlaceholder('Loading photo...');
          },
          errorBuilder: (context, error, stackTrace) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              controller.markImageFailed(side, revision: revision, url: url);
            });
            return _buildPlaceholder('Photo failed to load');
          },
        ),
        if (state == EvidenceImageState.loaded)
          const Positioned(
            right: 6,
            bottom: 6,
            child: Icon(Icons.check_circle, size: 18, color: AppColors.success),
          ),
      ],
    );
  }

  Widget _buildRetry(InspectionPhotoSide side) {
    return Container(
      color: AppColors.lavender,
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.broken_image_outlined,
            size: 24,
            color: AppColors.error,
          ),
          const SizedBox(height: 4),
          const Text(
            'Photo failed to load',
            style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => _controller.retryImage(side),
            child: const Text('Retry photo'),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder(String message) {
    return Container(
      color: AppColors.lavender,
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.image_outlined, size: 28, color: AppColors.primary),
          const SizedBox(height: 4),
          Text(
            message,
            style: const TextStyle(
              fontSize: 10,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalysisCard(InspectionPresentation presentation) {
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
            children: [
              const Expanded(
                child: Text(
                  'Stored Analysis',
                  style: TextStyle(
                    fontSize: 14,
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
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          _buildRow('Analysis source', presentation.analysisHeadline),
          const SizedBox(height: 6),
          _buildRow(
            'Room target',
            presentation.targetLayoutLabel,
            valueKey: const ValueKey('room-target-value'),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              presentation.analysisDetail,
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

  Widget _buildInspectionRecordCard(InspectionPresentation presentation) {
    final booking = presentation.booking;
    final isVerified = presentation.inspectionStatus == 'verified';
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
                if (booking.inspectedBy != null &&
                    booking.inspectedBy!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Recorded by ${booking.inspectedBy}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (booking.inspectedAt != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'At ${DateTimeUtils.formatDateTime(booking.inspectedAt!)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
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

  Widget _buildNotesField(InspectionDetailController controller) {
    return TextField(
      controller: _notesController,
      enabled: !controller.isSubmitting && !controller.decidedElsewhere,
      maxLines: 3,
      decoration: const InputDecoration(
        labelText: 'Inspection note (optional)',
        hintText: 'Describe what you observed in the room',
      ),
      onChanged: controller.setNotes,
    );
  }

  Widget _buildDecisionState(
    InspectionDetailController controller,
    InspectionPresentation presentation,
  ) {
    final canSubmit = controller.canSubmitDecision;
    final message = controller.decidedElsewhere
        ? 'This record already has a recorded decision.'
        : controller.blockedReason;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: canSubmit ? AppColors.successLight : AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        message,
        style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
      ),
    );
  }

  Widget _buildActionButtons(
    InspectionDetailController controller,
    InspectionPresentation presentation,
  ) {
    if (presentation.isDecided || controller.decidedElsewhere) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text(
          'A decision is already recorded for this record.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }

    final enabled = controller.canSubmitDecision;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElevatedButton(
          onPressed: enabled ? () => _submitDecision('verified') : null,
          child: Text(
            controller.isSubmitting ? 'Recording...' : 'Mark Room Verified',
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: enabled ? () => _submitDecision('flagged') : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.error,
            side: const BorderSide(color: AppColors.error),
          ),
          child: const Text('Flag for Rearrangement'),
        ),
      ],
    );
  }

  Widget _buildRow(String label, String value, {Key? valueKey}) {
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
            key: valueKey,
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
}
