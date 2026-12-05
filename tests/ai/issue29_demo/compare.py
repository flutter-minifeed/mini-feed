"""지정한 Git 커밋의 모델로 기기 출력과 추천 태그를 다시 계산한다."""
import argparse
import json
import re
import subprocess
from pathlib import Path

import numpy as np
import tflite


def git_file(commit, path):
    return subprocess.check_output(["git", "show", f"{commit}:app/{path}"])


def model_parameters(raw):
    model = tflite.Model.GetRootAsModel(raw, 0)
    graph = model.Subgraphs(0)
    operators = [graph.Operators(i) for i in range(graph.OperatorsLength())]
    codes = [model.OperatorCodes(op.OpcodeIndex()).BuiltinCode() for op in operators]
    if codes != [tflite.BuiltinOperator.FULLY_CONNECTED, tflite.BuiltinOperator.LOGISTIC]:
        raise ValueError("모델 연산이 달라졌습니다. 독립 계산식을 확인하세요.")
    def parameter(slot):
        tensor = graph.Tensors(operators[0].Inputs(slot))
        if tensor.Type() != tflite.TensorType.FLOAT32:
            raise ValueError("FLOAT32 가중치·편향만 지원합니다.")
        data = model.Buffers(tensor.Buffer()).DataAsNumpy()
        return np.frombuffer(data, dtype="<f4").reshape(tensor.ShapeAsNumpy()).astype(float)
    return parameter(1), parameter(2)


def normalize(text):
    return " ".join(text.lower().split())


def verify(commit, log, show_cases=False):
    fixture = git_file(commit, "integration_test/issue29_fixture.dart").decode()
    fixed = re.search(r"r'''(.*?)'''", fixture, re.S)
    if not fixed:
        raise ValueError("9개 합성 입력 fixture를 읽을 수 없습니다.")
    suites = {"PR89": json.loads(fixed[1]),
              "team": json.loads(git_file(commit, "test/fixtures/topic_input_cases.json"))}
    dictionary = json.loads(git_file(commit, "assets/ml/features.json"))
    weights, bias = model_parameters(git_file(commit, "assets/ml/best.tflite"))
    lines = log.read_text(encoding="utf-8-sig").splitlines()
    if not any("All tests passed!" in line for line in lines) or any("Some tests failed" in line for line in lines):
        raise ValueError("같은 실행의 Flutter 테스트 성공 기록이 필요합니다.")
    actual = {}
    for line in lines:
        if "AUDIT_RESULT " in line:
            row = json.loads(line.split("AUDIT_RESULT ", 1)[1])
            key = row["suite"], row["case"]
            if key in actual:
                raise ValueError(f"기기 로그에 중복 입력이 있습니다: {key}")
            actual[key] = row
    report = {}
    for suite, fixture in suites.items():
        if not fixture["cases"]:
            raise ValueError(f"{suite}: 기준 입력이 비어 있습니다.")
        errors = []
        for index, case in enumerate(fixture["cases"], 1):
            key = suite, index
            if key not in actual:
                raise ValueError(f"기기 결과 누락: {key}")
            row = actual.pop(key)
            tags = dict.fromkeys(re.sub(r"^#+ *", "", normalize(tag)) for tag in case.get("manualTags", []))
            body = " ".join(part for part in (normalize(case["body"]), *tags) if part)
            grams = {body} if len(body) == 1 else {body[i:i+2] for i in range(len(body)-1)}
            active = [i for i, feat in enumerate(dictionary["feats"]) if feat in grams]
            if active != case["activePositions"] or grams != set(case["grams"]):
                raise ValueError(f"{key}: 전처리 기준값 불일치")
            expected = 1 / (1 + np.exp(-(bias + weights[:, active].sum(axis=1))))
            observed = np.asarray(row["scores"], dtype=float)
            reference = np.asarray(case["scores"], dtype=float)
            if (observed.shape != expected.shape or reference.shape != expected.shape
                    or not np.isfinite([observed, expected, reference]).all()):
                raise ValueError(f"{key}: 기기 점수 개수 또는 숫자 오류")
            if np.max(np.abs(reference - expected)) > fixture["scoreTolerance"]:
                raise ValueError(f"{key}: fixture 점수가 모델 독립 계산과 다릅니다.")
            order = sorted(range(len(expected)), key=lambda i: (-expected[i], i))
            selected = [dictionary["labels"][i] for i in order if expected[i] >= dictionary["threshold"]][:3] if active else []
            error = float(np.max(np.abs(observed - expected)))
            if selected != case["tags"] or row["tags"] != selected or error > fixture["scoreTolerance"]:
                raise ValueError(f"{key}: 태그 또는 점수 불일치 (오차 {error})")
            if show_cases:
                print(f"{suite} {index:2} | {body or '(빈 입력)'} → {', '.join(row['tags']) or '추천 없음'} "
                      f"| 점수 최대 오차 {error:.2g}")
            errors.append(error)
        report[suite] = {"inputs": len(errors), "scores": len(errors)*len(bias), "max_error": max(errors)}
    if actual:
        raise ValueError(f"알 수 없는 기기 입력: {list(actual)}")
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ref", default="HEAD")
    parser.add_argument("--log", required=True, type=Path)
    args = parser.parse_args()
    revision = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                        args.ref + "^{commit}"], text=True).strip()
    print(json.dumps({"commit": revision, **verify(revision, args.log, show_cases=True)}, indent=2))
