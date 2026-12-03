"""독립 Android 테스트 앱에서 #29의 실제 모델을 실행하고 결과를 보존한다."""
import argparse
import base64
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
from uuid import uuid4
import zipfile

from compare import verify

HERE = Path(__file__).resolve().parent
PACKAGE = "com.minifeed.verifyai"


def output(*cmd):
    return subprocess.check_output(cmd, encoding="utf-8", errors="replace").strip()


def build(commit, workspace):
    archive = subprocess.check_output(["git", "archive", "--format=zip", commit, "app"])
    with zipfile.ZipFile(io.BytesIO(archive)) as bundle:
        bundle.extractall(workspace)
    app = workspace / "app"
    if not (app / "integration_test/issue29_fixture.dart").exists():
        raise ValueError("선택한 커밋에 #29 고정 입력이 없습니다. --ref를 확인하세요.")
    gradle = app / "android/app/build.gradle.kts"
    src = gradle.read_text(encoding="utf-8")
    declaration = 'applicationId = "com.minifeed"'
    if src.count(declaration) != 1:
        raise ValueError("테스트 앱 ID를 분리할 수 없습니다.")
    gradle.write_text(src.replace(declaration, f'applicationId = "{PACKAGE}"')
                      .replace('id("com.google.gms.google-services")', ''), encoding="utf-8")
    manifest = app / "android/app/src/debug/AndroidManifest.xml"
    manifest.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                        'xmlns:tools="http://schemas.android.com/tools"><uses-permission '
                        'android:name="android.permission.INTERNET" tools:node="remove"/></manifest>',
                        encoding="utf-8")
    target = "integration_test/issue29_demo.dart"
    if not (app / target).exists():
        # 시연 진입점을 추가하기 전의 #89 커밋도 같은 입력으로 검사한다.
        shutil.copyfile(HERE.parents[2] / "app" / target, app / target)
    recovery_demo = "integration_test/issue29_timeout_demo.dart"
    if (app / recovery_demo).is_file():
        target = recovery_demo
    fixture = (app / "test/fixtures/topic_input_cases.json").read_bytes()
    encoded = base64.b64encode(gzip.compress(fixture)).decode("ascii")
    flutter = shutil.which("flutter")
    if not flutter:
        raise RuntimeError("flutter 명령을 찾을 수 없습니다.")
    subprocess.run([flutter, "pub", "get", "--enforce-lockfile"], cwd=app, check=True)
    subprocess.run([flutter, "build", "apk", "--debug", "--no-pub", "--target", target,
                    "--dart-define=TOPIC_TAGGER_CASES_GZIP=" + encoded], cwd=app, check=True)
    return app / "build/app/outputs/flutter-apk/app-debug.apk"


def run(args):
    commit = output("git", "rev-parse", "--verify", "--end-of-options", args.ref + "^{commit}")
    adb = ["adb", "-s", args.device]
    if output(*adb, "get-state") != "device" or output(*adb, "shell", "getprop", "ro.kernel.qemu") == "1":
        raise RuntimeError("인증된 Android 실기기를 지정하세요.")
    model = output(*adb, "shell", "getprop", "ro.product.model")
    api = output(*adb, "shell", "getprop", "ro.build.version.sdk")
    user = output(*adb, "shell", "am", "get-current-user")
    if not user.isdigit():
        raise RuntimeError("현재 Android 사용자 번호를 확인하지 못했습니다.")
    args.out.mkdir(parents=True, exist_ok=False)
    # Windows에서는 열려 있는 Gradle 파일 때문에 임시 폴더 정리가 지연될 수 있다.
    with tempfile.TemporaryDirectory(prefix="mf29-", ignore_cleanup_errors=True) as temp:
        apk = build(commit, Path(temp))
        digest = hashlib.sha256(apk.read_bytes()).hexdigest()
        metadata = {"commit": commit, "model": model, "android_api": api, "apk_sha256": digest,
                    "mode": args.mode, "package": PACKAGE}
        (args.out / "run.json").write_text(json.dumps(metadata, indent=2), encoding="utf-8")
        remote = "/data/local/tmp/mf29-" + uuid4().hex
        # -r를 쓰지 않아 같은 ID의 데이터가 있으면 설치 단계에서 중단한다.
        if "package:" + PACKAGE in output(*adb, "shell", "pm", "list", "packages", "--user", user, PACKAGE).splitlines():
            raise RuntimeError(f"{PACKAGE}가 이미 설치돼 있습니다. 기존 실행의 소유자를 확인하세요.")
        subprocess.run([*adb, "install", "--user", user, str(apk)], check=True)
        try:
            permissions = output(*adb, "shell", "dumpsys", "package", PACKAGE)
            if "android.permission.INTERNET" in permissions:
                raise RuntimeError("테스트 앱에 INTERNET 권한이 남았습니다.")
            output(*adb, "shell", "mkdir", remote)
            # Git의 Windows 체크아웃 줄바꿈 설정과 무관하게 Android에는 LF로 전송한다.
            local_runner = Path(temp) / "capture.sh"
            local_runner.write_bytes((HERE / "capture.sh").read_bytes().replace(b"\r\n", b"\n"))
            output(*adb, "push", str(local_runner), remote + "/capture.sh")
            output(*adb, "shell", f"nohup sh {remote}/capture.sh {remote} {args.mode} >{remote}/worker.log 2>&1 </dev/null &")
            if args.mode == "offline":
                print("휴대폰에서 비행기 모드를 켜고 Wi-Fi를 끄세요. 검사가 끝난 후 원래 연결을 복구하세요.", flush=True)
            deadline = time.monotonic() + 360
            while time.monotonic() < deadline:
                try:
                    check = subprocess.run([*adb, "shell", "cat", remote + "/result"],
                                           capture_output=True, text=True, timeout=10)
                except subprocess.TimeoutExpired:
                    continue
                if check.returncode == 0 and check.stdout.strip().isdigit():
                    break
                if re.fullmatch(r'[\w.:-]+:\d+', args.device) and any(
                    word in check.stderr.lower() for word in ("not found", "offline", "closed")
                ):
                    try:
                        subprocess.run(["adb", "connect", args.device], capture_output=True, timeout=8)
                    except subprocess.TimeoutExpired:
                        pass
                time.sleep(2)
            else:
                raise RuntimeError(f"연결 복구 후 확인할 기기 로그: {remote}")
            for name in ("model.log", "before", "after", "start", "worker.log"):
                subprocess.run([*adb, "pull", remote + "/" + name, str(args.out / name)],
                               capture_output=True, check=check.stdout.strip() == "0")
            if check.stdout.strip() != "0":
                raise RuntimeError(f"기기 실행 실패({check.stdout.strip()}): {args.out}")
            report = verify(commit, args.out / "model.log", show_cases=True)
            (args.out / "scores.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
            print(json.dumps(report, indent=2))
            output(*adb, "shell", "rm", "-r", remote)
        finally:
            cleanup = subprocess.run([*adb, "shell", "pm", "uninstall", "--user", user, PACKAGE],
                                     capture_output=True, text=True)
            if cleanup.returncode or "Success" not in cleanup.stdout:
                print(f"기기 연결 후 테스트 앱 정리가 필요합니다: adb -s {args.device} shell pm uninstall --user {user} {PACKAGE}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", default="HEAD", help="검사할 커밋 (기본값 HEAD)")
    parser.add_argument("--device", required=True)
    parser.add_argument("--out", type=Path, required=True, help="새 증거 폴더")
    parser.add_argument("--mode", choices=["app-only", "offline"], required=True)
    run(parser.parse_args())
