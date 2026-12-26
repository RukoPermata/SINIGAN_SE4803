import 'package:flutter/material.dart';

import '../../../../config/network/api_transport.dart';
import '../../../../config/theme/app_colors.dart';
import '../../../../config/theme/app_text_styles.dart';
import '../../data/models/room.dart';

/// Modal Form Tambah atau Edit Ruangan Kampus
class RoomFormSheet extends StatefulWidget {
  const RoomFormSheet({super.key, required this.room, required this.onSave});

  final Room? room;
  final Future<void> Function(Room) onSave;

  @override
  State<RoomFormSheet> createState() => _RoomFormSheetState();
}

class _RoomFormSheetState extends State<RoomFormSheet> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _nameController;
  late TextEditingController _buildingController;
  late TextEditingController _floorController;
  late TextEditingController _capacityController;
  late TextEditingController _facilitiesController;
  late TextEditingController _imageUrlController;
  late TextEditingController _locationNotesController;
  late TextEditingController _descriptionController;

  late String _targetLayout;
  late bool _isActive;
  bool _saving = false;

  final List<String> _layoutOptions = const [
    'Standard',
    'Exam',
    'Discussion',
    'Seminar',
  ];
  final List<String> _commonBuildings = const [
    'TULT Building',
    'Tokong Nanas Building (KU3)',
    'Panambulai Building (FIF)',
    'Student Center Building',
    'Common Lecture Building (GKB)',
  ];

  @override
  void initState() {
    super.initState();
    final r = widget.room;
    _nameController = TextEditingController(text: r?.name ?? '');
    _buildingController = TextEditingController(
      text: r?.building ?? _commonBuildings.first,
    );
    _floorController = TextEditingController(text: r?.floor.toString() ?? '1');
    _capacityController = TextEditingController(
      text: r?.capacity.toString() ?? '40',
    );
    _facilitiesController = TextEditingController(
      text:
          r?.facilities.join(', ') ??
          'HD Projector, AC, Whiteboard, Wi-Fi Eduroam',
    );
    _imageUrlController = TextEditingController(
      text: r?.imageUrl ?? 'https://images.unsplash.com/photo-1580582932707-520aed937b7b?auto=format&fit=crop&w=800&q=80',
    );
    _locationNotesController = TextEditingController(
      text: r?.locationNotes ?? '',
    );
    _descriptionController = TextEditingController(text: r?.description ?? '');
    _targetLayout = _normalizeLayout(r?.targetLayout);
    _isActive = r?.isActive ?? true;
  }

  /// Maps legacy layout values (e.g. persisted Indonesian ones) to the current
  /// option set so the dropdown always has a matching item.
  String _normalizeLayout(String? value) {
    const legacy = {
      'Standar': 'Standard',
      'Ujian': 'Exam',
      'Diskusi': 'Discussion',
    };
    final normalized = legacy[value] ?? value;
    if (normalized != null && _layoutOptions.contains(normalized)) {
      return normalized;
    }
    return 'Standard';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _buildingController.dispose();
    _floorController.dispose();
    _capacityController.dispose();
    _facilitiesController.dispose();
    _imageUrlController.dispose();
    _locationNotesController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final facilities = _facilitiesController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final room = Room(
      id:
          widget.room?.id ??
          'room-${_nameController.text.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '-')}-${DateTime.now().millisecondsSinceEpoch}',
      name: _nameController.text.trim(),
      building: _buildingController.text.trim(),
      floor: int.tryParse(_floorController.text.trim()) ?? 1,
      capacity: int.tryParse(_capacityController.text.trim()) ?? 40,
      facilities: facilities.isNotEmpty ? facilities : ['AC', 'Whiteboard'],
      imageUrl: _imageUrlController.text.trim().isNotEmpty
          ? _imageUrlController.text.trim()
          : 'https://images.unsplash.com/photo-1580582932707-520aed937b7b?auto=format&fit=crop&w=800&q=80',
      isActive: _isActive,
      targetLayout: _targetLayout,
      description: _descriptionController.text.trim(),
      locationNotes: _locationNotesController.text.trim(),
    );

    try {
      await widget.onSave(room);
      if (!mounted) return;
      Navigator.pop(context);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Failed to ${widget.room != null ? 'update' : 'add'} room: ${error.message}',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.room != null;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle bar
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Judul Modal
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isEdit ? 'Edit Room' : 'Add New Room',
                      style: AppTextStyles.cardTitle.copyWith(fontSize: 18),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isEdit ? 'Update the room details and availability status.' : 'Fill in the room details to add it to the campus catalog.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 20),

                // Kode/Nama Ruangan
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Room Name / Code *',
                    hintText: 'e.g. TULT-0801 or Multimedia Lab 2',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Room name is required'
                      : null,
                ),
                const SizedBox(height: 14),

                // Gedung (Pilihan Cepat & Kustomisasi)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      _commonBuildings.contains(_buildingController.text)
                      ? _buildingController.text
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Select Campus Building',
                  ),
                  items: _commonBuildings.map((b) {
                    return DropdownMenuItem<String>(
                      value: b,
                      child: Text(b, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _buildingController.text = val;
                      });
                    }
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _buildingController,
                  decoration: const InputDecoration(
                    labelText: 'Building Name *',
                    hintText: 'Or customize the building name...',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Building is required'
                      : null,
                ),
                const SizedBox(height: 14),

                // Lantai & Kapasitas
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _floorController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Floor *',
                          hintText: 'e.g. 7',
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'Required';
                          if (int.tryParse(v.trim()) == null) {
                            return 'Must be a number';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _capacityController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Capacity (People) *',
                          hintText: 'e.g. 40',
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return 'Required';
                          if (int.tryParse(v.trim()) == null) {
                            return 'Must be a number';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Tata Letak Target Ruangan
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _targetLayout,
                  decoration: const InputDecoration(
                    labelText: 'Target Layout (AI Verification)',
                  ),
                  items: <String>{..._layoutOptions, _targetLayout}.map((
                    layout,
                  ) {
                    return DropdownMenuItem<String>(
                      value: layout,
                      child: Text(layout),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _targetLayout = val;
                      });
                    }
                  },
                ),
                const SizedBox(height: 14),

                // Fasilitas
                TextFormField(
                  controller: _facilitiesController,
                  decoration: const InputDecoration(
                    labelText: 'Facilities (comma-separated)',
                    hintText: 'AC, Projector, Whiteboard, Wi-Fi',
                  ),
                ),
                const SizedBox(height: 14),

                // Catatan Posisi / Lokasi
                TextFormField(
                  controller: _locationNotesController,
                  decoration: const InputDecoration(
                    labelText: 'Location Notes',
                    hintText:
                        'e.g. West Wing, near the floor 7 emergency stairs',
                  ),
                ),
                const SizedBox(height: 14),

                // Deskripsi Ruangan
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Short Description',
                    hintText: 'Room purpose (lecture, lab, etc.)',
                  ),
                ),
                const SizedBox(height: 14),

                // URL Foto
                TextFormField(
                  controller: _imageUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Room Photo URL',
                    hintText: 'https://...',
                  ),
                ),
                const SizedBox(height: 14),

                // Toggle Keaktifan Ruangan
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Room Availability Status',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            _isActive
                                ? 'The room can be found and booked by students'
                                : 'The room is temporarily disabled',
                            style: TextStyle(
                              fontSize: 11,
                              color: _isActive
                                  ? AppColors.success
                                  : AppColors.error,
                            ),
                          ),
                        ],
                      ),
                      Switch.adaptive(
                        value: _isActive,
                        activeThumbColor: AppColors.success,
                        activeTrackColor: AppColors.successLight,
                        onChanged: (val) {
                          setState(() {
                            _isActive = val;
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Tombol Simpan
                ElevatedButton(
                  onPressed: _saving ? null : _submit,
                  child: Text(isEdit ? 'Save Changes' : 'Add Room'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
