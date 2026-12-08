# Mini Feed

Mini Feed는 Android에서 익명으로 글을 쓰고 읽는 Flutter 앱입니다. 두 기기를 같은 Firebase 프로젝트에 연결한 뒤 한쪽에서 글을 씁니다. 다른 기기에서 피드를 아래로 당겨 새로고침하면 새 글을 확인할 수 있습니다.

## BaaS 선택

별도 서버를 운영하지 않고도 같은 프로젝트에서 사용자 인증과 게시글 저장을 처리할 수 있어 Firebase를 선택했습니다. Firebase Authentication은 기기에서 쓸 익명 계정을 만들고, Cloud Firestore는 두 기기가 함께 읽는 게시글을 저장합니다.

게시글은 작성 시각과 문서 ID의 내림차순으로 한 번에 최대 20개씩 읽습니다. 댓글은 오래된 순서대로 읽습니다. 먼저 서버에서 조회하고 연결할 수 없을 때만 기기 캐시에서 다시 읽습니다.

## 익명 인증

Android 앱을 열면 시작 화면에서 익명 인증과 고정 프로필을 준비한 뒤 피드로 이동합니다. Firebase가 발급한 사용자 ID(UID)로 `users/{uid}`에서 프로필을 찾습니다. 기존 프로필이 있으면 저장된 닉네임, 색, 생성 시각을 그대로 사용합니다. 처음 실행할 때 네트워크에 연결되지 않으면 다시 시도하라는 안내가 뜹니다. 이메일이나 전화번호는 입력받지 않습니다.

첫 프로필을 만들 때는 네트워크 연결이 필요합니다. 프로필을 정상적으로 저장한 뒤에는 앱을 다시 열 때 기기에 저장된 프로필을 사용할 수 있습니다. 앱을 삭제하거나 데이터를 초기화하면 기존 익명 ID를 복구하지 못할 수 있습니다.

## 백엔드 설정

처음 실행할 때는 인터넷 연결과 Firebase의 Android 앱 설정이 필요합니다. 두 기기 모두 같은 프로젝트의 설정을 사용하세요.

1. Firebase 콘솔의 **프로젝트 설정 → 내 앱**에서 패키지 이름이 `com.minifeed`인 Android 앱을 선택합니다. 새 프로젝트라면 프로젝트를 만든 뒤 **앱 추가 → Android**에서 이 패키지 이름을 등록합니다.
2. 해당 앱의 `google-services.json`을 내려받아 `app/android/app/google-services.json`에 둡니다.
3. README와 같은 폴더에서 `.env.example`을 `.env`로 복사합니다. 이미 `.env`가 있으면 그대로 열어 아래 표와 대조합니다. 값은 모두 2단계에서 받은 JSON에서 가져옵니다.

| .env 항목 | Android JSON에서 확인할 값 |
| --- | --- |
| `FIREBASE_API_KEY` | `com.minifeed` client의 `api_key[].current_key` |
| `FIREBASE_APP_ID` | 같은 client의 `client_info.mobilesdk_app_id` |
| `FIREBASE_MESSAGING_SENDER_ID` | `project_info.project_number` |
| `FIREBASE_PROJECT_ID` | `project_info.project_id` |
| `FIREBASE_STORAGE_BUCKET` | `project_info.storage_bucket` (없으면 빈 값) |

팀 프로젝트에는 익명 로그인과 Firestore 규칙이 설정돼 있습니다. **새 프로젝트**를 사용하는 경우에는 다음 설정도 한 번 진행합니다.

