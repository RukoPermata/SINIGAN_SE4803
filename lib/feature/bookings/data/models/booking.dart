/// Status permohonan peminjaman ruangan.
enum BookingStatus {
  pending('pending', 'Pending'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const BookingStatus(this.value, this.label);

  final String value;
  final String label;

  /// Helper untuk mengubah string status menjadi enum BookingStatus.
  ///
  /// Kept for legacy persisted rows: an unknown value falls back to pending so
  /// an old cache entry still loads. The wire parser ([parseWire]) never uses
  /// this fallback — an unknown server status is a contract failure.
  static BookingStatus fromString(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'disetujui':
        return BookingStatus.approved;
      case 'rejected':
      case 'ditolak':
        return BookingStatus.rejected;
      case 'pending':
      case 'menunggu':
      default:
        return BookingStatus.pending;
    }
  }

  /// Strict wire status: only the three known server values are accepted.
  /// Returns null for anything else, so the caller can raise a contract error.
  static BookingStatus? tryParseWire(String? status) {
    switch (status) {
      case 'pending':
        return BookingStatus.pending;
      case 'approved':
        return BookingStatus.approved;
      case 'rejected':
        return BookingStatus.rejected;
      default:
        return null;
    }
  }
}

/// Known server inspection statuses. Anything else is a contract failure.
const Set<String> kInspectionStatuses = {'pending', 'verified', 'flagged'};

/// Model entitas peminjaman ruangan kampus untuk SINI-GAN.
class Booking {
  const Booking({
    required this.id,
    required this.roomId,
    required this.roomName,
    required this.building,
    required this.userName,
    required this.userNim,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.purpose,
    this.status = BookingStatus.pending,
    this.rejectionReason,
    this.beforePhotoUrl,
    this.afterPhotoUrl,
    this.predictedLayout,
    this.cvConfidence,
    this.createdAt,
    this.userId,
    this.inspectionStatus = 'pending',
    this.inspectionNotes,
    this.inspectedBy,
    this.inspectedAt,
    this.evidenceRevision,
  });

  /// Identitas unik peminjaman (misal: 'book-001')
  final String id;

  /// ID ruangan yang dipinjam
  final String roomId;

  /// Nama/Kode ruangan (misal: 'TULT-0701')
  final String roomName;

  /// Nama gedung ruangan
  final String building;

  /// Nama mahasiswa pemohon (misal: 'Raka Pratama')
  final String userName;

  /// NIM mahasiswa pemohon (misal: '1301213001')
  final String userNim;

  /// Tanggal kegiatan
  final DateTime date;

  /// Jam mulai (misal: '09:00')
  final String startTime;

  /// Jam selesai (misal: '11:30')
  final String endTime;

  /// Deskripsi tujuan kegiatan
  final String purpose;

  /// Status pengajuan (pending, approved, rejected)
  final BookingStatus status;

  /// Alasan penolakan jika permohonan ditolak oleh admin
  final String? rejectionReason;

  /// URL foto kondisi ruangan sebelum digunakan
  final String? beforePhotoUrl;

  /// URL foto kondisi ruangan sesudah digunakan
  final String? afterPhotoUrl;

  /// Hasil analisis layout model CV (misal: 'Standar', 'Diskusi')
  final String? predictedLayout;

  /// Tingkat keyakinan model CV (misal: 0.94 untuk 94%)
  final double? cvConfidence;

  /// Waktu pengajuan dibuat
  final DateTime? createdAt;

  /// ID pengguna pemohon dari backend
  final String? userId;

  /// Status inspeksi kondisi ruangan ('pending', 'verified', 'flagged')
  final String inspectionStatus;

  /// Catatan inspeksi admin
  final String? inspectionNotes;

  /// Admin who recorded the inspection decision, when known.
  final String? inspectedBy;

  /// When the inspection decision was recorded.
  final DateTime? inspectedAt;

  /// Opaque server-issued evidence identity for the reviewed before/after pair.
  /// Null for an incomplete or untrusted pair, or a legacy decision without
  /// proven identity; never inferred from two URLs alone.
  final String? evidenceRevision;

