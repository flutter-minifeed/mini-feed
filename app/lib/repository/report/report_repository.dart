import '../../models/report_reason.dart';

/// The server confirmed that the post being reported no longer exists.
class ReportPostDeletedException implements Exception {
  const ReportPostDeletedException();
}

abstract interface class ReportRepository {
  /// Creates or replaces this user's report for the post after the server accepts the write.
  /// Throws [ReportPostDeletedException] if the post is confirmed missing.
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  });
}