1. **Authentication → 로그인 방법**에서 **익명**을 사용 설정합니다.
2. **Firestore Database → 데이터베이스 만들기**에서 기본 데이터베이스 `(default)`를 만듭니다.
3. **Firestore Database → 규칙**에서 README와 같은 폴더에 있는 [`firestore.rules`](firestore.rules)의 전체 내용을 붙여 넣고 **게시**합니다. 좋아요 규칙(#18)이 들어 있어야 하트를 누를 수 있습니다. 앱이 첫 실행 때 본인 프로필을 만들고 글을 게시할 때 문서를 저장하므로, 빈 데이터베이스에 예시 글을 미리 넣을 필요는 없습니다.

Git과 제출 ZIP에는 `.env`, `app/android/app/google-services.json`, `app/lib/firebase_options.dart`, `app/firebase.json`, 빌드 결과와 캐시를 넣지 않습니다. ZIP을 만들 때는 `.gitignore`가 적용되지 않으므로 압축 대상에서 직접 뺍니다. 루트의 `.env.example`과 이 설정·실행 안내는 제출물에 포함합니다.

## 실행 절차

Flutter 3.47.5 stable / Dart 3.13.4를 사용합니다. Android 패키지 ID는 `com.minifeed`이며 최소 지원 버전은 Android 8.0(API 26)입니다.

| 역할 | MP3 검증 기기 | 앱 소스 기준 |
| --- | --- | --- |
| A · 글 작성·좋아요·댓글 | Galaxy A32(SM-A325N) · 실기기 | 검증 후 기입 |
| B · 새로고침·신고 | Pixel 6a · Android 에뮬레이터 | 검증 후 기입 |

두 기기는 같은 커밋으로 실행합니다. MP2의 두 실기기 검증(Galaxy S25 Ultra·S23 Ultra)은 아래 시험 데이터와 결과에 남겼습니다. 아래 명령의 `<기기_ID>` 자리에 `flutter devices`에 나온 Android 기기 ID를 넣습니다.

설정을 마쳤으면 README가 있는 폴더에서 터미널을 엽니다. 기기의 개발자 옵션에서 USB 디버깅을 허용하거나 무선 디버깅으로 ADB에 연결합니다. 아래 명령으로 앱을 실행하면 로그인 정보 입력 없이 피드가 열립니다. 두 기기에서 동시에 실행할 때는 터미널을 각각 열고 해당 기기 ID를 지정합니다.

```bash
flutter --version          # Flutter 3.47.5 / Dart 3.13.4 확인
flutter doctor
cd app
flutter pub get --enforce-lockfile
flutter devices            # 연결한 기기 ID 확인
flutter run -d <기기_ID> --dart-define-from-file=../.env
```

`app/assets/fonts/`의 Noto Sans KR 글꼴은 오프라인에서도 한글을 같은 모양으로 표시하려고 앱에 포함했습니다.

## 확인 방법

기기 한 대로 익명 로그인, 글 작성, 오프라인 실패와 재시도를 확인할 수 있습니다. 기기 간 동기화 항목은 같은 Firebase 프로젝트에 연결한 Android 기기 두 대가 필요합니다. 캡처 파일명은 제출 ZIP의 `screenshots/`를 기준으로 적었습니다. 다시 시험할 때는 기존 글과 구분할 수 있는 본문을 쓰세요.

### 기기 A에서 작성한 글이 기기 B에서 새로고침한 뒤 표시된다

- 조작: B에서 기존 피드를 열어 둔 뒤 A에서 글을 써서 게시합니다. B에서 피드를 아래로 당기고 ‘새 글 N개’를 누릅니다. B에서 맨 위의 글을 열어 작성자와 본문을 확인합니다. Firebase 콘솔에서는 **Firestore Database → 데이터 → posts**를 열고 같은 본문의 문서를 찾습니다.
- 기대 결과: A에서 쓴 글은 B의 피드에 한 번만 뜹니다. 본문과 닉네임은 상세 화면에서도 A에서 본 내용과 같습니다. Firestore에는 같은 본문이 한 건만 저장되고, 그 문서의 `createdAt`에 서버 작성 시각이 남습니다.
- 스크린샷: MP2 제출에서 확인

### 좋아요 토글이 중복 없이 동작하고 기기 간 동기화된다

- 조작: A와 B에서 같은 글이 보이는 피드를 엽니다. A에서 그 글의 하트를 누르고, 응답을 기다리지 않고 여러 번 빠르게 누릅니다. B에서 피드를 아래로 당긴 뒤 같은 글의 개수를 보고, 상세 화면에서도 확인합니다. B에서도 하트를 눌러 A에서 새로고침합니다. Firebase 콘솔에서는 **Firestore Database → 데이터 → posts → (글 ID) → likes**를 엽니다.
- 기대 결과: 하트를 누르면 저장 응답 전에 하트가 빨갛게 채워지고 개수가 늘어나며, 응답이 오기 전에 다시 누른 것은 무시됩니다. B에서는 새로고침 뒤 피드와 상세에 같은 개수가 보입니다. `likes`에는 누른 사용자마다 문서가 하나씩만 있고, 게시글의 `likeCount`가 그 수와 같습니다.
- 스크린샷: 01_A_like.png, 02_B_like_sync.png, 03_firestore_likes.png

### 댓글 작성과 목록이 동작한다

- 조작: A에서 글을 열고 댓글 입력칸에 내용을 써서 보냅니다. 공백만 쓰거나 201자를 붙여 넣어 전송 버튼을 확인합니다. 피드로 돌아와 같은 글의 댓글 수를 봅니다. B에서 피드를 아래로 당긴 뒤 같은 글을 열어 댓글과 개수를 확인합니다. Firebase 콘솔에서는 **Firestore Database → 데이터 → posts → (글 ID) → comments**를 엽니다.
- 기대 결과: 보내면 입력칸이 비고 댓글이 목록 맨 아래(오래된 순의 마지막)에 붙으며, 상세와 피드의 댓글 수가 서버 개수로 바뀝니다. 공백만 쓰거나 200자를 넘으면 입력은 그대로 남고 전송 버튼만 꺼집니다. 보내는 동안에는 입력이 고정되고 전송 버튼이 꺼져 한 번만 저장되며, 그사이 상세를 나갔다 다시 열어도 같습니다. B의 상세에도 같은 댓글이 같은 순서로 보이고, `comments` 문서 수와 게시글의 `commentCount`가 같습니다.
- 스크린샷: 04_A_comment.png, 05_B_comment_sync.png, 06_firestore_comments.png, 11_comment_failed.png

### 신고 기능이 사유와 함께 서버에 기록된다

- 조작: B에서 A가 쓴 글의 더보기(⋮)를 눌러 ‘이 글 신고하기’를 고릅니다. 사유를 고르지 않은 채 버튼을 보고, 사유 하나를 골라 ‘신고하기’를 누릅니다. 같은 글을 다른 사유로 다시 신고합니다. `기타`를 고르면 100자까지 내용을 적을 수 있습니다. Firebase 콘솔에서는 **Firestore Database → 데이터 → posts → (글 ID) → reports**를 엽니다.
- 기대 결과: 사유를 고르기 전에는 ‘신고하기’가 꺼져 있습니다. 서버에 저장된 뒤에만 ‘신고가 접수됐어요’가 뜹니다. `reports`에는 신고한 사용자의 UID를 ID로 하는 문서가 한 건 생기고, `reason`에 고른 사유 코드가 저장됩니다. 다시 신고하면 문서가 늘지 않고 `reason`과 `detail`만 바뀝니다. 연결을 끊고 신고하면 10초 뒤 ‘응답이 늦어 접수를 확인하지 못했어요. 고른 사유는 그대로예요.’가 뜨고 고른 사유가 남습니다. 시트를 열어 둔 채 연결을 복원하면 다시 누르지 않아도 보내 둔 신고가 접수될 수 있고, 서버에는 신고 문서 한 건만 남습니다. 서버가 쓰기를 거부할 때의 ‘신고를 보내지 못했어요. 고른 사유는 그대로예요.’는 로컬 에뮬레이터 검사에서 확인합니다. A의 화면에서 자기 글의 더보기에는 신고 대신 ‘내 글 삭제’만 보입니다.
- 스크린샷: 07_report_reason.png, 08_report_received.png, 09_firestore_report.png, 10_report_timeout.png, 12_deleted_notice.png

### GUIDELINES.md에 금지 콘텐츠·신고 처리 원칙·상호작용 데이터 노출 범위가 있다

- 조작: 제출 폴더의 [`GUIDELINES.md`](GUIDELINES.md)를 열고 세 절을 확인합니다. 신고 사유와 안내 문구를 위 신고 확인 결과와 대조합니다.
- 기대 결과: 금지 콘텐츠는 앱의 신고 사유 5개와 하나씩 대응합니다. 신고 처리 원칙의 접수·실패·재신고 설명이 앱 동작과 같습니다. 노출 범위 표에서 좋아요·댓글 개수와 댓글은 공개, 좋아요 기록은 본인만, 신고 기록과 신고자는 비공개로 구분되고 그 이유가 적혀 있습니다.
- 스크린샷: 해당 없음 (문서 확인)

### 앱에 입력한 데이터와 스크린샷에 실명·연락처 등 실제 개인정보가 없다

- 조작: 제출 `screenshots/`의 캡처와 검증에 쓴 글·댓글·신고 입력을 확인합니다. Firebase 콘솔에서 검증 글의 `body`와 `comments`, `reports`의 `detail`을 봅니다.
- 기대 결과: 캡처와 서버 기록에는 앱이 만든 익명 닉네임과 `MP3-` 같은 시험용 문구만 있습니다. 실명, 전화번호, 이메일, 학번은 없습니다.
- 스크린샷: 해당 없음 (제출 파일 확인)

### 익명 인증만 사용하며 이메일·전화번호 등 개인정보 수집 코드가 없다

- 조작: 앱을 열고 글쓰기 화면에서 닉네임을 확인합니다. 앱을 종료했다가 다시 열어 닉네임과 색이 그대로인지 봅니다. `app/lib/service/auth/firebase_auth_service.dart`에서 `signInAnonymously()` 호출과 `isAnonymous` 검사를 확인합니다.
- 기대 결과: 이메일이나 전화번호를 입력하지 않아도 피드가 열립니다. 새 사용자는 `signInAnonymously()`로 인증합니다. 기존 익명 사용자는 앱을 다시 열어도 닉네임과 색이 같습니다.
- 스크린샷: MP2 제출에서 확인

### 작성 실패 시 크래시 없이 안내한다

- 조작: 온라인에서 글쓰기 화면을 열고 본문을 입력합니다. 비행기 모드를 켜고 Wi-Fi도 꺼졌는지 확인한 뒤 게시합니다. 실패 안내가 뜨면 연결을 복구하고 같은 본문으로 ‘다시 시도’를 누릅니다.
- 기대 결과: 작성 화면에 ‘올리지 못했어요. 입력한 글은 그대로 있어요.’가 뜨고 본문이 남습니다. 연결을 복구한 뒤 재시도에 성공하면 피드로 돌아옵니다. 서버에는 같은 글이 한 건만 남습니다.
- 스크린샷: MP2 제출에서 확인

### 설정 키를 하드코딩하지 않고, `.env.example`만 제출한다

- 조작: 제출 ZIP에서 루트의 `.env.example`과 `app/lib/firebase_config.dart`를 열어 봅니다. 압축 파일 목록에 실제 `.env`와 `google-services.json`이 없는지도 확인합니다.
- 기대 결과: 예시 파일의 Firebase 설정값은 비어 있습니다. 앱을 실행할 때 로컬에서 실제 프로젝트 설정을 넘기면 앱이 `String.fromEnvironment`로 값을 읽습니다.
- 스크린샷: 해당 없음 (소스와 압축 파일 확인)

### README에 BaaS 선택·익명 인증·백엔드 설정·확인 방법·실행 절차 절이 있다

- 조작: 이 문서의 백엔드 설정과 실행 절차에 따라 앱을 실행합니다. 위 절차대로 A에서 쓴 글이 B에 뜨는지 확인한 뒤 연결을 끊고 게시해 실패 안내를 확인합니다.
- 기대 결과: Firebase를 선택한 이유, 익명 사용자 식별 방식, 필요한 설정값, SDK 버전, 검증 기기와 실행 명령을 찾을 수 있습니다. 제출 폴더의 캡처 파일명은 각 평가 항목에 적힌 이름과 일치합니다.
- 스크린샷: 해당 없음 (README와 제출 파일명 확인)

**시험 데이터와 결과 (2026-11-28)**

- 두 기기 동기화 시험에서 A의 ‘조용한 곰’이 `MP2-74-동기화-2차`를 게시했습니다. B에서 피드를 당기자 ‘새 글 1개’가 떴고, 눌렀을 때 맨 위에 글이 한 번만 보였습니다. 상세에서도 같은 본문을 확인했습니다. Firestore에서 같은 본문은 1건이었고, 문서의 `nickName`은 `조용한 곰`, `createdAt`은 한국 시각 15:26:45였습니다.
- B의 오프라인 시험에는 `MP2-QA-fb7ded8-S23-retry`를 썼습니다. 비행기 모드를 켜고 Wi-Fi를 끈 뒤 게시하자 실패 안내와 본문이 함께 남았습니다. 저장된 피드와 상세 본문은 읽을 수 있었고 댓글 입력칸은 비활성화됐습니다. Wi-Fi를 켠 직후에는 재시도가 한 번 더 실패했고, 실제 연결이 돌아온 뒤 ‘다시 시도’를 누르자 같은 글이 서버에 한 건 저장됐습니다.

## 화면 구성

| 화면 | 현재 구성 |
| --- | --- |
| 시작 | 익명 인증과 고정 프로필을 준비한 뒤 피드를 엽니다. 처음 실행할 때 네트워크에 연결되지 않으면 다시 시도하라는 안내가 나옵니다. |
| 피드 | 서버에서 최신 글부터 20개씩 불러옵니다. 아래로 당겨 새로고침하면 새 글 알림이 뜹니다. 알림을 누르면 목록 맨 위에 새 글과 구분선이 보입니다. 본문을 누르면 상세 화면이 열리고 댓글 아이콘을 누르면 상세 화면의 댓글 입력창이 열립니다. 하트를 누르면 저장 응답 전에 하트와 개수가 바로 바뀌고, 서버가 거부하면 누르기 전으로 돌아가며 안내가 뜹니다. 연결이 없을 때 누른 하트는 그대로 보이고, 연결되면 마지막으로 누른 상태만 서버에 반영됩니다. 연결이 끊기면 이전에 불러온 글과 오프라인 안내가 보입니다. 다시 연결되면 서버에서 글을 불러옵니다. |
| 글쓰기 | 피드에서 글쓰기 버튼을 눌러 300자까지 쓸 수 있습니다. 쓰던 글을 닫으면 내용을 버릴지 묻습니다. 게시하면 피드 맨 위에 새 글이 보입니다. |
| 상세 | 선택한 글의 전체 본문과 댓글 목록을 봅니다. 연결이 끊기면 저장된 본문만 볼 수 있고 댓글을 읽거나 입력할 수 없습니다. 하트는 피드와 같게 동작하고, 상세에서 누른 좋아요는 피드로 돌아가도 같게 보입니다. 뒤로가기를 누르면 피드로 돌아갑니다. 댓글은 200자까지 보낼 수 있고, 등록하면 입력이 비고 목록 맨 아래에 붙으며 피드의 댓글 수도 바뀝니다. 등록에 실패하거나 10초 안에 답이 없으면 쓴 내용을 그대로 두고 다시 시도할 수 있게 안내하고, 연결이 끊겼으면 오프라인 화면으로 바꿔 입력을 막습니다. 10초가 지난 뒤 늦게 등록된 댓글도 목록과 피드의 댓글 수에 보이고, 같은 내용을 다시 보내도 한 번만 등록됩니다. |
| 글 삭제 | 피드와 상세에서 자기 글의 더보기(⋮)를 누르면 ‘내 글 삭제’가 나옵니다. 확인 창에서 ‘삭제’를 누르면 서버에서 지운 뒤 목록에서 빠지고, 실패하면 확인 창에 안내가 뜹니다. 다른 기기에서 이미 지운 글을 열거나 그 글에 좋아요·댓글·신고를 보내면 ‘삭제된 글이에요’가 뜨고 확인을 누르면 피드로 돌아갑니다. |
| 신고 | 다른 사람의 글에서 더보기(⋮)를 누르면 ‘이 글 신고하기’가 나옵니다. 사유 5개(스팸 · 도배, 욕설 · 혐오, 개인정보 노출, 음란 · 불법, 기타) 중 하나를 고르고 보냅니다. `기타`는 100자까지 내용을 적을 수 있습니다. 서버에 저장된 뒤에만 접수 안내가 뜨고, 실패하거나 10초 안에 답이 없으면 고른 사유를 그대로 두고 다시 시도할 수 있습니다. 같은 글을 다시 신고하면 기존 신고의 사유가 바뀝니다. 신고 원칙은 [`GUIDELINES.md`](GUIDELINES.md)에 있습니다. |

MP1에서는 Galaxy S23 Ultra로 피드에서 상세 화면을 열고 글쓰기 화면에 301자를 붙여 넣어 입력 제한을 확인했습니다. MP2에서는 같은 화면을 실제 Firebase에 연결해 위의 동기화와 작성 실패 시험을 진행했습니다.

## 상호작용 데이터 구조

좋아요·댓글·신고는 Firestore에서 게시글 문서 아래에 저장합니다. 누가 어떤 데이터를 읽을 수 있는지와 그 이유는 [`GUIDELINES.md`](GUIDELINES.md#상호작용-데이터-노출-범위)에 있습니다.

```
posts/{postId}              게시글. likeCount·commentCount를 함께 저장
├── likes/{uid}             좋아요. 누른 사용자의 UID가 문서 ID
├── comments/{commentId}    댓글
└── reports/{uid}           신고. 신고한 사용자의 UID가 문서 ID
deletedPosts/{postId}       삭제한 글의 ID 기록
```

```jsonc
// posts/{postId} — 상호작용으로 바뀌는 필드
{
  "likeCount": 3,                    // 좋아요 수. likes 문서와 같은 작업에서 ±1
  "commentCount": 1,                 // 댓글 수. 새 댓글과 같은 작업에서 +1
  "lastCommentId": "a1b2c3"          // 마지막으로 등록된 댓글 ID. 규칙이 새 댓글을 확인할 때 씀
}

// posts/{postId}/likes/{uid}
{
  "createdAt": "<서버 시각>"          // 누른 시각만 저장. 같은 사용자는 문서 하나
}

// posts/{postId}/comments/{commentId} — commentId는 앱이 만든 요청 ID
{
  "authorId": "<익명 UID>",          // 작성자 구분용. 화면에는 표시하지 않음
  "nickName": "조용한 곰",            // 프로필의 익명 닉네임
  "colorIndex": 4,                   // 아바타 색상 번호(0~7)
  "body": "댓글 본문",                // 200자 이내
  "createdAt": "<서버 시각>"
}

// posts/{postId}/reports/{uid}
{
  "reason": "spam",                  // spam·abuse·privacy·illegal·other
  "detail": null                     // reason이 other일 때만 100자 이내 문자열
}

// deletedPosts/{postId}
{
  "deletedAt": "<서버 시각>"          // 같은 글 ID를 다시 쓰지 못하게 남김
}
```

좋아요와 댓글 수는 문서와 개수를 한 작업으로만 바꿀 수 있어서 개수만 따로 올리거나 같은 사용자가 두 번 누를 수 없습니다. 신고 문서는 신고한 사용자의 UID가 ID라서 같은 글을 다시 신고해도 한 건만 남습니다. 글을 지우면 하위 기록은 서버에 남지만 앱에서는 더 이상 읽거나 쓸 수 없습니다. 자세한 정리 방법은 [게시글 삭제와 하위 기록](docs/post-deletion.md)에 있습니다.

## 저장소에서 개발 검사 실행

아래 절차는 저장소 전체를 내려받아 로컬 에뮬레이터와 테스트 도구를 사용할 때의 명령입니다. 제출 앱은 위 실행 절차대로 Android 기기에서 실행합니다.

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

연결을 기다리던 좋아요를 다시 보낼 때 서버가 거부하거나 그사이 글이 삭제되는 경우는 팀 서버의 규칙과 데이터를 바꿔야 재현할 수 있습니다. 그래서 USB로 연결한 실기기에서 #13과 같은 로컬 데모 에뮬레이터로 확인합니다. 검사는 앱의 Firestore 연결을 끊고 상세에서 하트를 누른 뒤 피드로 나옵니다. `disableNetwork`는 좋아요 트랜잭션을 막지 않아서, 끊긴 동안의 좋아요 저장은 Firestore 저장소가 연결 없음에서 던지는 오류로 대신합니다. 에뮬레이터에서 그 글을 지운 뒤 연결을 다시 잇습니다. 이어서 다른 글의 하트를 누른 채 에뮬레이터 규칙을 쓰기 거부로 바꾸고 연결을 다시 잇습니다. 두 경우 모두 앱이 종료되지 않고 누르기 전 상태와 개수로 돌아가며 안내가 뜨는지, 에뮬레이터의 서버 기록도 화면과 같은지 확인합니다. #13 절차대로 에뮬레이터와 데이터를 준비하고 `adb reverse`를 설정한 뒤 실행 대상과 캡처 폴더만 아래와 같이 바꿉니다.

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

### 서버가 허용하는 읽기와 쓰기

프로필 규칙은 본인 프로필을 만들거나 그 프로필 한 건을 읽는 것만 허용합니다. 프로필 변경, 삭제, 전체 목록 조회는 차단합니다. `users/{uid}`에 `nickName`(문자열), `colorIndex`(0~7 정수), `createdAt`(서버 시각)을 저장합니다. 닉네임은 UID의 UTF-8 FNV-1a 32비트 해시를 사용해 고정된 수식어 30개와 동물 이름 30개 중에서 하나씩 골라 만듭니다. 색은 해시를 8로 나눈 나머지로 정합니다. 닉네임은 겹칠 수 있어 사용자를 구분할 때는 UID를 씁니다.

게시글 규칙(#16)에 따라 인증된 사용자는 목록과 상세를 조회하고 정해진 형식으로 자기 글을 쓸 수 있습니다. 작성자 정보에는 본인 UID와 프로필의 닉네임, 색상을 기록합니다. 처음 게시할 때 작성 시각은 서버 시각이고 좋아요 수와 댓글 수는 모두 0입니다. 본문이 비어 있거나 Unicode 글자 묶음이 300개를 넘으면 게시를 거부합니다. 가족 이모지처럼 여러 문자로 조합된 글자도 Flutter와 같은 Unicode 16 기준으로 셉니다. 인증된 사용자는 기존 게시글의 댓글을 조회할 수 있습니다. 아래 좋아요·댓글 등록에 따른 변경을 빼면 게시글 수정·삭제와 하위 경로 쓰기는 거부합니다.

좋아요 규칙(#18)은 `posts/{postId}/likes/{uid}`에 본인 UID 문서 하나만 허용합니다. 문서는 서버 생성 시각만 담고, 게시글 `likeCount` ±1과 같은 작업으로만 만들고 지웁니다. 문서 없이 개수만 바꾸거나, 이미 누른 좋아요로 다시 올리거나, 개수 외 필드를 함께 바꾸는 요청은 거부합니다. 좋아요 문서는 본인 것만 단건으로 읽을 수 있고, 목록 조회는 누구도 할 수 없습니다. 그래서 다른 사용자에게는 개수만 보이고 누가 눌렀는지는 보이지 않습니다.

댓글 규칙(#20)은 본인 UID와 프로필의 닉네임·색상, 서버 작성 시각으로만 댓글을 만들게 합니다. 본문은 게시글과 같은 Unicode 16 글자 묶음 기준으로 공백만 있는 값과 200자 초과를 거부합니다. 댓글 문서는 게시글 `commentCount` +1, `lastCommentId`(새 댓글 ID)와 같은 작업으로만 만듭니다. 게시글 규칙은 어떤 댓글이 생겼는지 알 수 없어서 이 ID로 같은 작업에 새 댓글 문서가 생겼는지 확인합니다. 댓글 없이 개수만 올리거나, 이미 있는 댓글 ID를 적거나, 같은 ID의 댓글을 다시 쓰는 요청은 거부합니다. 댓글 수정·삭제는 없습니다.

삭제 규칙(#21)은 작성자 본인만 글을 지우게 하고, 같은 작업에서 `deletedPosts/{postId}`에 서버 시각을 남기도록 합니다. 삭제 기록이 있는 ID로는 글을 다시 만들 수 없습니다. 글이 지워지면 댓글·좋아요 조회와 새 좋아요·댓글·신고 저장을 모두 거부합니다.

신고 규칙(#22)은 `posts/{postId}/reports/{uid}`에 본인 UID 문서 하나만 만들거나 덮어쓰게 합니다. `reason`은 정해진 5개 코드 중 하나여야 하고, `detail`은 `other`일 때만 100자 이내로 허용합니다. 자기 글과 없는 글에는 신고할 수 없습니다. 신고 문서는 신고자 본인을 포함해 누구도 앱에서 읽거나 지울 수 없습니다.

</details>

## 더미 데이터 구조

MP1과 메모리 저장소 테스트에 쓰는 게시글 50개와 댓글 83개를 JSON 배열로 저장했습니다. 모두 창작한 내용입니다. 일반 앱은 Firestore에서 글을 읽으며 이 JSON을 서버에 자동으로 올리지 않습니다. 아래는 각 파일에서 항목을 하나씩 꺼낸 예시입니다. `//` 주석은 README에만 붙였습니다.

### 게시글 — `app/assets/dummy/post/posts.json`

최근에 작성한 게시글부터 저장합니다.

```jsonc
{
  "id": "post-01",                           // 게시글 ID
  "authorId": "user-03",                     // 더미 작성자 ID. "user-me"는 MP1 사용자
  "nickName": "졸린 판다",                    // 작성자 닉네임
  "colorIndex": 2,                           // 아바타 색상 번호(0~7)
  "body": "아침에 추워서 니트 입었는데 …",       // 본문. 300자 이내
  "createdAt": "2026-11-04T12:48:00+09:00",  // 작성 시각. +09:00은 한국 시간
  "likeCount": 3,                            // 좋아요 수
  "commentCount": 1,                         // 댓글 수
  "likedByMe": false                         // 현재 사용자의 좋아요 여부(true/false)
}
```

### 댓글 — `app/assets/dummy/comment/comments.json`

먼저 작성한 댓글부터 저장합니다.

```jsonc
{
  "id": "post-50-c1",                        // 댓글 ID
  "postId": "post-50",                       // 댓글이 달린 게시글의 id
  "authorId": "user-11",                     // 더미 작성자 ID. "user-me"는 MP1 사용자
  "nickName": "구름 위 토끼",                  // 작성자 닉네임
  "colorIndex": 2,                           // 아바타 색상 번호(0~7)
  "body": "오늘 비 진짜 왔다갔다 하더라",          // 본문. 200자 이내
  "createdAt": "2026-10-30T13:23:00+09:00"   // 작성 시각. +09:00은 한국 시간
}
```

JSON의 `createdAt`은 고정값입니다. `likedByMe`는 화면 표시용 값이며 Firestore 공용 게시글 문서에는 저장하지 않습니다.

더미 데이터의 `user-me`는 MP1 사용자입니다. 현재 앱은 새 글에 인증된 사용자의 UID, 닉네임, 색상을 기록합니다. 일반 앱은 Firestore에서 게시글과 댓글을 읽고 새 게시글을 저장합니다. 앱을 다시 시작해도 기존 익명 계정과 프로필을 사용하며 서버에서 읽은 글은 서버에 남습니다. 좋아요와 댓글은 서버에 저장합니다.

## 주제 추천 모델과 데이터 출처

팀에서 제공한 주제 분류 모델과 특성 사전은 각각 `app/assets/ml/best.tflite`와 `app/assets/ml/features.json`에 있다. 앱은 사전으로 본문을 8,192칸 벡터로 변환하고 기기에서 8개 주제의 점수를 계산한다. [모델 도입 기록](https://github.com/flutter-minifeed/mini-feed/issues/26) · [전처리·추천 규칙](https://github.com/flutter-minifeed/mini-feed/pull/61)

팀의 배포 범위는 모델과 사전이다. AI Hub 원본 학습 데이터는 저장소·앱·제출물에 넣지 않는다. 원본 데이터셋의 정식 명칭과 개별 이용 조건은 팀 기술 보고서 및 원출처와 대조할 항목으로 남아 있다. [팀 기술 보고서 3장](https://app.notion.com/p/4068d812628a8074a861e5f0f965dd96) · [출처 검증 기준](https://github.com/flutter-minifeed/mini-feed/issues/29)
