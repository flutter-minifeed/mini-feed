import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/models/author.dart';
import 'package:minifeed/service/auth/firebase_auth_service.dart';
import 'package:minifeed/widgets/offline_banner.dart';

/// USB 기기 검사가 함께 쓰는 로컬 데모 에뮬레이터 접속과 화면 대기.
/// 에뮬레이터 실행과 `adb reverse` 설정은 README의 #13 절차를 따른다.
const emulatorProject = 'demo-minifeed-repositories';

// 읽기만 허용해 좋아요·댓글 트랜잭션의 쓰기를 서버가 거부하게 한다.
const _denyWrites = '''
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /{document=**} {
      allow read: if request.auth != null;
    }
  }
}
''';

Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 100),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 30),
);

// 실기기 테스트는 실제 시간이 흐른다. 앱의 재확인 간격 안에 화면이 바뀔 때까지 기다린다.
// 재연결 스낵바는 몇 초 뒤 사라지므로 고정 시간 대신 나타난 직후에 확인한다.
Future<void> waitFor(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(
    offlineRetryInterval + const Duration(seconds: 15),
  );
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await tester.pump();
  }
  // 나타나는 애니메이션이 끝난 화면을 찍는다.
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await tester.pump();
}

typedef EmulatorClient = ({
  FirebaseAuth auth,
  FirebaseFirestore firestore,
  Author author,
});

// [persistent]면 실제 앱처럼 기기 저장소 캐시를 켜고, 이전 실행의 캐시는 지운다.
Future<EmulatorClient> openEmulatorClient(
  String name, {
  bool persistent = false,
}) async {
  final app = await Firebase.initializeApp(
    name: name,
    options: FirebaseOptions(
      // 로컬 에뮬레이터 전용 가짜 키. 실제 설정값을 사용하지 않는다.
      apiKey: 'AIzaSy'.padRight(39, 'A'),
      appId: '1:123456789012:android:1234567890123456',
      messagingSenderId: '123456789012',
      projectId: emulatorProject,
    ),
  );
  final auth = FirebaseAuth.instanceFor(app: app);
  await auth.useAuthEmulator('127.0.0.1', 9099, automaticHostMapping: false);
  await auth.signOut();
  final firestore = FirebaseFirestore.instanceFor(app: app);
  firestore.settings = Settings(persistenceEnabled: persistent);
  firestore.useFirestoreEmulator(
    '127.0.0.1',
    8080,
    automaticHostMapping: false,
  );
  // Android는 첫 네이티브 호출 때의 설정으로 인스턴스를 만들므로 에뮬레이터 주소를 먼저 넣는다.
  if (persistent) await firestore.clearPersistence();
  final profile = await FirebaseAuthService(
    auth: auth,
    firestore: firestore,
    initialize: () async {},
  ).signIn();
  return (auth: auth, firestore: firestore, author: profile.author);
}

// 이미 보이면 스크롤하지 않는다. 다른 글이 화면 밖으로 밀려나지 않게 한다.
Future<void> showOnScreen(WidgetTester tester, String key) async {
  await Scrollable.ensureVisible(
    tester.element(find.byKey(ValueKey(key), skipOffstage: false)),
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
  );
  await settle(tester);
}

String emulatorDocumentPath(String path) =>
    '/v1/projects/$emulatorProject/databases/(default)/documents/$path';

// 화면과 대조할 서버 기록. 문서가 없으면 null이다.
Future<Map<String, Object?>?> emulatorDocument(String path) =>
    emulatorRequest('GET', emulatorDocumentPath(path));

// owner 토큰은 에뮬레이터에서만 규칙을 건너뛴다.
Future<Map<String, Object?>?> emulatorRequest(
  String method,
  String path, [
  Object? body,
]) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:8080$path'),
    );
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer owner');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (method == 'GET' && response.statusCode == HttpStatus.notFound) {
      return null;
    }
    if (response.statusCode >= 300) {
      throw StateError('$method $path -> ${response.statusCode} $text');
    }
    return text.isEmpty ? const {} : jsonDecode(text) as Map<String, Object?>;
  } finally {
    client.close();
  }
}

// 바꾼 규칙은 에뮬레이터를 다시 켜면 firestore.rules로 돌아온다.
Future<void> denyEmulatorWrites() async {
  await emulatorRequest(
    'PUT',
    '/emulator/v1/projects/$emulatorProject:securityRules',
    {
      'rules': {
        'files': [
          {'content': _denyWrites},
        ],
      },
    },
  );
}
