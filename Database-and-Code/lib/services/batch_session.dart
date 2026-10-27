/// Holds the batch selected on the Dashboard for the current
/// login session.
///
/// All modules should read [BatchSession.selectedBatch] instead of
/// asking the teacher to select a batch again.
///
/// Empty string means "all batches" (used by Admin).
class BatchSession {
  static String selectedBatch = '';

  static void setBatch(String value) {
    selectedBatch = value.trim();
  }

  static void clear() {
    selectedBatch = '';
  }
}
