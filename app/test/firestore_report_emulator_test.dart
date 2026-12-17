@TestOn('browser')
library;

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/report_reason.dart';
import 'package:minifeed/repository/post/firestore_post_repository.dart';
import 'package:minifeed/repository/report/firestore_report_repository.dart';
import 'package:minifeed/repository/report/report_repository.dart';
import 'package:minifeed/viewmodels/report_view_model.dart';

import 'helpers/firestore_emulator.dart';

const _post = 'fixture-45';
const _reportsPath = 'posts/$_post/reports';

void main() {
  registerFirestoreEmulatorPlugins();

  test('다른 사용자가 삭제한 글에 대한 신고는 삭제된 글로 처리한다', () async {
    // given
    // 열린 연결이 다음 테스트의 재접속을 막지 않도록 생성 직후 정리를 등록한다.
    final writer = await openFirestoreEmulatorClient('issue101-writer');
    addTearDown(writer.firestore.terminate);
    final author = await signInToFirestoreEmulator(
      writer.auth,
      writer.firestore,
    );
    final posts = FirestorePostRepository(
      firestore: writer.firestore,
      currentUser: author,
    );
    final post = await posts.addPost('삭제된 글 신고 검증');
    final reader = await openFirestoreEmulatorClient('issue101-reader');
    addTearDown(reader.firestore.terminate);
    await signInToFirestoreEmulator(reader.auth, reader.firestore);
    final reports = FirestoreReportRepository(
      firestore: reader.firestore,
      auth: reader.auth,
    );
    expect(await posts.deletePost(post.id), isTrue);

    // when and then
    await expectLater(
      reports.submitReport(post.id, reason: ReportReason.spam),
      throwsA(isA<ReportPostDeletedException>()),
    );
    expect(
      await readFirestoreEmulatorCollection('posts/${post.id}/reports'),
      isEmpty,
    );
  });

  test('존재하는 본인 글의 신고 거부는 삭제된 글로 처리하지 않는다', () async {
    // given
    final client = await openFirestoreEmulatorClient('issue101-own-post');
    addTearDown(client.firestore.terminate);
    final author = await signInToFirestoreEmulator(
      client.auth,
      client.firestore,
    );
    final posts = FirestorePostRepository(
      firestore: client.firestore,
      currentUser: author,
    );
    final post = await posts.addPost('본인 글 신고 거부 검증');
    final reports = FirestoreReportRepository(
      firestore: client.firestore,
      auth: client.auth,
    );

    // when and then
    await expectLater(
      reports.submitReport(post.id, reason: ReportReason.spam),
      throwsA(
        isA<FirebaseException>().having(
          (error) => error.code,
          'code',
          'permission-denied',
        ),
      ),
    );
  });

  test('최초 신고를 저장하고 재신고로 같은 문서 한 건을 갱신한다', () async {
    // given
    final client = await openFirestoreEmulatorClient('issue22-reporter');
    addTearDown(client.firestore.terminate);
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

  test('연결이 돌아오면 재시도 없이 저장된 신고의 늦은 성공을 반영한다', () async {
    // given
    const post = 'fixture-44';
    const reportsPath = 'posts/$post/reports';
    final client = await openFirestoreEmulatorClient('issue22-late-reporter');
    addTearDown(client.firestore.terminate);
    final reporter = await signInToFirestoreEmulator(
      client.auth,
      client.firestore,
    );
    final viewModel = ReportViewModel(
      repository: FirestoreReportRepository(
        firestore: client.firestore,
        auth: client.auth,
      ),
      postId: post,
    );
    addTearDown(viewModel.dispose);
    final acknowledged = Completer<void>();
    viewModel.addListener(() {
      if (viewModel.status == ReportStatus.succeeded) acknowledged.complete();
    });
    await client.firestore.disableNetwork();

    // when: 시간 초과 뒤 다시 보내지 않고 연결만 복원한다.
    try {
      expect(
        await viewModel.submit(ReportReason.illegal),
        ReportStatus.timedOut,
      );
      expect(await readFirestoreEmulatorCollection(reportsPath), isEmpty);
    } finally {
      await client.firestore.enableNetwork();
    }

    // then: 대기 중이던 신고 한 건이 저장되고 화면 상태가 성공으로 바뀐다.
    await acknowledged.future.timeout(const Duration(seconds: 8));
    expect(viewModel.status, ReportStatus.succeeded);
    expect(await readFirestoreEmulatorCollection(reportsPath), {
      reporter.id: {
        'reason': {'stringValue': 'illegal'},
        'detail': {'nullValue': null},
      },
    });
  });
}
