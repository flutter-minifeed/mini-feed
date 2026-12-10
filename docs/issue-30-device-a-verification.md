# #30 기기 A 실기기 검사

- 담당 sxngwxn · 2026-12-11
- Galaxy Note10 5G (SM-N971N) · Android 12 / API 31 · USB
- 앱 소스 기준 main `2b5aa966808c1cc4547d5670c5932ca2adc5a15d`
- 디버그 통합 검사 앱, 로컬 Firebase Auth·Firestore, 합성 게시글·댓글
- 각 검사는 Firebase 연결과 테스트 데이터를 준비한 뒤 실행했다.

| 검사 | 결과 | 화면 |
| --- | --- | --- |
| 오프라인 피드·상세와 재연결 | 통과. 기존 피드와 본문, 오프라인 안내를 확인했다. 오프라인에서 댓글 조회와 입력이 제한됐고, 재연결 후 댓글 조회와 입력이 복구됐다. | [오프라인 피드](screenshots/issue-30/device-a/offline-feed.png) |
| 오프라인 좋아요 복구 | 통과. 대기 중 글이 삭제되면 피드에서 카드가 제거됐다. 서버가 좋아요 쓰기를 거부하면 하트와 개수가 복원되고 안내가 표시됐다. | [쓰기 거부 후 복구](screenshots/issue-30/device-a/like-rejected.png) |
| 댓글 지연·쓰기 거부 | 통과. 10초 지연 후 늦게 저장된 댓글이 반영되고 새 초안은 유지됐다. 쓰기가 거부되면 실패 안내와 입력이 유지됐다. 처음 실행은 기기 잠금으로 중단됐으며 잠금 해제 후 재실행했다. | [댓글 실패 안내](screenshots/issue-30/device-a/comment-denied.png) |

[검사 로그 발췌](screenshots/issue-30/device-a/verification-log.txt)

## 아직 확인할 항목

- Wi-Fi와 글 50개 조건의 첫 피드 표시 T53 5회
- 좋아요·댓글 화면 반영 T55 각각 10회
- 팀 Firebase에 연결된 두 실기기의 새 글 동기화와 화면 대조 T54
- 신규 설치·익명 로그인, 한글 직접 입력과 화면 잘림 등 나머지 공통 기능
