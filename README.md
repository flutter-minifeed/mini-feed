# Mini Feed · MP3 상호작용과 신고

Mini Feed는 익명으로 글을 쓰고 좋아요와 댓글을 주고받는 Android 앱입니다. MP3에서는 한 기기에서 누른 좋아요와 작성한 댓글이 다른 기기에도 반영되는지 확인합니다. 신고는 앱의 접수 안내와 서버에 저장된 사유를 대조합니다.

## 실제 검증 결과

2026년 12월 11일, `1790440`에서 빌드한 앱을 Galaxy S25 Ultra(Android 17 / API 37, 무선 ADB)와 Pixel 9 에뮬레이터(Android 16 / API 36)에 설치했습니다. 두 기기는 온라인 상태에서 같은 팀 Firebase에 별도의 익명 계정으로 접속했습니다. 검증에 사용한 `app/`은 #120 병합 커밋 `4231111`의 앱 소스와 동일합니다.

| 항목 | 두 기기에서 한 조작 | 앱 화면과 팀 Firestore에서 확인한 값 |
| --- | --- | --- |
| 좋아요 | A(S25 Ultra)가 `mp3-119-1211-01`을 게시하고 하트를 한 번 눌렀습니다. B(에뮬레이터)에서 피드를 새로고침하고 같은 글을 열었습니다. | 양쪽에서 좋아요 1개를 확인했습니다. A의 하트는 채워졌고 B의 하트는 비어 있었습니다. 서버의 `likeCount`는 1이고 좋아요 문서도 1건이었습니다. |
| 댓글 | B가 `MP3-119-02`를 보냈습니다. A에서 피드를 새로고침하고 같은 글의 상세를 다시 열었습니다. | 양쪽에서 같은 댓글 본문과 익명 닉네임을 확인했습니다. 서버의 `commentCount`는 1이고 댓글 문서도 1건이었습니다. |
| 신고 | B가 A의 글에서 ‘스팸 · 도배’를 선택해 전송했습니다. | ‘신고가 접수됐어요’ 안내가 표시됐습니다. 같은 글의 `reports`에 `reason = "spam"`, `detail = null`인 신고 문서가 1건 저장됐습니다. |

