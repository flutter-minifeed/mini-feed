
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { after, before, beforeEach, test } from 'node:test';
import {
  assertFails, assertSucceeds, initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection, deleteDoc, disableNetwork, doc, enableNetwork, getDoc, getDocs, setDoc,
  serverTimestamp, writeBatch,
} from 'firebase/firestore';

let env;
const reporter = 'reporter-a';
const author = 'author-b';

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-minifeed-auth',
    firestore: { rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8') },
  });
});
after(async () => { await env?.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'posts/example'), { authorId: author });
    await setDoc(doc(db, 'posts/second'), { authorId: author });
  });
});

const client = (uid = reporter) => env.authenticatedContext(uid).firestore();
const report = (db, uid = reporter, postId = 'example') => doc(db, 'posts', postId, 'reports', uid);
const data = (reason = 'spam', detail = null) => ({ reason, detail });

async function savedReports(postId = 'example') {
  let reports;
  await env.withSecurityRulesDisabled(async (context) => {
    const docs = await getDocs(collection(context.firestore(), 'posts', postId, 'reports'));
    reports = docs.docs.map((snapshot) => snapshot.data());
  });
  return reports;
}

test('타인 글에 정상 사유로 신고하면 저장된다', async () => {
  // given
  const ref = report(client());
  // when
  await assertSucceeds(setDoc(ref, data()));
  // then
  assert.deepEqual(await savedReports(), [data()]);
});

test('같은 글을 재신고하면 한 건을 유지하고 이전 기타 입력이 사라진다', async () => {
  // given
  const ref = report(client());
  await assertSucceeds(setDoc(ref, data('other', '추가 사유')));
  // when
  await assertSucceeds(setDoc(ref, data('abuse')));
  // then
  assert.deepEqual(await savedReports(), [data('abuse')]);
});

test('연결이 끊긴 뒤 다시 보내도 저장된 신고는 최종 사유 한 건이다', async () => {
  // given
  const db = client();
  const ref = report(db);
  await disableNetwork(db);
  // when
  const first = setDoc(ref, data('other', '먼저 요청한 신고'));
  const retry = setDoc(ref, data('illegal'));
  const acknowledged = Promise.all([first, retry]);
  await enableNetwork(db);
  await acknowledged;
  // then
  assert.deepEqual(await savedReports(), [data('illegal')]);
});

test('같은 계정이 같은 사유로 다른 글을 신고하면 별도로 저장된다', async () => {
  // given
  const db = client();
  await assertSucceeds(setDoc(report(db), data()));
  // when
  await assertSucceeds(setDoc(report(db, reporter, 'second'), data()));
  // then
  assert.deepEqual(await savedReports(), [data()]);
  assert.deepEqual(await savedReports('second'), [data()]);
});

test('다른 계정도 같은 글에 독립적으로 신고할 수 있다', async () => {
  // given
  await assertSucceeds(setDoc(report(client()), data()));
  const another = 'reporter-c';
  // when
  await assertSucceeds(setDoc(report(client(another), another), data('privacy')));
  // then
  assert.equal((await savedReports()).length, 2);
});

for (const reason of ['spam', 'abuse', 'privacy', 'illegal', 'other']) {
  test('허용된 사유 ' + reason + '를 기타 입력 없이 저장한다', async () => {
    // given
    const ref = report(client());
    // when
    const request = setDoc(ref, data(reason));
    // then
    await assertSucceeds(request);
  });
}

for (const length of [100, 101]) {
  test('기타 결합문자 ' + length + '자 경계를 검사한다', async () => {
    // given
    const ref = report(client());
    const detail = '가'.repeat(length - 2) + '\u1100\u1161' + '👨‍👩‍👧‍👦';
    // when
    const request = setDoc(ref, data('other', detail));
    // then
    await (length === 100 ? assertSucceeds : assertFails)(request);
  });
}

for (const [label, invalid] of [
  ['미등록 사유', data('unknown')],
  ['기타 외 상세 입력', data('spam', '설명')],
  ['숫자 타입 상세 입력', data('other', 10)],
  ['누락 필드', { reason: 'spam' }],
  ['임의 추가 필드', { ...data(), state: 'done' }],
]) {
  test(label + ' 요청은 거부된다', async () => {
    // given
    const ref = report(client());
    // when
    const request = setDoc(ref, invalid);
    // then
    await assertFails(request);
  });
}

test('로그인하지 않으면 신고할 수 없다', async () => {
  // given
  const ref = report(env.unauthenticatedContext().firestore());
  // when
  const request = setDoc(ref, data());
  // then
  await assertFails(request);
});

test('유효한 신고의 문서 ID를 다른 UID로 바꾸면 거부된다', async () => {
  // given
  const ref = report(client(), 'not-me');
  // when
  const request = setDoc(ref, data());
  // then
  await assertFails(request);
});

test('본인 글에 본인 UID로 신고할 수 없다', async () => {
  // given
  const ref = report(client(author), author);
  // when
  const request = setDoc(ref, data());
  // then
  await assertFails(request);
});

test('없는 글에는 신고할 수 없다', async () => {
  // given
  const ref = report(client(), reporter, 'missing');
  // when
  const request = setDoc(ref, data());
  // then
  await assertFails(request);
});

test('같은 요청에서 글 삭제와 신고를 함께 저장할 수 없다', async () => {
  // given
  const db = client(author);
  const post = doc(db, 'posts/example');
  const marker = doc(db, 'deletedPosts/example');
  const batch = writeBatch(db);
  batch.delete(post);
  batch.set(marker, { deletedAt: serverTimestamp() });
  batch.set(report(db, author), data());

  // when
  await assertFails(batch.commit());

  // then
  assert.equal((await getDoc(post)).exists(), true);
  assert.deepEqual(await savedReports(), []);
  await env.withSecurityRulesDisabled(async (context) => {
    assert.equal((await getDoc(doc(context.firestore(), marker.path))).exists(), false);
  });
});

test('부모 글이 삭제된 뒤 남은 신고는 변경할 수 없다', async () => {
  // given
  const ref = report(client());
  await assertSucceeds(setDoc(ref, data()));
  await env.withSecurityRulesDisabled(async (context) => {
    await deleteDoc(doc(context.firestore(), 'posts/example'));
  });
  // when
  const request = setDoc(ref, data('abuse'));
  // then
  await assertFails(request);
  assert.deepEqual(await savedReports(), [data()]);
});

for (const uid of [reporter, author, 'other-user']) {
  test(uid + ' 계정은 신고 문서를 읽을 수 없다', async () => {
    // given
    await assertSucceeds(setDoc(report(client()), data()));
    // when
    const request = getDoc(report(client(uid)));
    // then
    await assertFails(request);
  });
}

test('신고자는 신고 목록을 읽을 수 없다', async () => {
  // given
  const db = client();
  await assertSucceeds(setDoc(report(db), data()));
  // when
  const request = getDocs(collection(db, 'posts/example/reports'));
  // then
  await assertFails(request);
});

test('신고자는 신고를 삭제할 수 없다', async () => {
  // given
  const ref = report(client());
  await assertSucceeds(setDoc(ref, data()));
  // when
  const request = deleteDoc(ref);
  // then
  await assertFails(request);
});
