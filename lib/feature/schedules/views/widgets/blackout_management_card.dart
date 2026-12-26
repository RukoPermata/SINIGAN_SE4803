import 'package:flutter/material.dart';

import '../../../../config/theme/app_colors.dart';
import '../../../../config/theme/app_text_styles.dart';
import '../../../../core/helper/date_time_utils.dart';
import '../../../../core/resource/widgets/status_badge.dart';
import '../../data/models/blackout_period.dart';

/// Kartu satu periode blackout untuk layar manajemen jadwal.
class BlackoutManagementCard extends StatelessWidget {
  const BlackoutManagementCard({
    super.key,
    required this.item,
    required this.toggling,
    required this.onToggle,
    required this.onDelete,
  });

  final BlackoutPeriod item;
  final bool toggling;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: item.isActive
              ? AppColors.border
              : AppColors.border.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status, Ruangan Scope, and Toggle Switch
            Row(
              children: [
                StatusBadge(
                  status: item.isActive ? 'active' : 'inactive',
                  customLabel: item.isActive ? 'Active' : 'Inactive',
                ),
                const SizedBox(width: 8),

                // Scope Tag
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: item.appliesToAllRooms
                        ? AppColors.primary.withValues(alpha: 0.1)
                        : Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.appliesToAllRooms
                            ? Icons.public
                            : Icons.meeting_room,
                        size: 13,
                        color: item.appliesToAllRooms
                            ? AppColors.primary
                            : Colors.amber.shade900,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        item.roomName,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: item.appliesToAllRooms
                              ? AppColors.primaryDark
                              : Colors.amber.shade900,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),

                // Toggle Switch
                Switch(
                  value: item.isActive,
                  activeThumbColor: AppColors.primary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: toggling
                      ? null
                      : (val) => onToggle(val),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Title
            Text(
              item.title,
              style: AppTextStyles.cardTitle.copyWith(
                fontSize: 16,
                color: item.isActive
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),

            // Date Range Box
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.date_range_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${DateTimeUtils.formatDate(item.startDate)} to ${DateTimeUtils.formatDate(item.endDate)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Reason / Alasan
            Text(
              item.reason,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),

            const Divider(color: AppColors.border, height: 1),
            const SizedBox(height: 8),

            // Footer: Created By & Action Hapus
            Row(
              children: [
                const Icon(
                  Icons.admin_panel_settings_outlined,
                  size: 15,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.createdBy,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.error,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                  ),
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text(
                    'Cancel & Delete',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
