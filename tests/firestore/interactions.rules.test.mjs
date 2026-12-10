import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, beforeEach, test } from 'node:test';
import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import {
  collection, collectionGroup, deleteDoc, doc, getDoc, getDocs, increment,
  serverTimestamp, setDoc, Timestamp, updateDoc, writeBatch,
} from 'firebase/firestore';

let env;
const author = 'writer';
const reader = 'reader-a';
const anotherReader = 'reader-b';
const postId = 'interaction-post';
const postPath = 'posts/' + postId;
const readerProfile = { nickName: '밤산책 고양이', colorIndex: 4 };
const anotherProfile = { nickName: '새벽 펭귄', colorIndex: 2 };
const storedComment = '댓글 본문';
const storedReport = { reason: 'spam', detail: null };

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-minifeed-auth',
    firestore: { rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8') },
  });
});

after(async () => env?.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const db = context.firestore();
    const createdAt = Timestamp.fromMillis(1000);
    const batch = writeBatch(db);
    batch.set(doc(db, 'users', reader), { ...readerProfile, createdAt });
    batch.set(doc(db, 'users', anotherReader), { ...anotherProfile, createdAt });
    batch.set(doc(db, postPath), {
      authorId: author, nickName: '느긋한 곰', colorIndex: 1, body: '상호작용 검증용 글',
      createdAt, likeCount: 1, commentCount: 1, lastCommentId: 'first-comment',
    });
    batch.set(doc(db, postPath, 'likes', reader), { createdAt });
    batch.set(doc(db, postPath, 'comments', 'first-comment'), {
      authorId: reader, ...readerProfile, body: storedComment, createdAt,
    });
    batch.set(doc(db, postPath, 'reports', reader), storedReport);
    await batch.commit();
  });
});

function asUser(uid) {
  return env.authenticatedContext(uid, {
    firebase: { sign_in_provider: 'anonymous' },
  }).firestore();
}

function deletePostByAuthor() {
  const db = asUser(author);
  const batch = writeBatch(db);
  batch.delete(doc(db, postPath));
  batch.set(doc(db, 'deletedPosts', postId), { deletedAt: serverTimestamp() });
  return assertSucceeds(batch.commit());
}

test('좋아요 문서를 그대로 두고 likeCount만 1 내리면 거부된다', async () => {
  // given
  const db = asUser(reader);
  const post = doc(db, postPath);

  // when
  const request = updateDoc(post, { likeCount: increment(-1) });

  // then
  await assertFails(request);
  assert.equal((await getDoc(post)).data().likeCount, 1);
});

test('likeCount를 내리지 않고 기존 본인 좋아요 문서만 삭제하면 거부된다', async () => {
  // given
  const db = asUser(reader);
  const like = doc(db, postPath, 'likes', reader);

  // when
  const request = deleteDoc(like);

  // then
  await assertFails(request);
  assert.equal((await getDoc(like)).exists(), true);
});

test('다른 로그인 사용자는 글의 개수와 댓글 한 건을 읽을 수 있다', async () => {
  // given
  const db = asUser(anotherReader);

  // when
  const [post, comment] = await Promise.all([
    getDoc(doc(db, postPath)),
    getDoc(doc(db, postPath, 'comments', 'first-comment')),
  ]);

  // then
  assert.equal(post.data().likeCount, 1);
  assert.equal(post.data().commentCount, 1);
  assert.equal(comment.data().body, storedComment);
});

test('다른 사용자의 기존 신고 사유를 덮어쓸 수 없다', async () => {
  // given
  const db = asUser(anotherReader);
  const report = doc(db, postPath, 'reports', reader);

  // when
  const request = updateDoc(report, { reason: 'abuse' });

  // then
  await assertFails(request);
  await env.withSecurityRulesDisabled(async context => {
    const saved = await getDoc(doc(context.firestore(), report.path));
    assert.deepEqual(saved.data(), storedReport);
  });
});

test('다른 로그인 사용자는 게시글의 신고 목록을 읽을 수 없다', async () => {
  // given
  const db = asUser(anotherReader);

  // when
  const request = getDocs(collection(db, postPath, 'reports'));

  // then
  await assertFails(request);
});

for (const name of ['likes', 'reports']) {
  test('다른 로그인 사용자의 전체 ' + name + ' 컬렉션 그룹 조회는 거부된다', async () => {
    // given
    const db = asUser(anotherReader);

    // when
    const request = getDocs(collectionGroup(db, name));

    // then
    await assertFails(request);
  });
}

test('글이 삭제되면 본인 좋아요와 likeCount를 같이 쓰는 요청도 거부된다', async () => {
  // given
  await deletePostByAuthor();
  const db = asUser(anotherReader);
  const batch = writeBatch(db);
  batch.set(doc(db, postPath, 'likes', anotherReader), { createdAt: serverTimestamp() });
  batch.update(doc(db, postPath), { likeCount: increment(1) });

  // when
  const request = batch.commit();

  // then
  await assertFails(request);
});

test('글이 삭제되면 본인 댓글과 commentCount를 같이 쓰는 요청도 거부된다', async () => {
  // given
  await deletePostByAuthor();
  const db = asUser(anotherReader);
  const commentId = 'new-comment';
  const batch = writeBatch(db);
  batch.set(doc(db, postPath, 'comments', commentId), {
    authorId: anotherReader, ...anotherProfile, body: '새 댓글', createdAt: serverTimestamp(),
  });
  batch.update(doc(db, postPath), { commentCount: increment(1), lastCommentId: commentId });

  // when
  const request = batch.commit();

  // then
  await assertFails(request);
});

test('글이 삭제되면 본인 UID로 유효한 새 신고를 만드는 요청도 거부된다', async () => {
  // given
  await deletePostByAuthor();
  const db = asUser(anotherReader);

  // when
  const request = setDoc(doc(db, postPath, 'reports', anotherReader), storedReport);

  // then
  await assertFails(request);
});