  /// The evidence identity a decision may bind to, or null when this row
  /// cannot authorize one.
  ///
  /// A missing, blank or non-string identity is not proof of anything, and a
  /// revision only identifies evidence when both sides of the pair are
  /// present. Nothing is ever inferred from two URLs: a row with photos but no
  /// server revision stays null, so it awaits evidence instead of enabling a
  /// decision. The value is opaque and is returned exactly as issued.
  String? get provenEvidenceRevision {
    final revision = evidenceRevision;
    if (revision == null || revision.trim().isEmpty) return null;
    final before = beforePhotoUrl?.trim() ?? '';
    final after = afterPhotoUrl?.trim() ?? '';
    if (before.isEmpty || after.isEmpty) return null;
    return revision;
  }

  /// Helper untuk membuat salinan baru objek Booking dengan field yang diperbarui
  Booking copyWith({
    String? id,
    String? roomId,
    String? roomName,
    String? building,
    String? userName,
    String? userNim,
    DateTime? date,
    String? startTime,
    String? endTime,
    String? purpose,
    BookingStatus? status,
    String? rejectionReason,
    String? beforePhotoUrl,
    String? afterPhotoUrl,
    String? predictedLayout,
    double? cvConfidence,
    DateTime? createdAt,
    String? userId,
    String? inspectionStatus,
    String? inspectionNotes,
    String? inspectedBy,
    DateTime? inspectedAt,
    String? evidenceRevision,
  }) {
    return Booking(
      id: id ?? this.id,
      roomId: roomId ?? this.roomId,
      roomName: roomName ?? this.roomName,
      building: building ?? this.building,
      userName: userName ?? this.userName,
      userNim: userNim ?? this.userNim,
      date: date ?? this.date,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      purpose: purpose ?? this.purpose,
      status: status ?? this.status,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      beforePhotoUrl: beforePhotoUrl ?? this.beforePhotoUrl,
      afterPhotoUrl: afterPhotoUrl ?? this.afterPhotoUrl,
      predictedLayout: predictedLayout ?? this.predictedLayout,
      cvConfidence: cvConfidence ?? this.cvConfidence,
      createdAt: createdAt ?? this.createdAt,
      userId: userId ?? this.userId,
      inspectionStatus: inspectionStatus ?? this.inspectionStatus,
      inspectionNotes: inspectionNotes ?? this.inspectionNotes,
      inspectedBy: inspectedBy ?? this.inspectedBy,
      inspectedAt: inspectedAt ?? this.inspectedAt,
      evidenceRevision: evidenceRevision ?? this.evidenceRevision,
    );
  }

