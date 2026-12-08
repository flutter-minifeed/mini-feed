import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../models/report_reason.dart';
import 'report_repository.dart';

class FirestoreReportRepository implements ReportRepository {
  FirestoreReportRepository({required this._firestore, required this._auth});

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  @override
  Future<void> submitReport(
    String postId, {
    required ReportReason reason,
    String? detail,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('신고하려면 로그인해야 합니다.');

    final post = _firestore.collection('posts').doc(postId);
    try {
      await post.collection('reports').doc(user.uid).set({
        'reason': reason.code,
        'detail': detail,
      });
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied' &&
          !(await post.get(const GetOptions(source: Source.server))).exists) {
        throw const ReportPostDeletedException();
      }
      rethrow;
    }
  }
}
