@TestOn('browser')
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/report/firestore_report_repository.dart';

import 'helpers/firestore_emulator.dart';

const _post = 'fixture-45';
const _reportsPath = 'posts/$_post/reports';

void main() {
  registerFirestoreEmulatorPlugins();

  test('최초 신고를 저장하고 재신고로 같은 문서 한 건을 갱신한다', () async {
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
    const otherDetail = '합성 확인 문구';

    // when: 기타 사유로 최초 신고한다.
    await reports.submitReport(
      _post,
      reason: ReportReason.other,
      detail: otherDetail,
    );
    // then: 신고자의 문서 한 건에 사유와 기타 입력이 저장된다.
    expect(await readFirestoreEmulatorCollection(_reportsPath), {
      reporter.id: {
        'reason': {'stringValue': 'other'},
        'detail': {'stringValue': otherDetail},
      },
    });

    // when: 같은 글을 다른 사유로 다시 신고한다.
    await reports.submitReport(_post, reason: ReportReason.abuse);
    // then: 같은 문서 한 건에 바뀐 사유만 남고 기타 입력은 비워진다.
    expect(await readFirestoreEmulatorCollection(_reportsPath), {
      reporter.id: {
        'reason': {'stringValue': 'abuse'},
        'detail': {'nullValue': null},
      },
    });

    await expectLater(
      client.firestore
          .doc('$_reportsPath/${reporter.id}')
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
