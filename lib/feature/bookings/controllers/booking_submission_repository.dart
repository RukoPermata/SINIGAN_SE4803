import '../../../data/services/submission_store.dart';
import '../data/models/booking.dart';

/// The durable booking submission the form and history views retry.
///
/// A retry is always explicit and always re-sends the *stored* input with the
/// *same* opaque key: nothing is submitted in the background, and a lost reply
/// is never inferred from an empty history.
abstract interface class BookingSubmissionRepository {
  /// The unresolved attempt for the signed-in identity on this API host.
  PendingSubmission? get pendingSubmission;

  /// Reads the durable attempt for the signed-in identity (app restart).
  Future<PendingSubmission?> loadPendingSubmission();

  /// Persists an attempt before the POST: a new intentional submission gets a
  /// fresh key, while re-submitting the identical draft reuses the pending key.
  Future<PendingSubmission> beginSubmission(SubmissionInput input);

  /// Sends [attempt] with its original key and exact stored input.
  ///
  /// Clears the stored attempt once it is resolved: on confirmation, or after
  /// a definite refusal that committed nothing under that key.
  Future<Booking> sendSubmission(PendingSubmission attempt);

  /// Clears the stored attempt when the user abandons an unresolved draft.
  Future<void> discardSubmission();
}