팀 Firestore에는 12월 11일 10:09 KST에 `1790440`의 규칙을 배포했습니다. 배포 전 에뮬레이터 규칙 테스트 182개가 통과했고, 배포 후 서버의 활성 규칙이 해당 커밋과 일치하는 것을 확인했습니다. [#119 배포·검증 기록](https://github.com/flutter-minifeed/mini-feed/issues/119#issuecomment-7608994294)

## 기능과 화면

| 화면 | 할 수 있는 일 |
| --- | --- |
| 시작·피드 | 익명 계정과 프로필을 준비한 뒤 최신 글부터 20개씩 읽습니다. 아래로 당겨 새로고침하고 ‘새 글’ 알림을 누르면 새로 올라온 글이 표시됩니다. |
| 글쓰기 | 300자 이내의 본문을 작성하고 주제 태그를 선택해 게시합니다. 작성 중 닫으면 초안을 버릴지 확인합니다. |
| 게시글 상세 | 본문을 누르면 글 전체가 열립니다. 댓글 아이콘을 누르면 바로 댓글을 입력할 수 있습니다. 피드와 상세에서 좋아요를 설정·취소하고, 상세에서는 댓글을 오래된 순서대로 읽거나 작성합니다. |
| 더보기 | 본인 글은 삭제할 수 있습니다. 다른 사람의 글에서는 신고 사유를 골라 보냅니다. 상세를 보는 동안 원글이 삭제되면 안내를 확인한 뒤 피드로 돌아갑니다. |

## 백엔드 설정

Firebase Authentication으로 기기마다 익명 사용자를 구분하고, Cloud Firestore에 두 기기가 함께 읽는 글과 상호작용을 저장합니다. 앱은 이메일·전화번호를 받지 않습니다. 첫 실행에는 인터넷 연결이 필요하며 이후 앱을 닫았다 다시 열어도 기존 익명 계정과 닉네임을 사용합니다.

**빌드 확인에는 Firebase 설정이 필요하지 않습니다.** 익명 로그인과 두 기기의 동기화, 신고 저장을 확인하려면 두 기기에 같은 Firebase 프로젝트의 설정을 전달합니다. 제출물에는 빈 `.env.example`만 포함하며, 앱은 빌드 시 전달받은 값으로 `FirebaseOptions`를 구성합니다.

1. Firebase 콘솔에서 검증에 사용할 프로젝트를 선택합니다. 새 프로젝트라면 Android 앱을 패키지 이름 `com.minifeed`로 등록합니다.
2. 새 프로젝트에서는 Authentication의 로그인 방법에서 익명 로그인을 켭니다. Cloud Firestore에 기본 데이터베이스 `(default)`를 만들고 규칙 탭에 ZIP 루트의 `firestore.rules`를 게시합니다.
3. **프로젝트 설정 → 내 앱 → com.minifeed**에서 Android 설정 파일을 받아 아래 표의 값을 확인합니다. 설정 파일을 앱 폴더에 복사할 필요는 없습니다.
4. README가 있는 루트의 `.env.example`을 같은 폴더에 `.env`로 복사하고 값을 채웁니다. 기존 설정이 있으면 같은 프로젝트의 값인지 확인합니다. 실제 설정 파일은 제출하거나 Git에 올리지 않습니다.

| 환경 변수 | Android 설정 파일에서 확인할 값 |
| --- | --- |
| `FIREBASE_API_KEY` | `com.minifeed` 클라이언트의 `api_key[].current_key` |
| `FIREBASE_APP_ID` | 같은 클라이언트의 `client_info.mobilesdk_app_id` |
| `FIREBASE_MESSAGING_SENDER_ID` | `project_info.project_number` |
| `FIREBASE_PROJECT_ID` | `project_info.project_id` |
| `FIREBASE_STORAGE_BUCKET` | `project_info.storage_bucket` (선택) |

## 실행 절차

Flutter 3.47.5 stable / Dart 3.13.4, Android 8.0(API 26) 이상을 사용합니다. 실기기는 개발자 옵션에서 USB 또는 무선 디버깅을 허용합니다. 저장소나 제출 ZIP을 푼 폴더에서 다음 명령을 실행합니다.

```bash
flutter --version
flutter doctor
cd app
flutter pub get --enforce-lockfile
```

**빌드만 확인할 때**는 위 명령에 이어 `app/`에서 다음 명령을 실행합니다. 이 APK는 Firebase 설정이 없어 실행 시 ‘앱을 시작할 수 없어요’ 안내가 표시됩니다.

```bash
flutter build apk --debug --no-pub
```

**실제 기능을 확인할 때**는 위의 백엔드 설정을 마친 뒤 `app/`에서 다음 명령을 실행합니다. 설정은 빌드 시 적용되므로 `.env` 값을 바꿨다면 앱을 종료한 뒤 다시 실행합니다.

```bash
flutter devices
flutter run -d <기기_ID> --dart-define-from-file=../.env
```

`<기기_ID>`에는 `flutter devices`에 표시된 값을 넣습니다. 다른 터미널도 같은 `app/` 폴더에서 열고 두 번째 기기의 ID로 마지막 명령을 실행합니다. 두 기기 모두 별도의 로그인 입력 없이 피드가 열리면 준비가 끝납니다. 12월 11일 두 기기 검증에는 Galaxy S25 Ultra(Android 17 / API 37)와 Pixel 9 에뮬레이터(Android 16 / API 36)를 사용했습니다.

## 확인 방법

**A는 글 작성자, B는 다른 익명 사용자**입니다. A에서 구분하기 쉬운 시험 글 하나를 새로 올립니다. B에서 피드를 아래로 당기고 ‘새 글’을 눌러 같은 본문을 엽니다. 아래 절차는 그 글의 좋아요와 댓글이 각각 0개인 상태에서 시작합니다. 서버 기록은 권한이 있는 담당자가 Firebase 콘솔의 **Firestore Database → 데이터 → posts → 해당 글 문서**에서 확인합니다.

### 좋아요 동기화·중복 방지

- 조작: 좋아요가 0개인 시험 글에서 A가 하트를 켜고, 끄고, 다시 켭니다. 각 단계에서 저장이 끝나면 B가 피드를 새로고침하고 같은 글의 상세를 다시 엽니다. B는 하트를 누르지 않습니다.
- 기대 결과: 두 기기의 좋아요 수가 모두 `0 → 1 → 0 → 1`로 바뀝니다. 마지막에는 A의 하트만 채워지고 해당 글의 `likes`에 A의 문서가 한 건만 남습니다.
- 스크린샷: 01_like_A.png, 02_like_B.png

### 댓글 작성·목록

- 조작: 댓글이 0개인 같은 글에서 B가 `MP3-119-02`를 한 번 보냅니다. A에서 피드를 새로고침하고 같은 상세를 다시 엽니다.
- 기대 결과: B의 입력칸이 비고 댓글 한 행이 추가됩니다. A와 B에서 댓글 본문·익명 닉네임·개수가 같고, 서버의 `commentCount`와 댓글 문서 수도 1입니다. 공백만 입력하거나 200자를 초과하면 전송 버튼이 비활성화됩니다.
- 스크린샷: 03_comment_B.png, 04_comment_A.png

### 신고 사유 서버 기록

- 조작: 온라인 상태에서 B가 아직 신고하지 않은 A의 글을 엽니다. **더보기 → 이 글 신고하기 → 스팸 · 도배 → 신고하기**를 누르고 콘솔에서 같은 글의 `reports`를 엽니다.
- 기대 결과: 사유를 고르기 전에는 버튼이 비활성화됩니다. 저장되면 ‘신고가 접수됐어요’가 뜨고 서버에 `reason = "spam"`, `detail = null`인 문서가 한 건 생깁니다. 같은 계정이 사유를 바꿔 다시 신고하면 기존 문서가 갱신됩니다.
- 스크린샷: 05_report_reason.png, 06_report_received.png, 07_report_firestore.png

### 가이드라인 일치

- 조작: `GUIDELINES.md`의 금지 콘텐츠·신고 처리·상호작용 데이터 노출 범위를 읽습니다. 제출 ZIP에 빈 `.env.example`이 있고 실제 `.env`, `google-services.json`, 서비스 계정 키와 서명 키가 빠져 있는지 확인합니다.
- 기대 결과: 가이드라인의 금지 콘텐츠가 앱의 신고 사유와 대응합니다. 신고는 저장 후 접수되며, 앱에서는 다른 사람의 좋아요 목록이나 신고자의 신원·사유를 볼 수 없습니다. ZIP에는 실제 API 키, 관리자 인증 정보와 서명 키가 없습니다.
- 스크린샷: 05_report_reason.png, 06_report_received.png, 07_report_firestore.png

### 앱 입력과 캡처의 개인정보

- 조작: 앱에 입력한 시험 문구와 제출 캡처를 원본 크기로 읽습니다. 기기 알림, 콘솔의 계정 표시와 신고자 식별자도 확인합니다.
- 기대 결과: 앱 입력과 캡처에 실명·연락처·계정 이메일 등 실제 개인정보가 없고 익명 닉네임과 시험 문구만 보입니다. 콘솔 화면은 신고자 UID를 가린 상태에서도 `reports`와 신고 사유를 읽을 수 있습니다.
- 스크린샷: 04_comment_A.png, 07_report_firestore.png

### README 실행 절차·확인 방법

- 조작: Flutter 3.47.5 / Dart 3.13.4 환경에서 위의 **실행 절차**를 따릅니다. 같은 Firebase 프로젝트에 연결한 Android 기기 두 대에서 서로 다른 익명 계정으로 피드를 열고 좋아요·댓글·신고를 차례로 확인합니다.
- 기대 결과: 양쪽에서 피드가 열리고, 각 조작의 기대값을 실제 화면과 서버 기록에 대조할 수 있습니다.
- 스크린샷: 01_like_A.png, 02_like_B.png, 06_report_received.png

### 연결이 끊기거나 저장이 늦을 때

| 상황 | 화면에서 확인할 동작 |
| --- | --- |
| 좋아요 저장 대기 | 하트는 먼저 바뀝니다. 오프라인에서 선택을 바꾸면 재연결 후 마지막 선택을 반영합니다. 쓰기가 거부되면 하트와 개수가 복구됩니다. |
| 댓글 전송 실패·10초 지연 | 실패 안내와 입력한 본문이 남습니다. 같은 요청이 늦게 저장되거나 재시도돼도 댓글은 한 건이어야 합니다. 원글이 삭제되면 삭제 안내 후 피드로 돌아갑니다. |
| 신고 거부·10초 지연 | 고른 사유와 입력 내용이 남습니다. 접수 안내는 서버 저장을 확인한 뒤에 표시됩니다. 지연 중에 고친 새 초안은 앞선 요청이 늦게 성공해도 유지됩니다. |

시험 데이터: 게시글 `mp3-119-1211-01`, 댓글 `MP3-119-02`, 신고 사유 ‘스팸 · 도배’.

네트워크: 위 실서버 검증은 두 기기 모두 온라인, 비행기 모드 해제 상태에서 진행했습니다. 연결 실패 절차는 해당 조작에서만 연결을 끕니다.

## 상호작용 데이터와 공개 범위

아래 경로는 모두 `posts/{postId}` 아래에 있습니다. `uid`는 Firebase가 발급한 익명 사용자 ID입니다.

| 기록 | 저장 방식 | 앱에서 볼 수 있는 범위 |
| --- | --- | --- |
| 좋아요 `likes/{uid}` | 본인 문서 생성·삭제와 글의 `likeCount` 변경을 한 작업으로 처리합니다. | 개수는 공개됩니다. 각 사용자는 자기 하트 상태만 조회할 수 있습니다. |
| 댓글 `comments/{commentId}` | 요청 ID로 문서를 만들고 글의 `commentCount`와 `lastCommentId`를 함께 갱신합니다. | 로그인한 사용자는 댓글 본문, 익명 닉네임, 색과 작성 시각을 볼 수 있습니다. 화면에 UID는 표시하지 않습니다. |
| 신고 `reports/{uid}` | 신고자별 한 문서에 `reason`과 `detail`을 저장합니다. 기타 사유의 설명은 선택 입력이며 최대 100자입니다. | 운영자가 서버 기록을 검토합니다. 앱에서는 신고자 본인과 글 작성자 모두 신고 문서를 조회할 수 없습니다. |

`GUIDELINES.md`에는 스팸·도배, 욕설·혐오, 개인정보 노출, 음란·불법, 기타 피해 행위의 기준이 있습니다. 좋아요를 누른 사람의 목록은 익명 활동 추적을 막기 위해 비공개이며, 신고자의 신원과 신고 사유도 글 작성자에게 공개하지 않습니다.

## 제출용 스크린샷

아래 7장은 위 실서버 재검증에서 촬영한 화면입니다. 앱 캡처에서는 상태 표시줄의 알림 아이콘을 가렸고, Firestore 캡처에서는 신고자 UID를 가렸습니다. 7장 모두 PNG이며 장당 2MB 이하입니다.

| 파일 | 화면에서 확인한 내용 |
| --- | --- |
| [01_like_A.png](screenshots/01_like_A.png) | S25 Ultra에서 시험 글과 채워진 하트, 좋아요 1개 |
| [02_like_B.png](screenshots/02_like_B.png) | 에뮬레이터에서 같은 글과 빈 하트, 좋아요 1개 |
| [03_comment_B.png](screenshots/03_comment_B.png) | 에뮬레이터에서 댓글 `MP3-119-02`와 댓글 수 1 |
| [04_comment_A.png](screenshots/04_comment_A.png) | S25 Ultra에서 새로고침 후 같은 댓글·익명 닉네임과 댓글 수 1 |
| [05_report_reason.png](screenshots/05_report_reason.png) | ‘스팸 · 도배’ 선택과 활성화된 ‘신고하기’ 버튼 |
| [06_report_received.png](screenshots/06_report_received.png) | 같은 글의 신고 접수 안내 |
| [07_report_firestore.png](screenshots/07_report_firestore.png) | 같은 글의 `reports` 문서 1건과 `reason = "spam"` |

## 제출 ZIP 구조

다음은 캡처 7장을 포함한 ZIP의 예시입니다. 압축 파일을 열면 `README.md`와 `app/`가 바로 보여야 합니다.

```text
MiniFeed-MP3.zip
├── README.md                 # 기능, 설정, 실행 명령, 확인 방법
├── GUIDELINES.md             # 금지 콘텐츠, 신고 처리, 기록 공개 범위
├── .env.example              # Firebase 설정 키 이름과 빈 값
├── firestore.rules           # 재현에 필요한 Firestore 보안 규칙
├── app/                      # 검증에 사용한 Flutter 프로젝트
│   ├── pubspec.yaml          # 의존성과 앱에 포함할 리소스 선언
│   ├── pubspec.lock          # 검증한 의존성 버전
│   ├── lib/                  # 앱 코드
│   ├── android/              # Android 빌드 설정
│   ├── assets/               # 앱 실행에 필요한 글꼴·모델 등
│   └── …                     # 그 밖의 버전 관리 대상 앱 소스와 테스트
└── screenshots/
    ├── 01_like_A.png
    ├── 02_like_B.png
    ├── 03_comment_B.png
    ├── 04_comment_A.png
    ├── 05_report_reason.png
    ├── 06_report_received.png
    └── 07_report_firestore.png
```

과제의 필수 항목은 `app/`, `README.md`, `GUIDELINES.md`, `screenshots/`입니다. 빈 `.env.example`과 `firestore.rules`도 포함합니다. 실제 `.env`, `google-services.json`, 서비스 계정 키, 서명 키와 설치·빌드 산출물(`node_modules/`, `build/`, `.gradle/`, `.dart_tool/`, `Pods/`, `DerivedData/`)은 제외합니다. 실행에 필요한 리소스는 `app/assets/`에 두고, Base64로 변환한 대용량 파일은 넣지 않습니다. 선택 제출물인 `prompts_log.md`는 이번 ZIP에서 제외하며, 팀 내부 기록인 `docs/`와 `ai_logs/`도 제출하지 않습니다.
