import 'package:flutter/material.dart';

import '../../../config/network/api_transport.dart';
import '../../../config/theme/app_colors.dart';
import '../../../core/helper/date_time_utils.dart';
import '../../rooms/data/models/room.dart';
import '../data/models/blackout_period.dart';

/// Dialog for adding a blackout (closure) period.
///
/// Builds an ID-free [ClosureInput] with civil `YYYY-MM-DD` dates (a one-day
/// closure sends the same start and end date). It awaits [onSave] and only
/// closes on success; a refusal keeps the dialog and every chosen value open.
class ClosureFormDialog extends StatefulWidget {
  const ClosureFormDialog({
    super.key,
    required this.rooms,
    required this.onSave,
  });

  final List<Room> rooms;
  final Future<void> Function(ClosureInput input) onSave;

  @override
  State<ClosureFormDialog> createState() => _ClosureFormDialogState();
}

class _ClosureFormDialogState extends State<ClosureFormDialog> {
  final _formKey = GlobalKey<FormState>();

  bool _appliesToAllRooms = true;
  String? _selectedRoomId;

  late DateTimeRange _selectedDateRange;

  final _titleCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final _createdByCtrl = TextEditingController(
    text: 'Academic Administration Bureau (BAA)',
  );

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedRoomId = widget.rooms.isNotEmpty ? widget.rooms.first.id : null;
    // Default to a one-day closure tomorrow (WIB civil date), which is the
    // smallest valid closure and matches the picker's inclusive range.
    final tomorrow = CampusTime.parseCivilDate(CampusTime.today())!
        .add(const Duration(days: 1));
    _selectedDateRange = DateTimeRange(start: tomorrow, end: tomorrow);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _reasonCtrl.dispose();
    _createdByCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    if (!_appliesToAllRooms && _selectedRoomId == null) return;
    setState(() => _saving = true);

    final input = ClosureInput(
      roomId: _appliesToAllRooms ? null : _selectedRoomId,
      title: _titleCtrl.text.trim(),
      reason: _reasonCtrl.text.trim(),
      startDate: CampusTime.formatCivil(_selectedDateRange.start),
      endDate: CampusTime.formatCivil(_selectedDateRange.end),
      isActive: true,
      createdBy: _createdByCtrl.text.trim().isEmpty
          ? 'Academic Administration Bureau (BAA)'
          : _createdByCtrl.text.trim(),
    );

    try {
      await widget.onSave(input);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to save blackout: ${error.message}'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = widget.rooms;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.errorLight,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.block, color: AppColors.error, size: 22),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Date Blackout',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: MediaQuery.of(context).size.width * 0.9,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Cakupan Ruangan
                const Text(
                  'Blocked Room Scope *',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),

                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          setState(() => _appliesToAllRooms = true);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 8,
                          ),
                          decoration: BoxDecoration(
                            color: _appliesToAllRooms
                                ? AppColors.primary.withValues(alpha: 0.12)
                                : AppColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _appliesToAllRooms
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.public,
                                size: 16,
                                color: _appliesToAllRooms
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'All Rooms',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _appliesToAllRooms
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _appliesToAllRooms
                                      ? AppColors.primaryDark
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          setState(() => _appliesToAllRooms = false);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 8,
                          ),
                          decoration: BoxDecoration(
                            color: !_appliesToAllRooms
                                ? AppColors.primary.withValues(alpha: 0.12)
                                : AppColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: !_appliesToAllRooms
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.meeting_room,
                                size: 16,
                                color: !_appliesToAllRooms
                                    ? AppColors.primary
                                    : AppColors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Specific Rooms',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: !_appliesToAllRooms
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: !_appliesToAllRooms
                                      ? AppColors.primaryDark
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (!_appliesToAllRooms) ...[
                  const Text(
                    'Select Specific Room *',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: _selectedRoomId,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    items: rooms.map((r) {
                      return DropdownMenuItem(
                        value: r.id,
                        child: Text('${r.name} - ${r.building}'),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedRoomId = val);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                ],

                // Judul Periode Pemblokiran
                const Text(
                  'Agenda Title / Blackout Reason *',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _titleCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Midterm Week 2024/2025',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty
                      ? 'Blackout title is required'
                      : null,
                ),
                const SizedBox(height: 14),

                // Pemilihan Rentang Tanggal
                const Text(
                  'Blackout Date Range *',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final picked = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2025, 1, 1),
                      lastDate: DateTime(2027, 12, 31),
                      initialDateRange: _selectedDateRange,
                      helpText: 'Select Blackout Date Range',
                      confirmText: 'Select',
                      cancelText: 'Cancel',
                    );
                    if (picked != null && mounted) {
                      setState(() => _selectedDateRange = picked);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(12),
                      color: AppColors.background,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.date_range,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${DateTimeUtils.formatDate(_selectedDateRange.start)} - ${DateTimeUtils.formatDate(_selectedDateRange.end)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.edit_calendar_outlined,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Alasan Detail
                const Text(
                  'Description / Policy Notes *',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _reasonCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: 'Explain why the room is disabled for booking...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.all(12),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty
                      ? 'Reason description is required'
                      : null,
                ),
                const SizedBox(height: 14),

                // Unit Pembuat Kebijakan
                const Text(
                  'Issued By / Unit *',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _createdByCtrl,
                  decoration: InputDecoration(
                    hintText: 'Academic Administration Bureau (BAA)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text(
            'Cancel',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save Blackout'),
        ),
      ],
    );
  }
}
