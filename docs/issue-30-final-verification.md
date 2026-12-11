# #30 전체 기능 회귀·성능 검증

팀 내부 검증 기록 · 2026-12-10 Galaxy S23 Ultra와 Android 15 에뮬레이터 재실행

MP3 기능 검증과 제출 증거는 [#25](https://github.com/flutter-minifeed/mini-feed/issues/25), ZIP 재현과 AI-ANT 업로드는 [#31](https://github.com/flutter-minifeed/mini-feed/issues/31)에서 정리한다. 이 문서는 [#30](https://github.com/flutter-minifeed/mini-feed/issues/30)의 공통 실행본, 기기별 결과, 측정값을 모으는 데 쓴다.

## 최종 검증 실행 순서

디버그 앱에서 한 조작을 추적할 때는 기기 시각과 작업 이름을 함께 본다. 예를 들어 댓글 전송은 `[DEBUG] comment.send start`에서 시작한다. 서버 저장이 확인되면 `[INFO] comment.send result=sent`, 응답이 10초를 넘으면 `[WARNING] comment.send result=timedOut`, 서버 규칙이 쓰기를 거부하면 `[ERROR] comment.send result=failed cause=permissionDenied`가 기대값이다. 시간 초과 뒤 늦게 저장되면 같은 전송에서 WARNING 다음에 INFO가 올 수 있다. 그때는 상세에 추가된 댓글 행, 입력칸의 새 초안, 서버의 댓글 문서 수를 함께 대조한다.

### S23·Android 15에서 같은 검사 실행하기

2026-12-10에 `5036255bece4d16684f91ee0faf89dfdec67930b`의 앱과 통합 테스트를 사용했다. 기기 B는 Galaxy S23 Ultra(Android 16/API 36, 무선 ADB), 가상 기기는 Android 15/API 35(x86_64)다. Flutter 3.47.5, Dart 3.13.4, 앱 1.0.0+1 디버그 빌드다. 기존 설치와 구분하려고 검증 복사본의 Android 패키지 이름을 `com.minifeed.pr117qa`로 지정하고 그 이름에 맞는 로컬 데모 설정을 사용했다.

1. [피드 조회 확인 절차](../CONTRIBUTING.md#13-피드-조회-확인)에 따라 로컬 Auth·Firestore를 실행하고 검사할 기기에 8080·9099 포트를 연결한다. `adb devices -l`에서 S23과 에뮬레이터에 서로 다른 ID가 표시된다.
2. **기기·검사를 바꿀 때마다** 기본 `firestore.rules`를 다시 적용하고 `seed-repository-fixtures.mjs`로 합성 글 45개를 준비한다. 이 스크립트는 로컬 데모의 기존 데이터를 지운다. 쓰기 거부 검사 뒤에는 로컬 Firebase를 종료했다가 다시 시작하면 기본 규칙이 적용된다.
3. 아래 명령은 `app`에서 실행한다. `$device`에 검사할 기기 ID를 넣는다. `$case`에는 결과 표의 검사 이름을 넣는다. `MINIFEED_TEST_ARTIFACTS`에는 화면 캡처가, `drive.log`에는 같은 실행의 앱 로그와 테스트 종료 결과가 저장된다.

```powershell
$case = 'feed_server'
$out = Join-Path $env:TEMP ("minifeed-" + $case + "-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $out | Out-Null
$env:MINIFEED_TEST_ARTIFACTS = $out
flutter drive --no-pub --driver test_driver/feed_integration.dart --target "integration_test/${case}_device_test.dart" -d $device 2>&1 | Tee-Object -FilePath "$out/drive.log"
```

| 검사 이름 | 직접 재현할 순서와 실제 관찰값 | 기기별 증거 |
| --- | --- | --- |
| `feed_server` | 첫 피드 → 다른 익명 세션이 글 1건 게시 → 당겨서 새로고침 → ‘새 글 1개’ 선택 → 본문 선택 → 뒤로 → 마지막 글에서 글쓰기 취소. 두 기기 모두 45개를 20·20·5건으로 읽었고, 새 글을 선택하면 상세에 같은 본문과 ‘댓글 0’이 표시됐다. 종료 시 서버 글 46건. | [S23 새 글 알림](screenshots/issue-30/2026-12-10/s23/feed_server/02_new_posts_chip.png) · [로그](screenshots/issue-30/2026-12-10/s23/feed_server/trace.txt) / [에뮬레이터 새 글 적용](screenshots/issue-30/2026-12-10/avd/feed_server/03_new_posts_applied.png) · [로그](screenshots/issue-30/2026-12-10/avd/feed_server/trace.txt) |
| `offline` | Firestore 연결 끊기 → 당겨서 새로고침 → 다른 세션에서 글 1건 추가 → 재연결. 두 기기 모두 기존 20건과 오프라인 안내를 유지했고 복구 후 ‘새 글 1개’가 떴다. 상세에서는 연결을 끊자 댓글을 읽거나 입력할 수 없었고 복구하자 기존 댓글 2건과 입력칸이 돌아왔다. | [S23 오프라인 상세](screenshots/issue-30/2026-12-10/s23/offline/03_detail_offline.png) · [로그](screenshots/issue-30/2026-12-10/s23/offline/trace.txt) / [에뮬레이터 복구 상세](screenshots/issue-30/2026-12-10/avd/offline/04_detail_reconnected.png) · [로그](screenshots/issue-30/2026-12-10/avd/offline/trace.txt) |
| `comment_failure` | ‘게시글 44’에서 댓글 전송 → 저장 12초 지연 → 새 초안 입력 → 첫 댓글 저장 → 쓰기 거부 규칙에서 다른 댓글 전송. 두 기기에서 시간 초과 안내 때 서버 0건, 늦게 성공한 뒤 1건, 거부 후에도 1건이었다. 새 초안과 거부된 입력이 각각 입력칸에 남았다. | [S23 시간 초과](screenshots/issue-30/2026-12-10/s23/comment_failure/09_send_timeout.png) · [로그](screenshots/issue-30/2026-12-10/s23/comment_failure/trace.txt) / [에뮬레이터 권한 거부](screenshots/issue-30/2026-12-10/avd/comment_failure/08_send_failed.png) · [로그](screenshots/issue-30/2026-12-10/avd/comment_failure/trace.txt) |
| `like_offline` | 상세에서 하트 선택 → 연결 없음 오류로 전송 대기 → 피드 복귀 → 원글 삭제 후 재전송. 두 기기 모두 피드에서 삭제된 카드가 사라졌다. 다른 글에서 서버가 재전송을 거부하자 하트가 빈 상태로 돌아왔고 화면·서버 개수는 0이었다. | [S23 삭제 안내](screenshots/issue-30/2026-12-10/s23/like_offline/03_deleted_restored.png) · [로그](screenshots/issue-30/2026-12-10/s23/like_offline/trace.txt) / [에뮬레이터 거부 후 복구](screenshots/issue-30/2026-12-10/avd/like_offline/05_rejected_restored.png) · [로그](screenshots/issue-30/2026-12-10/avd/like_offline/trace.txt) |
| `post_delete` | 작성자 삭제 취소 → 확정 → 다른 세션이 상세의 원글을 삭제한 후 좋아요·댓글 조작 → 피드 중간 글 삭제. 취소한 글은 다시 조회됐고, 확정하면 서버 조회값은 `null`이었다. 삭제 안내 확인 후 대상 카드가 사라졌다. 두 검사는 화면 상태와 서버를 코드로 대조하며 캡처를 생성하지 않는다. | [S23 로그](screenshots/issue-30/2026-12-10/s23/post_delete/trace.txt) · [에뮬레이터 로그](screenshots/issue-30/2026-12-10/avd/post_delete/trace.txt) |

`post_delete`를 같은 조건에서 재현할 때는 검증 복사본의 `post_delete_device_test.dart`에 있는 데모 프로젝트 ID를 `demo-minifeed-issue21`에서 `demo-minifeed-repositories`로 맞춘다. 이 회차는 기본 규칙과 글 45개에서 시작해 검사 자체가 17건을 만들고 4건을 삭제했다. 종료 직후 두 기기 모두 서버에 글 58건이 남았다.

### 에뮬레이터에서 게시하고 S23에서 반응하기

위 5종 검사는 기기별로 따로 실행했다. 이어서 두 기기의 미니피드 앱을 동시에 열고 서로 다른 익명 계정으로 같은 로컬 Firebase에 접속했다. 아래 시각은 각 기기의 현지 시각이다. 기기 간 시차가 있어 양쪽 로그의 시각 차로 동기화 시간을 계산하지 않았다.

| 순서 | 따라 할 조작 | 화면·로그·서버에서 실제로 확인한 값 |
| --- | --- | --- |
| 1 | 에뮬레이터에서 글쓰기 → `PR117-161126` 입력 → 게시. S23의 피드를 당기고 ‘새 글 1개’를 누른다. | 에뮬레이터에 `post.publish start → succeeded`, S23에 `feed.refresh start → newPosts=1 → feed.newPosts result=shown count=1`. 동일 본문 서버 글 1건. [글쓰기](screenshots/issue-30/2026-12-10/pair/avd-compose-input.png) · [S23 새 글 알림](screenshots/issue-30/2026-12-10/pair/s23-chip.png) |
| 2 | 두 기기에서 같은 상세를 열고, 빈 하트 아이콘을 양쪽에서 한 번씩 누른다. 피드로 나와 당겨서 갱신하고 다시 상세를 연다. | 두 ADB 탭을 병렬로 보냈다. 각 기기 저장 응답은 S23 `count=1`, 에뮬레이터 `count=2`. 최종 서버 `likeCount=2`, 좋아요 문서 2건. 재진입 후 양쪽 화면 모두 2. 첫 좌표 시도는 카드 중앙을 눌러 전송 로그가 없었고 서버는 0이었다. [S23](screenshots/issue-30/2026-12-10/pair/s23-likes.png) · [에뮬레이터](screenshots/issue-30/2026-12-10/pair/avd-likes.png) |
| 3 | S23에서 `reply-PR117-161126`을 보내고 에뮬레이터에서 상세를 다시 연다. | S23 `comment.send start → sent`. 에뮬레이터에는 ‘댓글 1’과 동일 본문 한 행. 서버 `commentCount=1`, 문서 1건. S23에서는 한글 키보드 위에 입력칸과 전송 버튼이 보였다. 이번 본문 입력은 ADB 영문 입력이다. [전송 직전](screenshots/issue-30/2026-12-10/pair/s23-comment-input.png) · [상대 기기 댓글](screenshots/issue-30/2026-12-10/pair/avd-comment.png) |
| 4 | S23 더보기 → 이 글 신고하기 → 스팸 · 도배 → 신고하기. | 접수 안내 한 번, 서버 신고 문서 1건(`reason=spam`). 로그는 `[DEBUG] report.send start` 한 줄 뒤 **같은 시각의 `[INFO] report.send result=succeeded` 두 줄**이었다. `ReportViewModel._finish`에 결과 출력이 두 번 들어 있다. 문서 수와 별도로 로그 중복을 기록했다. [접수 화면](screenshots/issue-30/2026-12-10/pair/s23-report.png) |

[에뮬레이터 앱 로그](screenshots/issue-30/2026-12-10/pair/avd-trace.txt) · [S23 앱 로그](screenshots/issue-30/2026-12-10/pair/s23-trace.txt) · [각 조작 직후 Firestore REST 조회](screenshots/issue-30/2026-12-10/pair/server.json)

두 기기에서 Wi-Fi 사용, 비행기 모드 꺼짐, 검증 패키지의 `INTERNET`·`ACCESS_NETWORK_STATE` 권한 허용을 확인했다. 기기 간 조작은 무선 ADB와 에뮬레이터의 ADB로 보냈다.

### 이전 회차의 환경과 기록

| 실행 환경 | 확보한 기록 |
| --- | --- |
| Android 15 에뮬레이터 · `f65787d` 기반 디버그 앱 · 로컬 Firebase | 온라인 기능, Firestore 연결 끊기와 복구. 당시 앱 로그는 날짜 접두사를 추가하기 전 형식이다. [앱 출력](screenshots/issue-30/issue30-app-logger-output.txt) · [서버 검사](screenshots/issue-30/issue30-firestore-output.txt) |
| Galaxy S25 Ultra · Android 17 · `90f2e73` · 로컬 Firebase | 기능별 정상·실패 조작과 T53·T55 측정. 최초 로그인 실패 시험은 ADB 터널을 끊었다가 복구했다. 인터넷 권한을 뺀 APK는 AI 단독 시험에 사용했다. [기기 D 기록](issue-30-device-d-verification.md) |
| Galaxy S23 Ultra · Android 16 · `2b5aa96` 기반 검증 APK · 로컬 Firebase | 무선 ADB로 실기기를 조작했다. 검증용 진입점으로 두 익명 세션의 요청 순서와 추가 조회 거부를 제어했다. 병합 후 재실행한 조건은 T22 추가 조회 거부·재진입과 T32 댓글·신고 응답 대기 중 삭제다. [최종 회차 로그](screenshots/issue-30/s23-comment-regression.txt) |

다음 절차에서 A는 글을 쓰는 로컬 Android 에뮬레이터, B는 글을 읽는 로컬 Android 에뮬레이터다. 두 기기는 같은 로컬 Firebase에서 서로 다른 익명 계정을 사용한다.

### 1. 기기·계정·로그 준비

1. `git rev-parse HEAD`, `flutter --version`, `flutter devices`로 커밋과 기기를 기록한다. 기기별 Android 버전, 앱 버전, 디버그 빌드 여부, USB·무선 ADB, 검사용으로 지연하거나 거부한 요청을 적는다.
2. A는 글 작성자, B는 다른 익명 사용자로 로그인한다. 같은 Firebase 프로젝트에서 회차마다 구분할 수 있는 글을 만든다. 피드 카드에 표시된 시작 개수를 확인한다.
3. 조작 전에 아래 ‘앱 코드 로그로 연결 상태 확인’의 명령으로 앱 로그 저장을 시작한다. 로컬 시험은 Firebase CLI에서 Auth·Firestore가 준비됐는지 확인하고 CLI 출력과 `firestore-debug.log`를 보관한다.
4. 에뮬레이터의 네트워크를 끄는 시험은 ADB로 연결한다. Android 설정에서 비행기 모드, Wi-Fi, 모바일 데이터 상태를 차단 전·중·후에 적는다. `adb -s DEVICE_ID shell dumpsys package PACKAGE_NAME`에서 실제 검증 앱의 `INTERNET`, `ACCESS_NETWORK_STATE` 권한을 확인한다.

### 2. 온라인 기능 확인

1. A에서 글쓰기를 열고 한글 본문을 게시한다. B에서 피드를 당겨 새로고침하고 새 글 알림을 누른다. 피드 상단과 상세에 같은 본문이 보이는지, 앱 로그에 `source=server`가 찍혔는지 확인한다.
2. B에서 좋아요를 켰다가 끈다. 각 조작 후 하트와 개수, A가 새로고침한 피드·상세의 개수를 확인한다. B에서 댓글을 한 건 보내고 입력칸이 비는지, 카드·목록 제목·댓글 행에 반영됐는지 확인한다.
3. B에서 A의 글을 신고한다. 선택한 사유가 유지되는지, 접수 안내의 ‘확인’을 누르면 원래 화면으로 돌아오는지 확인한다. A는 별도 시험 글에서 삭제 취소와 확정을 차례로 눌러 B에서 피드를 새로고침해 글이 사라졌는지 확인한다. 입력 경계와 실패 조건은 아래 T01~T34 표를 따른다.

### 3. 온라인에서 오프라인으로 전환

읽기 에뮬레이터에서는 비행기 모드를 켜고 Wi-Fi를 꺼도 ADB의 8080 포트 연결을 유지하면 새로고침 결과가 `source=server`였다. 서버 접근까지 끊는 회차에서는 검증 앱을 닫고 `adb -s emulator-5556 reverse --remove tcp:8080`을 실행한 뒤 같은 설치를 다시 열었다. 피드에 캐시가 표시됐고, 8080을 다시 연결하고 단말 설정을 복구하자 서버 조회로 돌아왔다. [단말 설정과 앱 로그](screenshots/issue-30/2026-12-10/local/radio-state.txt) · [서버 연결 차단·복구 로그](screenshots/issue-30/2026-12-10/local/tunnel-trace.txt) · [캐시 화면](screenshots/issue-30/2026-12-10/local/tunnel-off.png) · [복구 화면](screenshots/issue-30/2026-12-10/local/tunnel-on.png)

1. B에서 대상 글의 피드와 상세를 한 번 열어 캐시를 채운다. 로컬 재현에서는 B의 Firestore SDK에만 `disableNetwork()`를 호출하고 A는 연결해 둔다. 단말 망 차단 회차에서는 B에서 비행기 모드를 켜고 Wi-Fi가 꺼졌는지 확인한다. 두 회차의 결과를 따로 기록한다.
2. A에서 새 글을 올리고 `post.publish result=succeeded`를 확인한다. B에서 피드를 당겨 새로고침한다. 기존 목록과 오프라인 안내가 보이고 새 글은 아직 없어야 한다. 앱 로그의 `state=offline`, `source=cache`, `retained=true`와 대조한다.
3. B에서 캐시한 상세를 연다. 기존 본문은 보이고 댓글 조회와 입력은 제한돼야 한다. `detail.post source=cache`와 `comments=unavailable`을 확인한다. 캐시 없이 앱을 처음 실행하는 T04는 별도 회차로 검사한다.

### 4. 오프라인에서 온라인으로 복구

1. 로컬 회차는 B에서 `enableNetwork()`를 호출한다. 단말 회차는 비행기 모드를 끄고 원래 네트워크에 다시 연결한다. 피드에서 `state=recovered`, `source=server`, 새 글 알림을 확인한다. 알림을 눌러 3단계에서 A가 쓴 글이 보이는지 확인한다.
2. 상세에서도 끊기와 복구를 반복한다. 복구 후 댓글 본문과 입력칸이 돌아오고 `comments=available`이 찍혀야 한다. 실패했던 댓글을 재시도해 입력칸이 비고 같은 댓글이 한 행만 표시되는지 본다.

### 5. 동시 요청의 순서와 화면 확인

1. **T22 추가 조회 거부.** B가 댓글 한 건을 읽은 직후 A가 두 번째 댓글을 저장한다. B의 추가 목록 조회만 거부한다. B의 카드·제목·목록에는 읽어 온 댓글 한 건이 보여야 한다. 조회 거부를 해제하고 상세를 다시 열어 화면도 두 건이 되는지 본다.
2. **T32 댓글·신고 대기 중 삭제.** B에서 댓글을 보내고 응답을 기다리는 동안 더보기에서 신고 창을 열어 사유를 골라 전송한다. 두 요청이 대기할 때 A가 글을 삭제한다. 앱 로그에서 두 응답의 순서를 확인한다. B에 삭제 안내가 한 번 뜨고 확인 후 피드에서 카드가 사라지는지 본다.
3. **T19 동시 좋아요.** 좋아요가 없는 별도 글에서 A와 B가 한 번씩 누른다. 두 요청 뒤 양쪽 기기를 새로고침해 피드와 상세에 좋아요 2개가 표시되는지 확인한다. 한 계정의 연타는 별도 회차에서 마지막 선택과 서버 상태를 대조한다.

## 공통 검사 조건

- 로컬 예비 검사는 `f65787d74b701997bc7806f661d5fd2336dadfdb`, 기기 D 검사는 `main`의 `90f2e738d22736d8010515bc2faa9c24dba89a56`을 기준으로 했다. 앱 버전은 `1.0.0+1`이다. 팀 공통 검사 커밋은 #25 결과 반영 후 확정한다.
- 기기 D는 Galaxy S25 Ultra 한 대에서 무선 ADB, 로컬 Firebase Auth·Firestore, 합성 데이터로 확인했다. 다른 익명 세션을 함께 사용한 결과도 이 환경의 검증 기록이다.
- [README의 실행 절차](../README.md#실행-절차)에 따라 같은 앱 소스를 빌드해 두 Android 에뮬레이터에서 실행한다. 각 기기에 로컬 Auth·Firestore를 연결하고 서로 다른 익명 계정으로 로그인한다.
- 날짜·기기 모델·Android/API·앱 버전·전체 커밋·초기 데이터·캐시/네트워크 조건을 증거와 함께 기록한다. 재시작이나 재연결 이후의 결과는 해당 조건을 표시한다.
- 합성 테스트 글을 사용한다. 캡처 및 로그를 공유할 때는 실명·연락처·설정값·기기 식별자가 노출되지 않았는지 확인한다.

| 기록 항목 | 값 |
| --- | --- |
| 이번 기기 B·에뮬레이터 실행본 | `5036255` · 1.0.0+1 · Flutter 3.47.5 / Dart 3.13.4. 팀 전체 공통 커밋은 미확정 |
| 초기 데이터 · Firebase 환경 · 네트워크 | 기능별 합성 글 45개 · 로컬 Auth·Firestore · ADB 포트 연결 |
| 검사 일시 · 결과 취합 | 2026-12-10 · sxngwxn |

## 이전 실기기 검증

| 기기 | 담당 | 모델 · Android/API | 설치 및 피드 진입 | 한국어 입력·화면 잘림 | 실패·오프라인 | 증거 |
| --- | --- | --- | --- | --- | --- | --- |
| A | sxngwxn | Galaxy Note10 5G · Android 12 / API 31 | 테스트 앱 피드 진입 확인 · 신규 설치는 미확인 | 한글 입력·화면 잘림 미확인 | 오프라인 피드·상세, 좋아요 복구, 댓글 지연·거부 확인 | [기기 A 실기기 결과](issue-30-device-a-verification.md) |
| B | titanfall7274 | Galaxy S23 Ultra · Android 16 / API 36 | 검증 APK 설치·서버 피드 진입 | 삼성 키보드에서 ㅎ·ㅏ·ㄴ·ㄱ·ㅡ·ㄹ을 눌러 글과 댓글에 ‘한글’을 조합했다. 키보드 위에 입력칸과 전송 버튼이 보였다. 댓글 전송 후 입력칸이 비고 화면과 서버에 ‘한글’ 댓글이 1건 남았다. | Firestore 연결 차단 시 캐시 유지, 복구 후 댓글 2건·입력칸 확인 | [한글 글쓰기](screenshots/issue-30/2026-12-10/metrics/s23-hangul-compose.png) · [댓글 전송 전](screenshots/issue-30/2026-12-10/metrics/s23-hangul-comment.png) · [전송 후](screenshots/issue-30/2026-12-10/metrics/s23-hangul-saved.png) · [앱 로그·서버 조회](screenshots/issue-30/2026-12-10/metrics/s23-hangul-trace.txt) |
| C | gunzzzang | Galaxy A32 · Android 13 / API 33 | 검증 APK 설치·서버 피드 20건 확인 | 삼성 키보드로 한글 글·댓글 전송. 키보드 위에 입력칸과 버튼 표시 | 연결 차단 후 캐시 20건 유지, 재연결 후 피드 복구 | [화면·로그](https://github.com/flutter-minifeed/mini-feed/pull/117#issuecomment-7586797749) · [자동 검사 5종·기기 간 조작](https://github.com/flutter-minifeed/mini-feed/pull/117#issuecomment-7588764079) |
| D | UTORY4624 | Galaxy S25 Ultra · Android 17 / API 37 | 새 설치·익명 로그인·피드 확인 | 글쓰기·댓글 한글 키보드 위 입력란·버튼 확인 | 오프라인 표시·쓰기 실패·복구 확인 | [기기 D 상세][device-d] |

한국어는 본문·댓글 입력 중 키보드가 올라왔을 때 입력란과 전송 버튼이 보이는지 확인한다. 오프라인에서는 이전에 읽은 글 표시, 쓰기 실패 안내, 재연결과 재시도를 확인한다. 테마 대비는 검사 커밋의 테마 전환 지원 여부를 확인한 뒤 기록한다.

## 성능 측정

[조사 보고서 1.4.5절](https://app.notion.com/p/2e83de21033682cda4fc0195345984a0)의 T53(N1)은 Wi-Fi와 글 50개 조건에서 앱을 완전히 종료했다가 실행해 첫 피드가 표시될 때까지 잰다. 목표는 3초 이내다. 반복은 [팀 결정](https://github.com/flutter-minifeed/mini-feed/issues/2#issuecomment-6606281918)을 적용해 실기기 4대에서 각 5회, 총 20회로 기록한다. 실패 회차도 기록한다.

| 기기 | 1회 | 2회 | 3회 | 4회 | 5회 | 조건 · 판정 · 증거 |
| --- | --- | --- | --- | --- | --- | --- |
| A | — | — | — | — | — | [기기 A 기록](issue-30-device-a-verification.md)에서 T53·T54·T55 미측정 |
| B | 3,265 ms | 3,017 ms | 2,994 ms | 2,977 ms | 2,864 ms | Galaxy S23 Ultra, 로컬 Firebase, 글 50개, 3초 이내 **3/5회**. 1·2회 목표 초과. [CSV](screenshots/issue-30/2026-12-10/metrics/s23-t53.csv) · [기기 로그](screenshots/issue-30/2026-12-10/metrics/s23-t53-trace.txt) |
| C | 11,341 ms | 7,228 ms | 6,949 ms | 6,948 ms | 6,988 ms | Galaxy A32, 로컬 Firebase, 글 50개. 3초 이내 **0/5회**, 목표 미달. [캡처·첫 카드 로그](https://github.com/flutter-minifeed/mini-feed/pull/117#issuecomment-7586797749) |
| D | 2,439 ms | 2,469 ms | 2,392 ms | 2,346 ms | 2,403 ms | 로컬 Firebase, 글 50개, 매회 앱 강제 종료 · 5/5 통과, 평균 2,409.8 ms · [CSV](screenshots/issue-30/device-d/t53.csv) · [시작·첫 카드 로그](screenshots/issue-30/device-d/t53-markers.txt) |

같은 검증 앱과 글 50개로 Android 15 에뮬레이터에서도 5회 측정했다. **21,769 / 21,754 / 32,317 / 65,476 / 12,969 ms**, 3초 이내 0/5회였다. 4회는 수집기의 45초 대기가 끝난 뒤 첫 카드가 표시돼 같은 실행의 기기 로그에서 종료 시각을 회수했다. 에뮬레이터 결과는 실기기 4대 집계와 별도로 기록한다. [CSV](screenshots/issue-30/2026-12-10/metrics/avd-t53.csv) · [기기 로그](screenshots/issue-30/2026-12-10/metrics/avd-t53-trace.txt)

**첫 카드 시간 재현.** 검증 복사본에서 [측정에 사용한 진입점](screenshots/issue-30/2026-12-10/metrics/qa_pair.dart.txt)을 `app/lib/qa_pair.dart`로 저장한다. 기본 Android Firebase 설정의 프로젝트 ID를 로컬 데모 `demo-minifeed-repositories`에 맞추고, 앞 절처럼 8080·9099 포트를 연결한다. `app`에서 `flutter build apk --debug -t lib/qa_pair.dart`로 빌드하고 해당 APK를 설치한다. 이 진입점이 로컬 서버에 연결한 뒤 앱의 `main()`을 호출한다.

<details>
<summary>새 검증 복사본에서 로컬 전용 Android 설정 준비하기</summary>

복사본의 `app/android/app/build.gradle.kts`에서 `applicationId`만 `com.minifeed.pr117qa`로 바꾼다. 아래 내용은 복사본의 `app/android/app/google-services.json`에 넣는다. 값은 로컬 데모 전용이다. 이 설정으로 두 기기에 같은 APK를 설치하면 위 교차 검증도 직접 실행할 수 있다.

```json
{
  "project_info": {
    "project_number": "123456789012",
    "project_id": "demo-minifeed-repositories",
    "storage_bucket": "demo-minifeed-repositories.appspot.com"
  },
  "client": [{
    "client_info": {
      "mobilesdk_app_id": "1:123456789012:android:1234567890123456",
      "android_client_info": { "package_name": "com.minifeed.pr117qa" }
    },
    "api_key": [{ "current_key": "AIzaSyAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA" }]
  }],
  "configuration_version": "1"
}
```

</details>

1. 합성 글 45개에 글 5개를 더해 서버에 50개가 있는지 확인한다. 가장 최근 글 본문은 `QA117-T53-latest`로 지정한다. 같은 설치에서 프로필과 캐시를 유지하고 Wi-Fi를 켠다.
2. 기기마다 아래 명령을 5회 반복한다. `$pkg`는 검증 APK의 패키지명이다. 이번 실행은 `com.minifeed.pr117qa`였다. `QA117_START` 뒤 첫 `QA117_FIRST_CARD_FRAME`까지 기다린 다음 다음 회차를 시작한다.

```powershell
adb -s $device shell am force-stop $pkg
adb -s $device shell "log -t QA117Bench QA117_START && am start -n $pkg/com.minifeed.MainActivity"
adb -s $device logcat -b main -d -v monotonic -v usec -s QA117Bench:I flutter:I | Select-String 'QA117_START|QA117_FIRST_CARD_FRAME'
```

3. 두 줄 앞의 기기 경과 시각 차에 1,000을 곱해 ms로 적는다. 종료 표시는 최신 카드가 들어간 Flutter 프레임이 끝날 때 한 번 출력된다. [S23 첫 카드](screenshots/issue-30/2026-12-10/metrics/s23-t53.png) · [에뮬레이터 첫 카드](screenshots/issue-30/2026-12-10/metrics/avd-t53.png)

이 T53 회차는 데이터 준비 스크립트가 로컬 서버를 초기화한 뒤 기기에 남은 익명 프로필 캐시로 피드에 진입했다. 댓글 쓰기까지 이어서 측정할 때는 서버에 같은 사용자의 프로필이 있어야 한다. S23의 첫 댓글 시도에서 서버 프로필 0건, `permissionDenied`, 입력칸에 남은 초안을 확인했다. [실패 화면](screenshots/issue-30/2026-12-10/metrics/s23-t55-setup-rejected.png) · [실제 출력](screenshots/issue-30/2026-12-10/metrics/t55-setup-log.txt)

| 측정 | 이슈 기준 | 기록할 지점 | 기기 · 실측값 · 판정 · 증거 |
| --- | --- | --- | --- |
| T54 에뮬레이터 → 에뮬레이터 | 10회 중 9회 이상 5초 이내 | A 게시 후 B가 새로고침한 순간부터 글 표시까지 | Android 15 에뮬레이터 두 대에서 9/10회 본문 표시 프레임 확인. 5번째 시도는 새 글 알림 터치 뒤 앱이 응답하지 않아 표시 시간을 얻지 못했다. [응답 없음 화면](screenshots/issue-30/2026-12-10/local/t54-reader-05-anr.png) · [Android 로그](screenshots/issue-30/2026-12-10/local/t54-recovery.txt). 5초 이내 **0/10회**, 기준(9/10회) **미달**. 프레임을 확인한 9회의 최소 12.330초, 중앙값 18.738초, 최대 36.934초. [회차별 CSV](screenshots/issue-30/2026-12-10/local/t54.csv) · [앱·프레임 로그](screenshots/issue-30/2026-12-10/local/t54.txt) |
| T54 에뮬레이터 → S23 Ultra | 10회 중 9회 이상 5초 이내 | Android 15에서 게시 → Android 16 실기기에서 당기기 → 새 글 알림 → 해당 본문 첫 표시 프레임 | 10회 모두 표시. 5초 이내 **10/10회**, 목표(9/10회) **충족**. 최소 1.394초, 중앙값 1.497초, 최대 1.806초. [회차별 CSV](screenshots/issue-30/2026-12-10/s23-t54/t54.csv) · [실행 로그](screenshots/issue-30/2026-12-10/s23-t54/t54.txt) · [S23 1회](screenshots/issue-30/2026-12-10/s23-t54/s23-01.png) · [S23 10회](screenshots/issue-30/2026-12-10/s23-t54/s23-10.png) |
| T54 Galaxy A32 | 10회 중 9회 이상 5초 이내 | 로컬 서버에 스크립트로 글 등록 → A32에서 당기기 → 알림 선택 → 본문 표시 | 자동 측정 1.932~2.027초, **10/10회**. 에뮬레이터에서 게시한 수동 회차는 3/10회이며, 7회에서 당기기 또는 알림 선택이 누락되거나 늦었다. [회차별 결과](https://github.com/flutter-minifeed/mini-feed/pull/117#issuecomment-7588764079) |
| T55 좋아요·댓글 반응 | 각각 10회, 화면 반영 20회 모두 1초 이내 | 버튼 조작부터 화면 반영까지. 서버 응답은 별도로 기록 | B 화면 반영 **20/20 통과** · 좋아요 39.532~56.740 ms, 댓글 193.269~431.964 ms · [S23 CSV](screenshots/issue-30/2026-12-10/metrics/s23-t55.csv) · [로그](screenshots/issue-30/2026-12-10/metrics/s23-t55-trace.txt). D 화면 반영 20/20 통과 · 좋아요 52.923~121.190 ms, 댓글 240.467~354.837 ms · [S25 CSV](screenshots/issue-30/device-d/t55.csv) |
| T55 Galaxy A32 | 좋아요·댓글 각 10회, 모두 1초 이내 | 손을 뗀 시점부터 화면 반영까지 | 좋아요 148.17~229.59 ms, 댓글 513.02~856.51 ms. **20/20 통과**. [회차별 결과](https://github.com/flutter-minifeed/mini-feed/pull/117#issuecomment-7588764079) |

에뮬레이터 두 대의 수치는 한 PC에서 Android 디버그 에뮬레이터 두 대와 로컬 Firebase를 함께 실행한 결과다. 본문이 표시된 9회에서 읽기 앱의 새로고침 시작→서버 조회 결과 로그는 10.073~29.118초, 새 글 알림 처리→본문 표시 프레임은 0.643~3.779초였다. 앱에서 잰 조회 구간에는 기기와 서버의 대기 시간이 모두 포함된다. 읽기 에뮬레이터를 종료하고 같은 프레임 측정 코드를 S23 Ultra에서 실행한 회차에서는 새로고침 시작→조회 결과 로그가 0.449~0.809초였다. S23은 무선 ADB로 연결했고 두 회차 모두 로컬 Firebase를 사용했다. 읽기 기기와 PC의 에뮬레이터 부하가 함께 달라졌다.

**T54 재현 순서**

1. Android 15(API 35, x86_64) 에뮬레이터 두 대에서 서로 다른 익명 계정으로 피드를 연다. 앱 소스는 `5036255`이고 두 기기 모두 로컬 Firebase를 사용했다. 읽기 기기의 검증 빌드에는 [본문 표시 프레임 측정 코드](screenshots/issue-30/2026-12-10/local/t54-frame.dart)를 `app/lib/qa_feed_refresh.dart`로 복사해 진입점으로 지정한다. Auth 9099와 Firestore 8080 포트를 각각 ADB reverse로 연결한다.
2. 실기기 회차는 작성 에뮬레이터 한 대만 켜고 S23을 읽기 기기로 연결한다. S23에 같은 측정 빌드를 설치하고 피드 첫 페이지를 연다. 작성 기기에서 매회 고유한 `T54-` 본문을 게시한다. `post.publish result=succeeded` 뒤 읽기 기기에 `QA117_PULL_<본문>`을 찍고 곧바로 피드를 아래로 당긴다. 읽기 기기의 `feed.refresh start`, `result=loaded` 줄의 `source=server`와 `newPosts=1`을 확인하고 새 글 알림을 누른다.
3. `feed.newPosts result=shown` 뒤 해당 본문의 `QA117_VISIBLE`이 찍히는지 본다. 읽기 기기의 logcat에서 `-v monotonic -v usec`로 얻은 두 표시 시각의 차를 사용한다. 당기기 직전부터 본문이 보이는 프레임 종료까지로, 스와이프와 알림을 누르는 시간도 포함한다. [1회 읽기 화면](screenshots/issue-30/2026-12-10/local/t54-reader-01.png) · [10회 읽기 화면](screenshots/issue-30/2026-12-10/local/t54-reader-10.png)

T55 댓글은 전송 버튼에서 손을 뗀 순간부터 작성한 댓글 행이 보일 때까지 잰다. 다른 기기에서 상세를 다시 열 때의 댓글 조회는 T22에서 따로 확인한다. 두 수정은 T53~T55의 목표와 반복 횟수를 바꾸지 않았다. 위 D 수치는 수정 전 `90f2e73`에서 측정했으며, 공통 실행본의 실측값은 별도로 기록한다.

**S23의 T55 재현 순서**

1. 위 측정용 APK로 익명 로그인해 로컬 서버 `users`에 해당 프로필이 있는지 확인한다. 글을 1건 준비하고 상세를 연다. 측정 진입점은 본문이 `QA117-speed`로 시작하는 상세에서 하트의 표시 변화를 기록한다.
2. 빈 하트에서 시작해 설정·취소를 번갈아 10회 누른다. 매회 화면의 하트와 개수, 앱의 `like.send result=confirmed`, 서버의 `likeCount`와 하위 좋아요 문서를 대조한 뒤 다음 조작을 한다.
3. 댓글은 서로 다른 글 10개에서 한 번씩 측정한다. 각 글의 상세에서 `QA117-c`로 시작하는 서로 다른 본문을 보내고 같은 본문이 댓글 행에 보이는지 확인한다. 매회 서버 `commentCount=1`과 댓글 문서 1건을 확인한다.
4. 기기 로그에서 마지막 `QA117_UP`은 버튼에서 손을 뗀 시점이다. 같은 조작의 `QA117_LIKE` 또는 `QA117_COMMENT`에 찍힌 `uiUs`를 1,000으로 나누면 첫 화면 반영까지의 ms다. 서버 응답 열은 같은 시작점부터 앱이 저장 응답을 기록한 시점까지다. 이후 REST로 읽은 문서 수는 별도 열에 적었다.

## T01~T34 결과 대조

[테스트 케이스 조사 보고서 1.4절](https://app.notion.com/p/2e83de21033682cda4fc0195345984a0)의 T1~T34를 대조했다. T1~T9는 이슈 표기와 맞춰 T01~T09로 적었다. 이 판본의 T15는 서버 응답 10초 제한이며, 상세 진입·키보드는 T17이다. 원문에 남은 추천 버튼 등 예전 UI는 현재 이슈의 구현 기준과 대조해 판정한다. 아래 표에는 기기 D에서 시작해 S23과 로컬 에뮬레이터에서 추가로 실행한 항목을 반영했다. `부분 확인`에는 이미 확인한 동작과 남은 조건을 함께 적었다. 기기 A의 오프라인·쓰기 실패 결과는 [Note10 5G 검증 기록](issue-30-device-a-verification.md)에 있다.

| 케이스 | 절차·기대값 | 적용 여부 | 실제 결과·판정 | 기기·조건·증거 |
| --- | --- | --- | --- | --- |
| T01 | 최초 실행·익명 인증 — 신규 설치에서 개인정보 입력 없이 익명 프로필로 피드에 진입. | 적용 | **확인** — 새 설치에서 개인정보 입력 없이 익명 프로필 1건을 생성하고 피드에 진입했다. | [기기 D][device-d] |
| T02 | 프로필 유지 — 같은 설치에서 앱을 다시 열어 익명 ID·닉네임·색이 유지되는지 확인. | 적용 | **확인** — 강제 종료 후 재실행해도 익명 ID·닉네임·색이 유지됐다. | [기기 D][device-d] |
| T03 | 재설치와 사용자 구분 — 테스트 앱의 데이터를 지운 뒤 신규 익명 계정이 기존 계정의 글·좋아요와 구분되는지 확인. | 적용 | **확인** — 새 익명 계정이 생성됐고 이전 계정과 글 소유권·좋아요 상태가 분리됐다. | [기기 D][device-d] |
| T04 | 첫 실행 오프라인 — 인증 이력이 없는 상태에서 연결 안내, 재연결 후 로그인과 피드 진입 확인. | 적용 | **확인** — 연결 안내를 표시했고 연결을 복구한 뒤 다시 시도로 프로필과 피드를 표시했다. | [기기 D][device-d] |
| T05 | 피드 첫 조회와 추가 조회 — 글 50개에서 로딩과 최신순 `20 → 20 → 10` 조회 확인. | 적용 | **확인** — 글 50개를 최신순으로 표시했다. Android SDK 조회는 20 → 20 → 10건이었고 마지막 커서가 없었다. | [기기 D][device-d] |
| T06 | 빈 피드 — 글이 0개일 때 앱이 멈추거나 종료되지 않는지 확인. | 적용 | **확인** — 서버 0건에서 빈 피드 안내를 표시했다. | [기기 D][device-d] |
| T07 | 상대 시간 경계 — 시각을 고정하고 분·시간·일 경계와 미래 시각의 표시값 대조. | 적용 | **자동 검사 확인** — 고정 시각 자동 검사에서 분·시간·일 경계와 미래 시각 등 10개를 대조했다. | [기기 D][device-d] |
| T08 | 두 기기 새 글 동기화 — A 게시 후 B가 새로고침해 같은 글이 피드 상단에 표시되는지 확인. | 적용 | 로컬 에뮬레이터 두 대에서 서로 다른 본문 10개를 차례로 게시했다. 읽기 기기에서 피드를 당기고 새 글 알림을 눌러 대상 본문을 확인했다. 5회는 알림이 뜬 뒤 앱이 응답하지 않았다. 에뮬레이터에서 작성하고 S23에서 읽은 회차는 10회 모두 표시됐다. 회차별 시간은 T54 참조. | [10회 로그](screenshots/issue-30/2026-12-10/local/t54.txt) · [기기 D][device-d] |
| T09 | 읽던 위치와 새 글 알림 — 피드 중간에서 갱신할 때 위치를 유지하고, 새 글 알림 선택 후 상단으로 이동하는지 확인. | 적용 | **확인** — 갱신 중 목록 위치가 유지됐다. 알림을 적용하자 새 글이 상단에 표시됐다. | [기기 D][device-d] |
| T10 | 빈 본문 게시 차단 — 본문이 비었거나 공백뿐이면 태그가 있어도 게시할 수 없는지 확인. | 적용 | **확인** — 빈 본문·공백 본문·태그만 있는 글은 게시가 비활성화됐다. | [기기 D][device-d] |
| T11 | 본문 300자 제한 — 한글 299·300·301자 입력과 붙여넣기, 삭제 후 입력 가능 여부 확인. | 적용 | **확인** — 한글 299·300자 입력과 게시 활성화를 확인했다. 301자 입력과 붙여넣기는 300자까지만 들어갔다. | [기기 D][device-d] |
| T12 | 본문 저장 형식 — 양끝 공백 제거, 본문 중간 줄바꿈 보존, 태그 입력과 본문 카운터 분리 확인. | 적용 | **확인** — 앞뒤 공백만 제거하고 본문의 줄바꿈을 유지했다. 태그는 본문 카운터와 분리돼 서버에 저장됐다. | [기기 D][device-d] |
| T13 | 게시 중 중복 방지 — 응답 지연 중 게시 연타·닫기·태그 조작과 최종 저장 건수를 확인. | 적용 | **확인** — 응답 지연 중 연타·닫기·편집이 제한됐고 재시도 후 같은 글 한 건만 저장됐다. | [기기 D][device-d] |
| T14 | 게시 실패 후 복구 — 오프라인 게시 5회에서 본문·태그 보존과 편집·재시도 확인. | 적용 | **확인** — 오프라인 게시 5회 모두 본문·태그가 유지됐다. 연결 복구 후 각 회차 재시도로 글 한 건씩 저장했다. | [기기 D][device-d] |
| T15 | 서버 응답 10초 제한 — 게시·댓글·신고를 각각 지연시켜 실패 안내, 해당 입력 보존과 재시도 확인. | 적용 | **확인** — 게시·댓글·신고에서 지연 안내와 입력 보존을 확인했다. 댓글·신고의 늦은 저장과 게시 재시도 결과를 대조했다. | [기기 D][device-d] |
| T16 | 작성 중 닫기 — 본문만·태그만·둘 다 없는 경우에 계속 쓰기, 바깥 탭, 버리기 동작 확인. | 적용 | 본문만 있거나 태그만 있어도 확인 창을 표시했다. 계속 쓰기는 초안을 유지했고 빈 상태는 바로 닫혔다. Android 15 에뮬레이터에서 `T16-draft` 입력 → 닫기 → 확인 창 바깥을 누르자 작성 화면에 같은 본문 9자가 남았다. 다시 닫기 → 버리기를 누르자 피드로 돌아갔다. | [기기 D][device-d] · [취소 창](screenshots/issue-30/2026-12-10/local/t16-dialog.png) · [바깥 탭 직후](screenshots/issue-30/2026-12-10/local/t16-draft.png) |
| T17 | 상세 진입과 키보드 — 본문과 댓글 아이콘 두 경로로 상세 진입. 댓글 아이콘 경로의 입력 포커스와 키보드 확인. | 적용 | **확인** — 본문을 누르면 상세에 진입했다. 댓글 버튼으로 진입하면 입력창에 포커스가 잡히고 키보드가 열렸다. | [기기 D][device-d] |
| T18 | 좋아요 설정·취소 — A의 좋아요 설정·취소 후 B의 피드·상세 수치가 각각 일치하는지 확인. | 적용 | 작성 에뮬레이터에서 같은 글의 좋아요를 0→1→0으로 바꿨다. 두 번 모두 읽기 기기에서 새로고침한 피드와 다시 연 상세의 개수가 각각 1, 0이었다. | [피드 1개](screenshots/issue-30/2026-12-10/local/t18-feed-1.png) · [상세 0개](screenshots/issue-30/2026-12-10/local/t18-detail-0.png) · [기기 D][device-d] |
| T19 | 좋아요 중복·동시 요청 — 연타 후 마지막 상태 반영, 2명이 동시에 설정하면 2건 증가하는지 확인. | 적용 | 기기 D에서 연타 후 마지막 상태가 저장됐다. S23과 에뮬레이터가 동시에 하트를 누른 뒤 양쪽에서 같은 글 상세의 좋아요 2개를 확인했다. | [S23](screenshots/issue-30/2026-12-10/pair/s23-likes.png) · [에뮬레이터](screenshots/issue-30/2026-12-10/pair/avd-likes.png) · [기기 D][device-d] |
| T20 | 오프라인 좋아요 복구 — 재연결 후 마지막 상태만 저장되고 쓰기 거부 시 하트·개수가 복원되는지 확인. | 적용 | **확인** — 오프라인에서 마지막 하트 선택을 표시했고 서버는 0건을 유지했다. 복구 후 1건만 저장됐다. 글 삭제·쓰기 거부 시 아이콘과 개수가 원복됐다. | [기기 D][device-d] |
| T21 | 댓글 200자 제한 — 빈 값·공백·199·200·201자에서 전송 버튼 활성 상태 비교. | 적용 | **확인** — 빈 값·공백·201자는 전송이 차단됐고 한글 199·200자는 전송할 수 있었다. 200자 댓글 저장 후 입력칸이 비워졌다. | [기기 D][device-d] |
| T22 | 댓글 등록·동기화 — 등록 후 입력창 초기화, 오래된 순서의 목록, 두 기기 댓글 수 일치. 상세를 다시 여는 사이 첫 댓글이 등록되는 조건은 아래 재확인 표 참조. | 적용 | 등록 후 입력 초기화와 두 익명 세션의 목록 순서·개수 일치를 확인했다. S23에서 보낸 댓글은 에뮬레이터 상세에도 한 행으로 표시됐다. [상대 기기 댓글](screenshots/issue-30/2026-12-10/pair/avd-comment.png). 추가 조회 거부·재진입 결과는 아래 표에 있다. | [기기 D][device-d] |
| T23 | 댓글 전송 실패 — 오프라인·쓰기 거부에서 안내 표시, 입력 보존 및 재시도 확인. | 적용 | **확인** — 연결을 끊고 전송했을 때 안내와 초안이 유지됐다. 복구 후 전송하자 댓글 한 건이 저장됐다. 별도 시험에서 쓰기 거부와 10초 지연 후 늦은 저장도 확인했다. | [기기 D][device-d] |
| T24 | 피드·상세 오프라인 — 기존 본문·태그와 오프라인 안내, 댓글 입력 제한 및 재연결 후 조회 확인. | 적용 | **확인** — 캐시한 본문과 태그가 두 화면에 표시됐다. 오프라인 댓글을 제한했고, 재연결 후 댓글 조회·입력과 새 글 알림이 복구됐다. | [기기 D][device-d] · [로컬 앱 로그](screenshots/issue-30/issue30-app-logger-output.txt) |
| T25 | 본인·타인 글 메뉴 — 본인 글에 삭제, 타인 글에 신고가 표시되는지 확인. | 적용 | **확인** — 본인 글은 삭제, 타인 글은 신고 메뉴를 표시했다. | [기기 D][device-d] |
| T26 | 신고 사유 선택 — 사유를 고르기 전에는 전송 불가, 사유 5개는 각각 선택 가능 여부 확인. | 적용 | **확인** — 사유 5개가 표시됐고 선택 전에는 신고 버튼이 비활성화됐다. | [기기 D][device-d] |
| T27 | 신고 기타 입력 경계 — 빈 입력·100자·101자 경계에서 저장되는 내용과 글자 수 확인. | 적용 | **확인** — 기타 0자는 `null`, 100자는 그대로 저장했고, 101자는 입력과 저장 모두 100자로 제한했다. | [기기 D][device-d] |
| T28 | 신고 저장·재신고 — 동일 사용자의 재신고가 한 건을 갱신하는지, 별도 신고 10건이 접수 안내와 일치하는지 확인. | 적용 | **확인** — 같은 글 재신고는 기존 신고 한 건을 갱신했다. 별도 글 10개에는 각각 한 건이 남았다. | [기기 D][device-d] |
| T29 | 신고 실패와 복귀 — 피드와 상세 각각에서 실패 시 사유 보존, 재시도 및 시작 화면 복귀 확인. | 적용 | 로컬 에뮬레이터에서 신고 쓰기를 거부하자 두 화면 모두 `DEBUG → ERROR(permissionDenied)`와 재시도 버튼이 나왔다. 쓰기를 허용하고 사유를 다시 고르지 않고 재시도하자 `DEBUG → INFO(succeeded)`와 접수 안내가 나왔다. ‘확인’ 후 피드에서 시작한 경우 피드로, 상세에서 시작한 경우 같은 글 상세로 돌아갔다. 각 시도에서 결과 로그가 두 줄씩 출력됐다. | [피드 복귀](screenshots/issue-30/2026-12-10/local/t29-feed-returned.png) · [상세 복귀](screenshots/issue-30/2026-12-10/local/t29-detail-returned.png) · [앱 로그](screenshots/issue-30/2026-12-10/local/report-retry.txt) · [기기 D][device-d] |
| T30 | 상호작용 기록 노출 제한 — 공개된 개수와 별도로 타인의 좋아요·신고자 기록이 앱과 읽기 규칙에서 보호되는지 확인. | 적용 | 에뮬레이터 피드 카드에는 작성자·좋아요 수·댓글 수가, 상세에는 댓글 작성자와 본문도 표시됐다. 두 화면에서 좋아요를 누른 사람이나 신고자 목록은 보이지 않았다. [다른 사용자가 하트를 누른 뒤](screenshots/issue-30/2026-12-10/local/t18-detail-1.png)에도 좋아요 수 1개가 표시됐다. 서버 읽기 규칙 시험은 기기 D 기록에 있다. | [피드](screenshots/issue-30/2026-12-10/local/t30-feed.png) · [상세](screenshots/issue-30/2026-12-10/local/t30-detail.png) · [기기 D][device-d] |
| T31 | 본인 글 삭제·취소 — 취소·바깥 탭으로 유지, 삭제 확인 후 피드와 다른 기기의 새로고침 결과 확인. | 적용 | 기기 D에서는 취소와 바깥 탭으로 글이 유지됐다. 작성 에뮬레이터에서 10번째 글의 삭제를 취소해 본문을 확인한 뒤 다시 삭제했다. 읽기 기기에서 새로고침하자 9번째 글이 첫 카드였고 10번째 글은 사라졌다. | [읽기 기기 피드](screenshots/issue-30/2026-12-10/local/t31-feed.png) · [기기 D][device-d] |
| T32 | 삭제된 글에 조작 — A가 삭제한 글에서 B가 좋아요·댓글을 시도하면 안내 후 피드로 복귀. 더보기·신고 창이 열린 동안 댓글 응답을 받는 조건은 아래 재확인 표 참조. | 적용 | 읽기 에뮬레이터에 10번째 글 상세를 열어 둔 채 작성 기기에서 삭제했다. 읽기 기기에서 하트를 누르자 `WARNING like.send result=deleted`와 삭제 안내가 나왔고, 확인 후 피드로 돌아갔다. 댓글·신고가 대기할 때 삭제한 S23 결과는 아래 표에 있다. | [삭제 안내](screenshots/issue-30/2026-12-10/local/t32-deleted.png) · [앱 로그](screenshots/issue-30/2026-12-10/local/t18-t32-log.txt) · [기기 D][device-d] |
| T33 | 인증·소유권 규칙 — 인증 없는 읽기·쓰기, 타인 글 변경·삭제를 서버 규칙에서 확인. 원문 반복 횟수도 기록. | 적용 | **부분 확인** — 서버 규칙에서 미인증 접근·쓰기와 타인 글 변경·삭제를 거부했다. 조사 보고서의 공식 반복 횟수와 대조하는 작업은 남아 있다. | [기기 D][device-d] |
| T34 | 가이드라인 대조 — 금지 콘텐츠와 신고 처리·공개 범위가 실제 앱·서버 정책과 맞는지 대조. | 적용 | **확인** — 금지 콘텐츠, 신고 사유 5개와 기타 100자, 동일 신고 한 건 갱신, 개수 공개와 신고 기록 비공개를 문서와 대조했다. | [기기 D][device-d] |

[device-d]: issue-30-device-d-verification.md#기능-회귀

## 기능별 실기기 재확인

아래는 팀 공통 실행본에서 재확인할 순서다. 기기 D의 별도 실행 결과는 위 표와 상세 기록에 있다.

| 항목 | 확인할 동작 | 결과 · 증거 |
| --- | --- | --- |
| 시작·피드·글쓰기·상세 | 익명 최초 진입, 피드 조회와 상세 이동, 한국어 글 게시·취소, 상대 시간 표시 | 미실행 |
| 두 기기 동기화 | A가 글을 게시한 뒤 B가 새로고침하고 새 글 표시를 확인한다. 좋아요·댓글도 상대 기기의 화면과 서버 결과를 대조한다. | 미실행 |
| 쓰기·실패 복구 | 오프라인과 서버 실패에서 본문·태그·댓글 입력 유지, 재연결 후 재시도와 중복 방지를 확인한다. | 미실행 |
| 삭제·신고 | 삭제된 글에서 좋아요·댓글 조작 후 피드 복귀, 신고 사유 저장과 재신고를 확인한다. | 미실행 |
| 메뉴가 열린 동안 댓글 삭제 응답 (T32) | 댓글 전송 직후 더보기 또는 신고 창을 열고 대상 글을 다른 기기에서 삭제한다. 댓글의 ‘글 없음’ 응답을 받으면 열린 창을 그대로 두고, 창을 닫은 뒤 ‘삭제된 글이에요’가 한 번 뜨는지 확인한다. 확인을 누르면 피드로 돌아가 카드가 사라진다. 신고 전송으로 먼저 삭제 안내를 받았을 때도 안내는 한 번이다. 댓글 저장에 성공한 대조 회차는 메뉴를 닫아도 상세에 머물고 댓글 1건을 표시한다. | [#108 위젯 테스트 4건](https://github.com/flutter-minifeed/mini-feed/pull/108) · 공통 실기기 미실행 |
| 상세 조회 중 첫 댓글 등록 (T22) | 댓글이 없는 글을 본문·댓글 아이콘으로 각각 다시 연다. 목록과 글을 읽는 사이 상대가 첫 댓글을 등록하면 상세 카드의 수, ‘댓글 1’, 실제 댓글 본문 한 건을 함께 확인한다. 등록이 없으면 0건이고 목록은 한 번만 읽는다. 목록을 다시 읽는 동안 두 번째 댓글도 등록되면 카드와 목록은 2건이다. 계속 등록돼도 추가 조회는 한 번으로 끝나며, 추가 조회 실패 시 처음 읽은 본문·목록과 입력칸을 유지한다. | [#110 위젯 테스트 6건](https://github.com/flutter-minifeed/mini-feed/pull/110) · 공통 실기기 미실행 |
| AI 추가 케이스 | 오프라인 추론, 빈 입력·추천 없음, 분석 실패 시 본문 유지, 시간 초과 후 새 분석과 늦은 응답 무시, 추천·직접 태그 게시 후 피드·상세 표시를 확인한다. [기존 #29 검사](issue-29-verification.md) | 미실행 |

두 수정과 앱 로깅을 합친 `8083359`에서 정적 분석과 Flutter 테스트를 실행했다. 위 두 행의 회귀 테스트 10건을 포함해 363개 통과, 1개 건너뜀이다. 조회·응답 순서와 조회 횟수는 위젯 테스트에서 확인했다. 실기기에서 해당 순서를 확인하지 못한 회차는 별도로 기록한다.

### Galaxy S23 Ultra에서 확인한 T22·T32 (12월 10일)

Android 16/API 36 실기기 한 대에서 무선 ADB로 본문·댓글 아이콘·전송·더보기·신고·확인을 눌렀다. 화면 숫자와 본문은 Android 접근성 트리에서 읽었다. Firebase CLI 15.36.0으로 로컬 Auth·Firestore를 실행하고 두 익명 세션을 사용했다. 검증용 앱에서 저장소 호출 사이에 상대 세션의 등록·삭제를 넣어 순서를 고정했다. 등록·삭제·조회는 앱의 Firestore 저장소를 거쳤다.

| 빌드 · 조건 | 화면에서 확인한 결과 | Firestore에서 확인한 결과 |
| --- | --- | --- |
| `3f38526` · T22 본문 / 댓글 아이콘으로 다시 여는 사이 첫 댓글 등록 | 두 경로 모두 상세 카드 1, 제목 ‘댓글 1’, 상대 댓글 한 행. 목록은 각 2회 조회했다. 앱의 상세 조회는 각각 776 ms, 678 ms였다. | 두 글 모두 `commentCount=1`, 댓글 문서 한 건 |
| `3f38526` · T32 댓글 전송 중 더보기 / 신고 창에서 원글 삭제 | 열린 창에서는 안내가 보이지 않았다. 창을 닫자 삭제 안내가 한 번 떴고 확인 후 피드에서 카드가 사라졌다. 전송 시작부터 삭제 응답까지 각각 2,821 ms, 7,417 ms였다. | 두 글 모두 원글 없음, 댓글 문서 0건 |
| `3f38526` · T32 댓글 저장 성공 대조 | 더보기 메뉴를 닫아도 삭제 안내 없이 상세에 머물렀고 ‘댓글 1’과 작성한 본문이 보였다. | 원글 유지, `commentCount=1`, 댓글 문서 한 건 |
| `3f38526` · T22 두 번째 댓글 등록 후 추가 목록 조회만 거부 | **실패.** 카드 2, 제목 ‘댓글 1’, 실제 목록 한 행. 기존 위젯 테스트는 이때 카드 수와 목록을 대조하지 않았다. | `commentCount=2`, 서로 다른 댓글 문서 두 건 |
| 수정 적용 · 같은 거부 조건 → 권한 복구 후 상세 재진입 | 거부 시 카드·제목·목록이 모두 1건(806 ms), 재진입 후 모두 2건(218 ms)이었다. | 두 시점 모두 `commentCount=2`, 댓글 문서 두 건 |
| 수정 적용 · T32 댓글 삭제 응답을 받은 뒤 신고 전송 | 신고 창에서 댓글 삭제 응답을 받고 121 ms 뒤에 신고를 전송했다. 신고 요청부터 삭제 응답까지는 192 ms였다. 안내가 한 번 떴고 확인 후 피드에서 카드가 사라졌다. | 원글 없음, 댓글·신고 문서 각각 0건 |
| 수정 적용 · T32 댓글·신고가 모두 응답 대기 중일 때 원글 삭제 | 신고 전송 후 상대 세션이 원글을 삭제했다. 신고 시작 302 ms 뒤 댓글 삭제 응답, 그로부터 163 ms 뒤 신고 삭제 응답이 왔다. 삭제 안내 한 번을 확인한 뒤 피드로 돌아왔고 카드가 사라졌다. | 원글 없음, 댓글·신고 문서 각각 0건 |
| 수정 적용 · T22 상대 댓글 등록 없음 / 재조회 직전 두 번째 등록 / 매번 목록을 읽은 직후 등록 | 카드·제목·목록이 각각 0·2·1건으로 일치했다. 목록 조회 횟수는 각각 1·2·2회였다. 마지막 조건에서는 두 번째 댓글이 마지막 조회 직후에 저장됐다. | 각각 `commentCount`와 댓글 문서 수가 0·2·2건 |
| `2b5aa96` · T22 추가 조회 거부 후 재진입 | 거부 시 카드·제목은 1건, 실제 댓글은 한 행이었다. 정상 재진입 후 카드·제목 모두 2건이었다. 상세 조회는 각각 1,247 ms, 237 ms였다. | 두 시점 모두 댓글 수 필드 2, 댓글 문서 두 건 |
| `2b5aa96` · T32 댓글·신고가 대기할 때 원글 삭제 | 신고 시작 262 ms 뒤 댓글 삭제 응답, 다시 134 ms 뒤 신고 삭제 응답이 왔다. 안내 한 번을 확인한 뒤 피드로 돌아왔고 카드가 사라졌다. | 원글 없음, 댓글·신고 각각 0건 |

수정 적용 회차는 `3f38526`의 로거와 [#114의 댓글 표시 수정](https://github.com/flutter-minifeed/mini-feed/pull/114)을 함께 넣은 검증 빌드다. 병합 뒤 `a73dd87`과 비교해 검증용 진입점 외 앱 Dart 소스가 같음을 확인했다. [#113](https://github.com/flutter-minifeed/mini-feed/issues/113)에 재현 조건을 기록했다. 시각은 기기 현지 시각이며, 위 시간은 앱 로그에 찍힌 조회·응답 구간이다. 응답 순서를 제어한 시험이므로 T55의 평상시 버튼 조작→화면 반영 측정에서는 제외했다. [기기 로그·Firestore 조회 발췌](screenshots/issue-30/s23-comment-regression.txt)

## 팀원 결과 기록 양식

```text
담당 / 기기 모델 / Android·API:
검사 날짜 / 커밋 / 앱 버전:
초기 데이터·캐시 / 네트워크 / 연결 방식:
케이스 ID / 기대값 / 실제값 / 통과·실패·미실행:
N1 1~5회(초) / 시작·종료 기준:
새 글 동기화(초) / 상호작용(초) / 시작·종료 기준:
설치·한글·잘림·오프라인 결과:
로그·캡처 링크 / 실패 조건 또는 재검사 필요한 항목:
```

## 예비 자동 검사

- 2026-12-07, 기준 후보 `f65787d`에서 `flutter pub get --enforce-lockfile`과 `flutter analyze --no-pub`를 실행했다. 정적 분석에서 문제를 찾지 못했다.
- `flutter test --no-pub --reporter expanded`는 349개가 통과했고 1개를 건너뛰었다.
- `tests/firestore`에서 로컬 Firestore 에뮬레이터로 `npm test`를 실행했다. 172개 통과, 실패·건너뜀 0개.
- 기기 D의 기준 `90f2e73`에서는 정적 분석 문제 0건, Flutter 352개 통과·1개 건너뜀, Firestore 규칙 182개 통과다. Chrome 저장소 검사는 40개 통과·1개 실패였다. 재연결 뒤 신고 응답이 8초 안에 확인되지 않았고 S25에서는 접수와 저장 한 건을 확인했다. [D 검사 원본](screenshots/issue-30/device-d/verification-log.txt)
- B의 로컬 Firebase 실행 결과는 위 기기별 기록에 반영했다.

## Android 15 에뮬레이터 예비 검증 · 2026-12-07

후보 커밋 `f65787d`의 디버그 빌드에서 Android 에뮬레이터 1대와 로컬 Auth·Firestore를 사용했다. 서로 다른 익명 세션 두 개로 작성자와 읽는 사람을 구분했다. 동일한 새 글 조회·좋아요·한글 댓글 흐름이 5회 모두 동작했고 상세 화면을 회차별로 1장씩 남겼다. 원본 Android 로그와 단계별 JSON은 로컬 증거 폴더에 저장했다.

| 회차 | 새 글 알림 (ms) | 피드에 글 표시 (ms) | 좋아요 화면 (ms) | 좋아요 서버 확인 (ms) | 댓글 서버 확인 (ms) | 캡처 |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 1397 | 2529 | 322 | 633 | 1702 | [issue30-round-1.png](screenshots/issue-30/issue30-round-1.png) |
| 2 | 1028 | 1615 | 250 | 563 | 399 | [issue30-round-2.png](screenshots/issue-30/issue30-round-2.png) |
| 3 | 2906 | 4564 | 1099 | 2230 | 5518 | [issue30-round-3.png](screenshots/issue-30/issue30-round-3.png) |
| 4 | 1329 | 1949 | 288 | 633 | 6235 | [issue30-round-4.png](screenshots/issue-30/issue30-round-4.png) |
| 5 | 4983 | 8223 | 826 | 2509 | 6213 | [issue30-round-5.png](screenshots/issue-30/issue30-round-5.png) |

알림·피드 열은 새로고침 시작부터 잰 시간이다. 피드 표시에는 테스트의 알림 선택까지 포함된다. 좋아요와 댓글은 각 버튼 조작부터 잰다. 댓글은 서버 저장 후 상세의 본문과 개수를 확인했다. 댓글 화면 반응 시간은 입력칸 텍스트와 등록 결과를 구분하지 못하는 측정값을 제외해 기록하지 않았다.

피드 표시는 5회 중 4회가 5초 이내, 좋아요 화면은 5회 중 4회가 1초 이내였다. 두 값은 디버그 에뮬레이터에서 얻은 참고값이다. 이 12월 7일 예비 회차에서는 T53 첫 피드 시간, T54, T55의 정식 측정과 실기기 4대 검사를 진행하지 않았다.

## Flutter logger 검증 · 2026-12-07

같은 기준 커밋의 검사용 복사본에 `logger 2.8.0`을 추가해 Android 15 디버그 에뮬레이터에서 온라인 흐름을 다시 5회 실행했다. 두 익명 세션과 로컬 Auth·Firestore를 사용했다. 앱의 제품 코드와 의존성에는 손대지 않았다.

| 관찰값 | 5회 범위 |
| --- | --- |
| 새로고침 시작 → 새 글 알림 | 901~1258 ms |
| 새로고침 시작 → 알림 선택 후 글 표시 | 1309~1793 ms |
| 좋아요 조작 → 화면 반영 / 서버 확인 | 193~553 ms / 359~975 ms |
| 댓글 보내기 → 댓글 행에 표시 / 서버 확인 | 1149~2058 ms / 1226~2137 ms |

댓글 화면 시간은 등록된 댓글 행에서 본문이 보일 때까지 쟀다. 좋아요·댓글의 서버 확인은 연결된 세션이 Firestore의 문서를 서버에서 다시 읽어 개수가 1인 것을 확인한 시점이다. Debug에는 검사 시작, Info에는 회차 결과, Warning에는 디버그 에뮬레이터에서 얻은 예비 값임을 기록했다. Error·Fatal 줄은 로그 레벨을 보여주기 위해 의도적으로 출력한 예시다. 실행은 통과했다.

[로그 이미지](screenshots/issue-30/issue30-logger-console.png) · [실행 로그 발췌](screenshots/issue-30/issue30-logger-output.txt)

## Firestore 온라인·오프라인·재연결

Firebase CLI `15.36.0`으로 로컬 Auth·Firestore 에뮬레이터를 실행했다. Android 에뮬레이터의 읽기 세션에서 Firestore 연결을 끊었다가 다시 켰으며, 글쓰기 세션은 계속 연결해 두었다.

| 상태 | 앱에서 확인한 내용 | Firestore에서 확인한 내용 |
| --- | --- | --- |
| 연결됨 | 기존 게시글이 피드에 표시됐다. 온라인 5회 검사에서 새 글 조회, 좋아요 표시와 댓글 표시가 동작했다. | 기존 글 문서를 조회했다. 온라인 검사에서 회차별 좋아요·댓글 증가를 서버 문서에서 확인했다. |
| 연결 끊김 | 피드의 기존 글과 오프라인 안내, 저장된 상세 본문이 보였다. 끊긴 동안 올라온 새 글은 피드에서 보이지 않았고 상세 댓글 목록과 입력은 사용할 수 없었다. | 연결된 글쓰기 세션이 저장한 새 글 문서를 별도 요청으로 조회했다. |
| 재연결됨 | 기존 목록이 유지되고 ‘새 글 1개’가 떴다. 알림을 누르자 새 글이 표시됐다. 상세에서는 댓글을 다시 불러왔고 입력칸이 열렸다. | 오프라인 동안 확인했던 서버의 새 글이 연결 복구 후 피드에 표시됐다. |

[Firebase CLI·통합 검사 로그 발췌](screenshots/issue-30/issue30-firestore-output.txt) · [오프라인 피드](screenshots/issue-30/issue30-feed-offline.png) · [재연결 직후 피드](screenshots/issue-30/issue30-feed-reconnected.png)

오프라인 쓰기 대기열 동작, 실기기 4대의 정식 측정은 이번 추가 검사 범위 밖이다.

## 앱 코드 로그로 연결 상태 확인

디버그 빌드는 `yyyy-MM-dd HH:mm:ss.SSS [레벨] 메시지` 형식으로 기기 현지 시각을 기록한다. 다음 기준으로 콘솔의 실제 출력과 화면을 대조한다.

| 조건 | 기대 로그와 확인할 화면 |
| --- | --- |
| 연결 상태에서 피드 조회 | `feed.firstPage result=loaded source=server`. 서버에서 조회한 글이 피드에 표시된다. |
| 글을 읽은 뒤 Firestore 연결 끊기 | `feed.connection state=offline`, `feed.refresh result=loaded source=cache`. `retained=true`이면 기존 목록을 유지한다. 캐시가 비어 있으면 `result=unavailable source=cache count=0`이 찍힌다. |
| Firestore 재연결 | `feed.connection state=recovered` 뒤에 `feed.refresh result=loaded source=server`가 찍힌다. 새 글이 있으면 알림을 눌러 `feed.newPosts result=shown`과 피드 표시를 확인한다. |
| 상세에서 연결 끊기 → 복구 | 저장된 본문은 `detail.post source=cache`, 댓글을 읽지 못하면 `comments=unavailable`이 찍힌다. 복구 후 `source=server`, `comments=available`과 입력칸을 확인한다. |
| 쓰기 지연·권한 거부 | 시간 초과는 `result=timedOut` 또는 `cause=timeout`, Firebase 권한 거부는 `cause=permissionDenied`로 구분한다. |

`source=cache`는 앱이 Firestore에서 서버 응답을 받지 못해 캐시를 쓴 기록이다. Wi-Fi가 실제로 끊겼는지는 검사 시 기기 설정과 함께 확인한다. `elapsedMs`는 해당 요청의 소요 시간이다. 앱 시작부터 첫 피드가 표시되기까지의 T53 측정은 별도로 한다.

Android 15 디버그 에뮬레이터에서 Firestore 연결을 끊었다 켰다. 서버 → 캐시 → 서버 순서와 오프라인 상세의 댓글 제한 및 복구 로그가 표의 기대값과 일치했다. 온라인 5회 각각에서 좋아요 확정과 댓글 저장 로그를 확인했다. Flutter 테스트는 349개 통과·1개 건너뜀이다. 해당 테스트의 권한 거부와 10초 초과 시나리오에서도 각각 다른 로그가 찍혔다. [당시 로그 발췌](screenshots/issue-30/issue30-app-logger-output.txt)는 날짜 접두사를 추가하기 전 형식이다. 아래 저장 명령은 [S23 실기기 로그](screenshots/issue-30/s23-comment-regression.txt)에서 날짜와 레벨이 있는 줄을 선택한다.

Android 실기기에 디버그 앱을 띄운 뒤 별도 PowerShell 터미널에서 아래 명령을 실행하면 로그를 파일에 저장할 수 있다. `DEVICE_ID`는 `flutter devices`에 나온 값으로 바꾼다.

```powershell
flutter logs -d DEVICE_ID 2>&1 |
  Select-String -Pattern '\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3} \[(DEBUG|INFO|WARNING|ERROR|FATAL)\] ' |
  Tee-Object -FilePath (Join-Path $env:TEMP 'minifeed-app.log')
```
