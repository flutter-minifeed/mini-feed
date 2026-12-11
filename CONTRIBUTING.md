# 기여 가이드

> 작업을 시작하기 전에 꼭 읽어 주세요. 브랜치·커밋·PR·리뷰 규칙을 이 문서 한 곳에 모았어요.
> 규칙을 바꾸고 싶다면 이 문서를 수정하는 PR을 올려 주세요.

## 처음 세팅하기

### 1. Flutter 3.47.5 설치

팀은 **Flutter 3.47.5 stable**(Dart 3.13.4 포함)을 써요. 과제 제출 기준이 이 버전이라 다른 버전으로 만들면 평가가 보류될 수 있어요. [공식 아카이브](https://docs.flutter.dev/install/archive)에서 이 버전을 받아 주세요.

> `flutter upgrade`는 그 시점의 최신 버전으로 올라가서 버전이 어긋나요. 버전을 맞출 때는 쓰지 마세요.

```bash
flutter --version
flutter doctor
```

### 2. Android SDK 준비

Android Studio는 **SDK 설치에만** 써요. SDK Manager에서 Android SDK와 Command-line Tools를 설치한 뒤, 터미널에서 약관에 동의해요.

```bash
flutter doctor --android-licenses
```

### 3. VS Code로 열기

편집·실행·커밋은 모두 **VS Code**에서 해요.

1. VS Code에서 저장소 루트 폴더를 열어요. (`app/`이 아니라 루트)
2. 오른쪽 아래에 **Flutter** 확장 설치를 추천하는 알림이 뜨면 설치해요. 저장할 때 `dart format`으로 줄바꿈이 맞춰지고, 고칠 수 있는 린트 오류도 고쳐져요.
3. `app/pubspec.yaml`을 열면 패키지를 자동으로 받아요. (`flutter pub get`과 같아요)

### 4. 실기기에서 실행

확인은 에뮬레이터가 아니라 USB로 연결한 실기기에서 해요.

1. 폰을 USB로 연결하고, VS Code 오른쪽 아래 상태 표시줄의 기기 이름을 눌러 내 폰을 골라요.
2. [README의 백엔드 설정](README.md#백엔드-설정)을 준비한 뒤, VS Code 터미널의 `app/`에서 `flutter run -d <기기_ID> --dart-define-from-file=../.env`로 실행해요. 실행 중인 터미널에서 `r`을 누르면 핫 리로드로 반영돼요.

F5로 실행하려면 `.vscode/launch.json`의 `minifeed` 설정에 `"toolArgs": ["--dart-define-from-file=../.env"]`를 추가해요. 실제 Firebase 값은 이 파일에 적지 않아요.

### VS Code에서 자주 쓰는 것

| 하고 싶은 일 | VS Code | 터미널 (`app/`에서) |
| --- | --- | --- |
| 실행 | Firebase 환경 파일을 지정한 F5 설정 | `flutter run -d <기기_ID> --dart-define-from-file=../.env` |
| 화면에 바로 반영 | 저장 (핫 리로드) | 실행 중인 터미널에서 `r` |
| 오류·경고 보기 | 문제 패널 (`Ctrl+Shift+M`) | `flutter analyze` |
| 테스트 | 테스트 패널(비커 아이콘) | `flutter test` |
| 포맷 | 저장할 때 자동 | `dart format .` |
| 패키지 추가 | 명령 팔레트(`Ctrl+Shift+P`) → `Dart: Add Dependency` | `flutter pub add 패키지` |

> PR 올리기 전에 문제 패널에 오류가 없는지, 테스트가 통과하는지 확인해요.

> 테스트는 흐름 하나당 `testWidgets` 하나로 쓰고, 본문을 `// given` · `// when` · `// then`으로 나눠요. 테스트 이름에는 "~하면 ~된다"처럼 확인하는 동작을 적어요.

> 패키지는 **그 패키지가 필요한 이슈의 담당자가 그 PR에서** 추가해요. 나중에 쓸 것 같아서 미리 넣지 않아요.

## 작업 흐름

```
담당 이슈 확인 → 브랜치 만들기 → 작업·커밋 → PR 올리기 → 리뷰 → Squash merge
```

1. **담당 이슈 확인**: 작업은 모두 이슈로 할당되어 있어요. 내 이슈가 아닌 작업을 하게 되면 담당자와 먼저 이야기해요.
2. **브랜치 만들기**: 항상 최신 `main`에서 만들어요. VS Code 왼쪽 아래 브랜치 이름을 눌러 `main`으로 바꾸고, `git pull` 로 최신으로 맞춘 뒤, 새 작업 브랜치 `feat/#7-feed-card`를 만들어요.
3. **커밋하고 push**: 커밋 컨벤션을 따라 커밋한 뒤 원격에 브랜치를 올립니다.
4. **PR 올리기**: GitHub Pull Requests 확장의 **Create Pull Request**나 GitHub 웹에서 PR을 만들고, 변경을 알아야 하는 사람에게 리뷰를 요청해요.

   <details><summary>터미널로 할 때</summary>

   ```bash
   git switch main
   git pull origin main
   git switch -c feat/#7-feed-card
   git commit -m "feat: 피드 카드에 상대 시간 표시"
   git push -u origin feat/#7-feed-card
   ```
   </details>

5. **머지 조건**을 만족하면 PR을 올린 사람이 직접 **Squash and merge** 해요. 브랜치는 머지되면 자동으로 삭제돼요.

## 형식 한눈에 보기

| 대상 | 형식 | 예시 |
| --- | --- | --- |
| 브랜치 | `타입/#이슈번호-설명` | `feat/#7-feed-card` |
| 커밋 | `타입: 제목` | `feat: 피드 카드에 상대 시간 표시` |
| PR 제목 | `타입: #이슈번호 제목` | `feat: #7 더미 게시글 피드와 카드 구현` |

### 타입

브랜치, 커밋, PR 제목에서 모두 같은 타입을 써요.

| 타입 | 언제 |
| --- | --- |
| `feat` | 새 기능 |
| `fix` | 버그 수정 |
| `design` | 화면 디자인 변경 (Figma 반영, 색·간격·글꼴) |
| `refactor` | 동작은 그대로, 코드 구조 개선 |
| `style` | 코드 포맷만 변경 (화면 변화 없음) |
| `docs` | 문서 |
| `test` | 테스트 |
| `chore` | 패키지 추가, 설정 등 기타 |

> **화면이 바뀌면 `design`, 화면은 그대로이고 코드 모양만 바뀌면 `style`** 이에요.

## 브랜치

- 설명은 **영어 소문자**와 `-`만 써요.
- 이슈 번호는 앞에 0을 붙이지 않아요. `#3`이지 `#03`이 아니에요.

```
feat/#8-compose-limit
fix/#20-comment-length
design/#4-theme
docs/#24-guideline
```

## 커밋

```
타입: 제목

본문 (선택)
```

- 제목은 **한글로, 50자 이내**로 쓰고 끝에 마침표를 찍지 않아요.
- 제목은 "~ 추가", "~ 수정"처럼 **명사형**으로 끝내요.
- 본문은 필요할 때만, **무엇을 했는지보다 왜 했는지**를 적어요.
- 커밋 하나에는 **하나의 의도**만 담아요. 작업 중간에 자주 커밋해도 괜찮아요. 머지할 때 하나로 합쳐져요.

> 커밋이 1개뿐인 PR은 그 커밋 제목이 그대로 `main`에 남아요. 커밋 제목도 꼭 형식에 맞춰 주세요.

## PR

- **PR 하나 = 이슈 하나**예요. 가능하면 PR 하나로 이슈를 끝내고, PR 하나에 여러 이슈를 섞지 않아요.
- 본문에 `Closes #번호`를 적어 두면 머지될 때 이슈가 자동으로 닫혀요.
- 이슈가 커서 꼭 나눠야 할 때만 앞의 PR에는 `Refs #번호`, 이슈를 끝내는 마지막 PR에 `Closes #번호`를 적어요.
- 본문에는 PR 템플릿 양식을 채워요.
- 변경은 **400줄 이내**를 권장해요. `flutter create`가 만든 파일이나 `pubspec.lock`처럼 자동 생성된 파일은 빼고 세요.
- 화면이 바뀌는 PR에는 **실기기 스크린샷**을 첨부해요. 실명·연락처가 화면에 보이지 않게 찍어요.
- 아직 작업 중이라면 **Draft PR**로 올려요.
- AI를 썼다면 `ai_logs/<GitHub아이디>/YYYY-MM-DD-issue-N.md`에 기록을 남기고 PR 본문에 링크해요. 양식과 기록 규칙은 [`ai_logs/TEMPLATE.md`](ai_logs/TEMPLATE.md)를 따라요.

## 리뷰

리뷰어는 정해진 순서 없이, **이 PR의 변경을 알아야 하는 사람**에게 요청해요. 최소 1명이에요.

- 내가 바꾼 코드를 가져다 쓰는 화면·기능의 담당자 (예: 게시글 모델을 바꿨다면 피드·상세 담당자)
- 공통 테마·화면 이동처럼 모두가 쓰는 부분을 바꿨다면 팀원 전체
- 누구에게 요청할지 모르겠다면 PR 본문에 적고 팀 채팅에 물어봐요

리뷰 방식은 이렇게 해요.

- 리뷰 댓글은 **해당 코드 줄**에 달고, 첫머리에 **추가 / 삭제 / 변경**을 적어요.
- 고칠 내용이 정해져 있으면 suggestion으로 달아요. 작성자가 버튼 하나로 반영할 수 있어요.

## 머지 조건

- [ ] 리뷰어 1명 승인(Approve)
- [ ] `flutter analyze`, `flutter test` 통과
- [ ] 화면이 바뀌었다면 실기기에서 확인
- [ ] `main`과 충돌 없음

## 충돌이 났을 때

- 충돌을 해결한 뒤에는 **직접 실행해서 동작을 확인**하고 push해요.
- 다른 사람이 작성한 코드와 충돌했고 어떻게 고쳐야 할지 모르겠다면, 혼자 판단하지 말고 그 코드를 작성한 사람과 상의해요.

## 하지 말아야 할 것

- `main`에 직접 push
- `git push --force` (내 브랜치에서 꼭 필요할 때만 `--force-with-lease`로)
- `.env` 등 **비밀 값이 들어 있는 파일** 커밋 (`.env.example`은 커밋해요)
- `build/`, `.dart_tool/`, `local.properties`, 제출용 `*.zip` 커밋
- 더미 데이터에 실명·전화번호·이메일·학번 같은 실제 개인정보 넣기
- 쓰지 않는 패키지를 미리 추가
- 당사자 확인 없이 다른 사람을 이슈 담당자로 지정
- 이슈 없이 작업 시작

## 저장소에서 개발 검사 실행

아래 절차는 저장소 전체를 내려받아 로컬 에뮬레이터와 테스트 도구를 사용할 때의 명령입니다. 제출 앱은 README의 실행 절차대로 Android 기기에서 실행합니다.

<details>
<summary>피드·오프라인 통합 검사와 Firestore 규칙 검사</summary>

### #13 피드 조회 확인

- 첫 조회에서는 커서를 생략합니다. 다음 페이지를 요청할 때는 앞선 조회에서 받은 `nextCursor`를 그대로 전달합니다. 마지막 페이지에 글이 정확히 20개 있으면 다음 페이지가 비어 있을 때 목록이 끝난 것으로 판단합니다.
- 새로고침 중에도 읽던 목록과 위치를 유지합니다. 새 글 알림을 눌러야 목록 맨 위로 이동합니다. 첫 페이지가 전부 새 글이면 새 글이 더 있을 수 있어 ‘20개 이상’으로 표시합니다. 자동 실시간 구독은 사용하지 않습니다.
- 글쓰기를 취소하면 읽던 목록의 같은 위치로 돌아갑니다. 게시에 성공하면 첫 페이지를 다시 불러옵니다. 같은 글의 상세 화면을 다시 열 때도 해당 ID로 글을 새로 조회합니다.
- 2026-11-19 로컬 검증에서 분석 오류는 없었고 Flutter 테스트 133개가 통과했습니다. 기존 테스트 1개는 건너뛰었습니다. Galaxy Note10 5G / Android 12(API 31)에서 로컬 Auth·Firestore 에뮬레이터의 글 45개를 조회하고 새 글 알림, 상세 화면 열기, 글쓰기 취소를 확인했습니다.

USB 통합 검사는 로컬 데모 프로젝트만 사용합니다. 저장소 루트에서 Auth·Firestore 에뮬레이터를 켠 뒤 다른 터미널을 열어 데이터를 준비합니다. `adb`는 Android SDK의 `platform-tools`에 있습니다.

```powershell
npx --package firebase-tools@15.36.0 firebase emulators:start --only auth,firestore --project demo-minifeed-repositories
```

```powershell
# 다른 터미널, 저장소 루트에서 실행
$env:FIRESTORE_EMULATOR_HOST='127.0.0.1:8080'
$env:FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099'
cd tests/firestore
npm ci
node seed-repository-fixtures.mjs
cd ../../app
flutter pub get --enforce-lockfile
adb -s <기기_ID> reverse tcp:8080 tcp:8080
adb -s <기기_ID> reverse tcp:9099 tcp:9099
$env:MINIFEED_TEST_ARTIFACTS=Join-Path $env:TEMP 'minifeed-issue13-captures'
flutter drive --no-pub --driver test_driver/feed_integration.dart --target integration_test/feed_server_device_test.dart -d <기기_ID>
adb -s <기기_ID> reverse --remove tcp:8080
adb -s <기기_ID> reverse --remove tcp:9099
```

데이터 준비 스크립트는 `demo-minifeed-repositories` 에뮬레이터 데이터를 초기화하므로 저장소 브라우저 테스트와 USB 검사는 따로 실행합니다. USB 검사는 자체 데모 설정을 사용하므로 실제 `.env`가 필요 없습니다. 지정한 폴더에서 캡처를 확인한 뒤 PR에 첨부합니다. 검사가 끝나면 에뮬레이터를 실행한 터미널에서 Ctrl+C를 누릅니다. Android 로컬 HTTP 연결은 debug 빌드의 localhost에서만 허용합니다.

### #15 오프라인 확인

- 피드를 한 번 불러온 뒤 연결을 끊고 새로고침하면 이전에 읽은 글이 그대로 남고 ‘오프라인이에요. 이전에 불러온 글을 보여주고 있어요.’라는 안내가 뜹니다. 한 번도 글을 불러오지 못했다면 빈 피드 대신 글을 불러올 수 없다는 안내가 보입니다.
- 오프라인에서는 피드와 상세 화면이 10초마다 서버 연결을 확인합니다. ‘다시 시도’를 누르면 바로 확인합니다. 연결이 복구되면 ‘다시 연결됐어요. 최신 글을 불러왔어요.’라는 안내가 뜹니다. 새 글은 알림 칩으로만 표시해 읽던 위치를 유지합니다. 오프라인에서 새로고침해도 이미 보이던 글은 그대로 남습니다. 다시 연결됐다는 안내는 오프라인 상태에서 연결이 복구됐을 때만 뜹니다. 연결을 확인하다 시간이 초과되면 오프라인 안내를 유지하고 연결 확인을 계속합니다. 아래로 내려 다음 페이지를 읽다가 연결이 끊기면 캐시에 남은 글 일부를 목록에 덧붙이지 않습니다. 이때도 오프라인 안내와 ‘다시 불러오기’가 보입니다.
- 오프라인에서 상세 화면을 열면 저장된 본문과 댓글 수만 보입니다. 댓글 목록에는 댓글을 불러올 수 없다는 안내가 나오고 입력칸에는 ‘연결되면 댓글을 쓸 수 있어요’가 표시되어 입력할 수 없습니다. 연결되면 댓글을 자동으로 다시 불러옵니다. 기기 캐시에도 없는 글은 불러올 수 없다는 안내가 뜨고 연결이 복구되면 글을 자동으로 다시 불러옵니다.

USB로 연결한 실기기에서는 #13과 같은 로컬 데모 에뮬레이터를 사용합니다. 비행기 모드를 켜도 `adb reverse` 포트 연결은 유지되므로 앱의 Firestore 연결만 끊었다 다시 잇습니다. 실제 앱처럼 기기 저장소 캐시를 켜고 검사 전에 비웁니다. #13 절차대로 에뮬레이터와 데이터를 준비하고 `adb reverse`를 설정한 뒤 실행 대상과 캡처 폴더만 아래와 같이 바꿉니다.

```powershell
$env:MINIFEED_TEST_ARTIFACTS=Join-Path $env:TEMP 'minifeed-issue15-captures'
flutter drive --no-pub --driver test_driver/feed_integration.dart --target integration_test/offline_device_test.dart -d <기기_ID>
```

캡처는 `01_feed_offline`, `02_feed_reconnected`, `03_detail_offline`, `04_detail_reconnected` 4장입니다.

### #19 오프라인 좋아요 확인

연결을 기다리던 좋아요를 다시 보낼 때 서버가 거부하거나 그사이 글이 삭제되는 경우는 팀 서버의 규칙과 데이터를 바꿔야 재현할 수 있습니다. 그래서 USB로 연결한 실기기에서 #13과 같은 로컬 데모 에뮬레이터로 확인합니다. 검사는 앱의 Firestore 연결을 끊고 상세에서 하트를 누른 뒤 피드로 나옵니다. `disableNetwork`는 좋아요 트랜잭션을 막지 않아서, 끊긴 동안의 좋아요 저장은 Firestore 저장소가 연결 없음에서 던지는 오류로 대신합니다. 에뮬레이터에서 그 글을 지운 뒤 연결을 다시 잇습니다. 이어서 다른 글의 하트를 누른 채 에뮬레이터 규칙을 쓰기 거부로 바꾸고 연결을 다시 잇습니다. 삭제가 확인되면 피드에서 카드가 사라지고, 쓰기 거부라면 카드가 남고 하트와 개수가 원래대로 돌아갑니다. 각 안내와 에뮬레이터의 서버 기록을 확인합니다. #13 절차대로 에뮬레이터와 데이터를 준비하고 `adb reverse`를 설정한 뒤 실행 대상과 캡처 폴더만 아래와 같이 바꿉니다.

```powershell
$env:MINIFEED_TEST_ARTIFACTS=Join-Path $env:TEMP 'minifeed-issue19-captures'
flutter drive --no-pub --driver test_driver/feed_integration.dart --target integration_test/like_offline_device_test.dart -d <기기_ID>
```

캡처는 `01_detail_waiting`, `02_feed_waiting_after_leave`, `03_deleted_restored`, `04_offline_waiting`, `05_rejected_restored` 5장입니다. 검사가 글 하나를 지우고 규칙을 바꾸므로, 다시 실행할 때는 에뮬레이터를 다시 켜고 데이터를 다시 준비합니다.

### #20 댓글 등록 실패 확인

서버가 댓글을 거부하거나 10초 안에 응답하지 않는 경우는 팀 서버의 규칙을 바꾸거나 응답을 늦춰야 재현할 수 있습니다. 그래서 #19처럼 USB로 연결한 실기기에서 로컬 데모 에뮬레이터로 확인합니다. 검사는 상세에서 서버에 보내기 전 12초를 기다리는 댓글을 보내 10초 안내와 입력 유지를 확인하고, 늦게 저장되면 댓글이 한 번만 보이는지 서버 기록과 대조합니다. 이어서 에뮬레이터 규칙을 쓰기 거부로 바꾸고 댓글을 보내 실패 안내와 입력 유지, 서버 개수가 그대로인지 확인합니다. #13 절차대로 에뮬레이터와 데이터를 준비하고 `adb reverse`를 설정한 뒤 실행 대상과 캡처 폴더만 아래와 같이 바꿉니다.

```powershell
$env:MINIFEED_TEST_ARTIFACTS=Join-Path $env:TEMP 'minifeed-issue20-captures'
flutter drive --no-pub --driver test_driver/feed_integration.dart --target integration_test/comment_failure_device_test.dart -d <기기_ID>
```

캡처는 `09_send_timeout`, `10_timeout_late_sent`, `08_send_failed` 3장입니다. 검사가 규칙을 바꾸고 #19 검사는 글을 지우므로, 다시 실행하거나 다른 검사를 이어서 실행할 때는 에뮬레이터를 다시 켜고 데이터를 다시 준비합니다.

### 코드 분석과 Firestore 규칙 검사

`app/`에서 `flutter analyze`로 코드를 분석하고 `flutter test`로 위젯 테스트를 실행합니다. 두 명령은 실제 Firebase 설정 없이도 실행할 수 있습니다. Android APK를 빌드할 때는 먼저 로컬 설정을 준비합니다.

```powershell
flutter build apk --debug --dart-define-from-file=../.env
```

Firestore 접근 규칙 테스트는 **Node.js 24.12.0 이상**·Firebase CLI·Java 21 이상을 준비한 뒤 `tests/firestore/`에서 `npm ci`, `npm test`로 실행합니다. 잠금 파일의 Firebase 패키지가 Node.js 24.12.0 이상을 요구합니다. GitHub Actions의 `Firestore rules` 작업도 Node.js 24.22.3 / Firebase CLI 15.36.0 / Java 25로 같은 명령을 실행합니다. `demo-minifeed-auth` 프로젝트의 로컬 에뮬레이터에서 프로필·게시글·좋아요·댓글 테스트를 순차 실행하며 실제 팀 서버에 쓰지 않습니다.

Firestore 저장소 통합 검사를 실행하려면 Chrome을 준비하고 `app/`의 잠금 파일에 지정된 의존성을 설치합니다. 그런 다음 `tests/firestore/`에서 `npm run test:repositories`를 실행합니다. 테스트는 #16 규칙을 적용한 `demo-minifeed-repositories`용 Auth·Firestore 에뮬레이터에 연결합니다. Flutter SDK로 페이지 조회, 게시, 재시도, 댓글 읽기, 좋아요 설정·취소와 동시 요청, 댓글 등록·재시도와 동시 요청, 연결을 끊었다가 다시 이을 때의 캐시 조회를 검사합니다.

게시·댓글 테스트와 페이지 조회 테스트는 각 테스트 파일을 실행하기 전에 에뮬레이터 데이터를 다시 준비합니다. Windows에서는 임시 러너가 Flutter 3.47.5 웹 러너의 CanvasKit URL 경로를 보정합니다. 실행 전에는 사용 중인 Flutter를 PATH에 등록하고 앱의 의존성을 설치합니다.

앱과 서버 모두 Unicode 16의 글자 묶음을 세어 300자 제한을 적용합니다. Firestore의 `size()`만 쓰면 가족 이모지 300개처럼 앱에서 허용하는 글도 거부됩니다. Unicode 속성을 한 정규식에 모두 넣으면 에뮬레이터의 길이 제한을 넘습니다. 그래서 문자 속성을 먼저 짧은 기호로 바꾼 뒤 짧아진 패턴으로 글자 묶음을 셉니다. 이 방식은 무료 Firestore 규칙에서 실행할 수 있습니다.

Firestore의 Unicode 글자 수 함수는 Dart `characters` 1.4.1이 사용하는 Unicode 16 데이터에서 생성합니다. 원본 데이터는 해당 패키지의 `third_party/Unicode_Consortium/`에 있습니다. 규칙을 다시 만들려면 저장소 루트에서 `python tests/firestore/generate_grapheme_rules.py <Unicode_16_데이터_폴더>`를 실행합니다. 명령 끝에 `--check`를 붙이면 파일을 쓰지 않고 생성 결과가 기존 규칙과 일치하는지 확인합니다.

</details>