  /// Serialisasi entitas ke Map agar dapat disimpan sebagai JSON lokal.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'roomId': roomId,
      'roomName': roomName,
      'building': building,
      'userName': userName,
      'userNim': userNim,
      'date': date.toIso8601String(),
      'startTime': startTime,
      'endTime': endTime,
      'purpose': purpose,
      'status': status.value,
      'rejectionReason': rejectionReason,
      'beforePhotoUrl': beforePhotoUrl,
      'afterPhotoUrl': afterPhotoUrl,
      'predictedLayout': predictedLayout,
      'cvConfidence': cvConfidence,
      'createdAt': createdAt?.toIso8601String(),
      'userId': userId,
      'inspectionStatus': inspectionStatus,
      'inspectionNotes': inspectionNotes,
      'inspectedBy': inspectedBy,
      'inspectedAt': inspectedAt?.toIso8601String(),
      'evidenceRevision': evidenceRevision,
    };
  }

  /// Membuat entitas Booking dari Map hasil dekode JSON.
  factory Booking.fromJson(Map<String, dynamic> json) {
    return Booking(
      id: json['id'] as String,
      roomId: json['roomId'] as String,
      roomName: json['roomName'] as String,
      building: json['building'] as String? ?? '',
      userName: json['userName'] as String? ?? '',
      userNim: json['userNim'] as String? ?? '',
      date: DateTime.parse(json['date'] as String),
      startTime: json['startTime'] as String? ?? '00:00',
      endTime: json['endTime'] as String? ?? '00:00',
      purpose: json['purpose'] as String? ?? '',
      status: BookingStatus.fromString(json['status'] as String? ?? 'pending'),
      rejectionReason: json['rejectionReason'] as String?,
      beforePhotoUrl: json['beforePhotoUrl'] as String?,
      afterPhotoUrl: json['afterPhotoUrl'] as String?,
      predictedLayout: json['predictedLayout'] as String?,
      cvConfidence: (json['cvConfidence'] as num?)?.toDouble(),
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : null,
      userId: json['userId'] as String?,
      inspectionStatus: json['inspectionStatus'] as String? ?? 'pending',
      inspectionNotes: json['inspectionNotes'] as String?,
      inspectedBy: json['inspectedBy'] as String?,
      inspectedAt: json['inspectedAt'] != null
          ? DateTime.tryParse(json['inspectedAt'] as String)
          : null,
      evidenceRevision: json['evidenceRevision'] as String?,
    );
  }

  /// Parses one booking from the API wire payload with strict contract checks.
  ///
  /// Unlike [Booking.fromJson] (which is lenient so a persisted cache still
  /// loads), the wire parser rejects an unknown status, an unknown inspection
  /// status, a missing identity or date and a malformed enum, because the API
  /// returns the same mapped object on read and mutation. Every nullable field
  /// — photos, rejection reason, predicted layout, CV confidence, reviewer,
  /// timestamp and evidence revision — is preserved as-is, and a missing
  /// evidence revision is kept null (unverified), never invented.
  factory Booking.parseWire(dynamic body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('Expected booking object');
    }
    final id = body['id'];
    final roomId = body['roomId'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('Booking id is invalid');
    }
    if (roomId is! String || roomId.isEmpty) {
      throw const FormatException('Booking roomId is invalid');
    }
    final dateValue = body['date'];
    if (dateValue is! String) {
      throw const FormatException('Booking date is invalid');
    }
    final date = DateTime.tryParse(dateValue);
    if (date == null) {
      throw const FormatException('Booking date is malformed');
    }
    final status = BookingStatus.tryParseWire(body['status'] as String?);
    if (status == null) {
      throw const FormatException('Booking status is unknown');
    }
    final inspection = body['inspectionStatus'] as String? ?? 'pending';
    if (!kInspectionStatuses.contains(inspection)) {
      throw const FormatException('Booking inspectionStatus is unknown');
    }
    final startTime = body['startTime'];
    final endTime = body['endTime'];
    if (startTime is! String || endTime is! String) {
      throw const FormatException('Booking time range is invalid');
    }

    String? optionalString(String key) {
      final value = body[key];
      if (value == null) return null;
      if (value is! String) throw FormatException('Booking $key is invalid');
      return value;
    }

    final createdAtRaw = body['createdAt'];
    DateTime? createdAt;
    if (createdAtRaw != null) {
      if (createdAtRaw is! String) {
        throw const FormatException('Booking createdAt is invalid');
      }
      createdAt = DateTime.tryParse(createdAtRaw);
      if (createdAt == null) {
        throw const FormatException('Booking createdAt is malformed');
      }
    }
    final inspectedAtRaw = body['inspectedAt'];
    DateTime? inspectedAt;
    if (inspectedAtRaw != null) {
      if (inspectedAtRaw is! String) {
        throw const FormatException('Booking inspectedAt is invalid');
      }
      inspectedAt = DateTime.tryParse(inspectedAtRaw);
      if (inspectedAt == null) {
        throw const FormatException('Booking inspectedAt is malformed');
      }
    }
    final confidence = body['cvConfidence'];
    if (confidence != null && confidence is! num) {
      throw const FormatException('Booking cvConfidence is invalid');
    }
    final revision = optionalString('evidenceRevision');
    if (revision != null && revision.trim().isEmpty) {
      throw const FormatException('Booking evidenceRevision must not be blank');
    }

    return Booking(
      id: id,
      roomId: roomId,
      roomName: body['roomName'] as String? ?? '',
      building: body['building'] as String? ?? '',
      userName: body['userName'] as String? ?? '',
      userNim: body['userNim'] as String? ?? '',
      date: date,
      startTime: startTime,
      endTime: endTime,
      purpose: body['purpose'] as String? ?? '',
      status: status,
      rejectionReason: optionalString('rejectionReason'),
      beforePhotoUrl: optionalString('beforePhotoUrl'),
      afterPhotoUrl: optionalString('afterPhotoUrl'),
      predictedLayout: optionalString('predictedLayout'),
      cvConfidence: (confidence as num?)?.toDouble(),
      createdAt: createdAt,
      userId: optionalString('userId'),
      inspectionStatus: inspection,
      inspectionNotes: optionalString('inspectionNotes'),
      inspectedBy: optionalString('inspectedBy'),
      inspectedAt: inspectedAt,
      evidenceRevision: revision,
    );
  }
}
