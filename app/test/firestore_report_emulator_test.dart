@TestOn('browser')
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/report/firestore_report_repository.dart';

import 'helpers/firestore_emulator.dart';

const _post = 'fixture-45';

void main() {
  registerFirestoreEmulatorPlugins();

  test('인증된 앱에서 최초 신고와 사유를 바꾼 재신고를 저장한다', () async {
    // given
    final client = await openFirestoreEmulatorClient('issue22-reporter');
    final reporter = await signInToFirestoreEmulator(
      client.auth,
      client.firestore,
    );
    final reports = FirestoreReportRepository(
      firestore: client.firestore,
      auth: client.auth,
    );
    // when
    await reports.submitReport(
      _post,
      reason: ReportReason.other,
      detail: '합성 확인 문구',
    );
    await reports.submitReport(_post, reason: ReportReason.abuse);
    // then
    await expectLater(
      client.firestore
          .doc('posts/$_post/reports/${reporter.id}')
          .get(const GetOptions(source: Source.server)),
      throwsA(
        isA<FirebaseException>().having(
          (error) => error.code,
          'code',
          'permission-denied',
        ),
      ),
    );
  });
}
