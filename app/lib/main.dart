import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'repository/comment/firestore_comment_repository.dart';
import 'repository/like/firestore_like_repository.dart';
import 'repository/post/firestore_post_repository.dart';
import 'repository/report/firestore_report_repository.dart';
import 'repository/repository_scope.dart';
import 'screens/feed_screen.dart';
import 'screens/session_gate.dart';
import 'service/auth/firebase_auth_service.dart';
import 'theme/app_theme.dart';
import 'viewmodels/comment_scope.dart';
import 'viewmodels/comment_view_model.dart';
import 'viewmodels/like_scope.dart';
import 'viewmodels/like_view_model.dart';
import 'viewmodels/write_view_model.dart';

//앱 실행
// 저장소는 여기서 한 번만 만들고 RepositoryScope로 모든 화면에 공유한다.
Future<void> main() async {
  // Firebase·플랫폼 플러그인을 사용하기 전에 Flutter 엔진을 준비한다.
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
  runApp(
    SessionGate(
      authService: FirebaseAuthService(),
      buildSession: (author) async {
        final firestore = FirebaseFirestore.instance;
        final postRepository = FirestorePostRepository(
          firestore: firestore,
          currentUser: author,
        );
        // 좋아요 뷰모델은 피드·상세가 함께 쓰므로 세션마다 하나만 만든다(#18).
        final likeViewModel = LikeViewModelImpl(
          repository: FirestoreLikeRepository(
            firestore: firestore,
            userId: author.id,
          ),
        );
        final commentRepository = FirestoreCommentRepository(
          firestore: firestore,
        );
        final commentViewModel = CommentViewModelImpl(
          repository: commentRepository,
          author: author,
        );
        return RepositoryScope(
          postRepository: postRepository,
          commentRepository: commentRepository,
          reportRepository: FirestoreReportRepository(
            firestore: firestore,
            auth: FirebaseAuth.instance,
          ),
          child: LikeScope(
            viewModel: likeViewModel,
            child: CommentScope(
              viewModel: commentViewModel,
              child: MyApp(
                createWriteViewModel: () =>
                    WriteViewModelImpl(repository: postRepository),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.createWriteViewModel});

  final WriteViewModel Function() createWriteViewModel;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '미니피드',
      theme: appTheme,
      home: FeedScreen(createWriteViewModel: createWriteViewModel),
    );
  }
}
