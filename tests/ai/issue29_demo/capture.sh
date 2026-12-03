#!/system/bin/sh
# 무선 ADB가 끊겨도 기기 안에서 상태를 확인하고 같은 프로세스의 로그를 수집한다.
dir=$1
mode=$2
finish() {
  echo "$1" > "$dir/result"
  if [ "$mode" = offline ]; then
    cmd notification post -t "Mini Feed #29" "mf29" "검사 종료 ($1). 원래 네트워크 연결을 복구하세요." >/dev/null 2>&1
  fi
  exit "$1"
}
network() {
  echo "airplane=$(cmd connectivity airplane-mode)"
  cmd wifi status | head -n 1
  dumpsys connectivity | grep -m 1 'Active default network:'
}
offline() {
  grep -q '^airplane=enabled$' "$1" &&
    grep -q '^Wifi is disabled$' "$1" &&
    grep -q 'Active default network: none$' "$1"
}
network > "$dir/before"
if [ "$mode" = offline ]; then
  i=0
  until offline "$dir/before"; do
    [ "$i" -lt 180 ] || finish 2
    sleep 1
    network > "$dir/before"
    i=$((i+1))
  done
fi
pkg=com.minifeed.verifyai
am start -W -n "$pkg/com.minifeed.MainActivity" > "$dir/start" || finish 3
pid=$(pidof "$pkg") || finish 3
# -T 1 뒤의 실시간 로그만 구독하면 아주 짧은 추론의 첫 출력이 빠질 수 있다.
i=0
while [ "$i" -lt 90 ]; do
  logcat -d --pid="$pid" -s flutter:I | grep -E 'AUDIT_RESULT|\[#29\]|All tests passed|Some tests failed' > "$dir/model.log"
  grep -q 'Some tests failed' "$dir/model.log" && finish 4
  grep -q 'All tests passed!' "$dir/model.log" && break
  sleep 1
  i=$((i+1))
done
network > "$dir/after"
[ "$i" -lt 90 ] || finish 5
if [ "$mode" = offline ]; then offline "$dir/after" || finish 6; fi
finish 0
