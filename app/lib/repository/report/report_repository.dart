import '../../models/report_reason.dart';

abstract interface class ReportRepository {
  /// Creates or replaces this user's report for the post after the server accepts the write.
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  });
}
