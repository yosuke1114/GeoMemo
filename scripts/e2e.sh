#!/bin/bash
# Maestro の E2E テストを、言語・外観・文字サイズ・端末の組み合わせで実行する。
#
#   scripts/e2e.sh                 # 既定: スモーク（2 通り × smoke タグの flow）
#   scripts/e2e.sh --matrix full   # 全組み合わせ（2×2×2×2 = 16 通り × 全 flow）
#   scripts/e2e.sh --help
#
# アプリは Debug でシミュレーター向けに 1 回だけビルドし、専用のシミュレーターを作って入れる。
# シミュレーターは終了時に消す（--keep-sims で残す）。出力は e2e-output/（.gitignore 済み）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_ID="com.yokuro.geomemo"
SCHEME="geomemo"

# ---- 設定（環境変数でも引数でも変えられる）---------------------------------
MATRIX="${E2E_MATRIX:-smoke}"                 # smoke | full
COMBOS="${E2E_COMBOS:-}"                      # "端末:言語:外観:文字" を空白区切りで直接指定（例 "small:ja:dark:ax"）
LOCALES="${E2E_LOCALES:-ja en}"               # full のときの軸
APPEARANCES="${E2E_APPEARANCES:-light dark}"
SIZES="${E2E_SIZES:-default ax}"
DEVICES="${E2E_DEVICES:-small large}"
TAGS="${E2E_TAGS:-}"                          # 空なら smoke マトリクスは "smoke"、full は全 flow
FLOW="${E2E_FLOW:-}"                          # 1 本だけ実行するとき（例 .maestro/02_add_memo.yaml）
REPEAT="${E2E_REPEAT:-1}"                     # マトリクス全体を繰り返す回数（不安定さの計測用）
DEVICE_SMALL="${E2E_DEVICE_SMALL:-iPhone SE (3rd generation)}"
DEVICE_LARGE="${E2E_DEVICE_LARGE:-iPhone 17 Pro Max}"
RUNTIME="${E2E_RUNTIME:-}"                    # 例 com.apple.CoreSimulator.SimRuntime.iOS-26-5（空なら使える最新の iOS）
AX_SIZE="${E2E_AX_SIZE:-accessibility-large}" # simctl ui content_size の値
OUT="${E2E_OUT:-$ROOT/e2e-output}"
DERIVED_DATA="${E2E_DERIVED_DATA:-$OUT/DerivedData}"
MAESTRO="${E2E_MAESTRO:-maestro}"             # maestro のコマンド（別の場所に入れてあるとき）
BUILD_LOCK="${E2E_BUILD_LOCK:-}"              # 指定すると、xcodebuild の間だけこのディレクトリを mkdir ロックに使う
SKIP_BUILD=0
KEEP_SIMS=0

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  cat <<'EOF'

オプション:
  --matrix smoke|full   smoke: small:ja:light:default と large:en:dark:ax の 2 通り（各軸の値を 1 回ずつ通す）
                        full : 端末 × 言語 × 外観 × 文字サイズの全組み合わせ
  --combos "..."        組み合わせを直接指定（"small:ja:dark:ax large:en:light:default" のように空白区切り）
  --tags smoke          実行する flow のタグ（既定: smoke マトリクスは smoke、full は全 flow）
  --flow PATH           flow を 1 本だけ実行
  --repeat N            マトリクス全体を N 回繰り返す（失敗数を数える）
  --skip-build          ビルド済みの .app を使う
  --keep-sims           作ったシミュレーターを消さない
環境変数: E2E_LOCALES / E2E_APPEARANCES / E2E_SIZES / E2E_DEVICES（full の軸）、
          E2E_DEVICE_SMALL / E2E_DEVICE_LARGE / E2E_RUNTIME / E2E_AX_SIZE / E2E_OUT / E2E_DERIVED_DATA /
          E2E_MAESTRO / E2E_BUILD_LOCK
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --matrix) MATRIX="$2"; shift 2 ;;
    --combos) COMBOS="$2"; shift 2 ;;
    --tags) TAGS="$2"; shift 2 ;;
    --flow) FLOW="$2"; shift 2 ;;
    --repeat) REPEAT="$2"; shift 2 ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    --keep-sims) KEEP_SIMS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

# 新しいシミュレーターへのドライバーの導入は、Mac が混んでいると既定の待ち時間を超えることがある
export MAESTRO_DRIVER_STARTUP_TIMEOUT="${MAESTRO_DRIVER_STARTUP_TIMEOUT:-300000}"

command -v "$MAESTRO" >/dev/null || { echo "maestro が見つかりません（https://maestro.mobile.dev）" >&2; exit 2; }

# ---- 組み合わせを決める -------------------------------------------------------
if [ -z "$COMBOS" ]; then
  case "$MATRIX" in
    smoke)
      COMBOS="small:ja:light:default large:en:dark:ax"
      [ -n "$TAGS" ] || [ -n "$FLOW" ] || TAGS="smoke"
      ;;
    full)
      for d in $DEVICES; do for l in $LOCALES; do for a in $APPEARANCES; do for s in $SIZES; do
        COMBOS="$COMBOS $d:$l:$a:$s"
      done; done; done; done
      ;;
    *) echo "--matrix は smoke か full" >&2; exit 2 ;;
  esac
fi

mkdir -p "$OUT"
RESULTS="$OUT/results.tsv"
printf 'run\tcombo\tflow\tstatus\tseconds\n' > "$RESULTS"

# ---- ビルド（1 回だけ）--------------------------------------------------------
APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/geomemo.app"
if [ "$SKIP_BUILD" -eq 0 ]; then
  echo "==> build ($SCHEME, Debug, iOS Simulator)"
  build_start=$(date +%s)
  (
    if [ -n "$BUILD_LOCK" ]; then
      until mkdir "$BUILD_LOCK" 2>/dev/null; do sleep 15; done
      trap 'rmdir "$BUILD_LOCK"' EXIT
    fi
    xcodebuild build -project "$ROOT/geomemo.xcodeproj" -scheme "$SCHEME" -configuration Debug \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED_DATA" \
      ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" > "$OUT/build.log" 2>&1
  ) || { tail -30 "$OUT/build.log"; echo "build failed (log: $OUT/build.log)" >&2; exit 1; }
  echo "    build: $(( $(date +%s) - build_start ))s"
fi
[ -d "$APP" ] || { echo ".app がありません: $APP" >&2; exit 1; }

# ---- シミュレーター ----------------------------------------------------------
if [ -z "$RUNTIME" ]; then
  # 小さい端末・大きい端末の両方を作れる、いちばん新しい iOS ランタイム
  RUNTIME="$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
need = set(sys.argv[1:])
best = None
for r in json.load(sys.stdin)["runtimes"]:
    if r.get("platform") != "iOS" or not r.get("isAvailable"):
        continue
    if not need <= {d["name"] for d in r.get("supportedDeviceTypes", [])}:
        continue
    key = tuple(int(x) for x in r["version"].split("."))
    if best is None or key >= best[0]:
        best = (key, r["identifier"])
print(best[1] if best else "")
' "$DEVICE_SMALL" "$DEVICE_LARGE")"
  [ -n "$RUNTIME" ] || { echo "使える iOS ランタイムがありません（E2E_RUNTIME で指定してください）" >&2; exit 1; }
fi
CREATED_SIMS=""
cleanup() {
  if [ "$KEEP_SIMS" -eq 0 ]; then
    for u in $CREATED_SIMS; do
      xcrun simctl shutdown "$u" >/dev/null 2>&1 || true
      xcrun simctl delete "$u" >/dev/null 2>&1 || true
    done
  fi
}
trap cleanup EXIT

SIM_small=""; SIM_large=""; SIM_UDID=""
ensure_sim() { # small|large → SIM_UDID に入れる（無ければ作って起動し、アプリを入れる）
  local kind="$1" var="SIM_$1" type
  if [ -n "${!var}" ]; then SIM_UDID="${!var}"; return; fi
  case "$kind" in
    small) type="$DEVICE_SMALL" ;;
    large) type="$DEVICE_LARGE" ;;
    *) echo "端末は small か large: $kind" >&2; exit 2 ;;
  esac
  SIM_UDID="$(xcrun simctl create "geomemo-e2e-$kind" "$type" "$RUNTIME")"
  CREATED_SIMS="$CREATED_SIMS $SIM_UDID"
  xcrun simctl boot "$SIM_UDID"
  xcrun simctl bootstatus "$SIM_UDID" -b >/dev/null
  xcrun simctl install "$SIM_UDID" "$APP"
  printf -v "$var" '%s' "$SIM_UDID"
  echo "    simulator: $type ($SIM_UDID, ${RUNTIME##*.})"
}

apply_variation() { # udid locale appearance size
  local udid="$1" locale="$2" appearance="$3" size="$4" region content
  case "$locale" in ja) region="ja_JP" ;; en) region="en_US" ;; *) region="$locale" ;; esac
  case "$size" in default) content="large" ;; ax) content="$AX_SIZE" ;; *) content="$size" ;; esac
  xcrun simctl terminate "$udid" "$APP_ID" >/dev/null 2>&1 || true
  xcrun simctl spawn "$udid" defaults write "Apple Global Domain" AppleLanguages -array "$locale"
  xcrun simctl spawn "$udid" defaults write "Apple Global Domain" AppleLocale -string "$region"
  xcrun simctl ui "$udid" appearance "$appearance"
  xcrun simctl ui "$udid" content_size "$content"
}

record_results() { # run combo junit.xml
  python3 - "$1" "$2" "$3" >> "$RESULTS" <<'PY'
import sys, xml.etree.ElementTree as ET
run, combo, path = sys.argv[1:4]
try:
    root = ET.parse(path).getroot()
except Exception:
    print(f"{run}\t{combo}\t(no report)\tERROR\t0"); sys.exit(0)
for case in root.iter("testcase"):
    failed = case.find("failure") is not None or case.find("error") is not None
    print(f"{run}\t{combo}\t{case.get('name')}\t{'FAIL' if failed else 'PASS'}\t{case.get('time') or 0}")
PY
}

# ---- 実行 --------------------------------------------------------------------
if [ -n "$FLOW" ]; then
  case "$FLOW" in /*) target="$FLOW" ;; *) target="$ROOT/$FLOW" ;; esac
else
  target="$ROOT/.maestro"
fi
total_start=$(date +%s)
failed_combos=0
for run in $(seq 1 "$REPEAT"); do
  for combo in $COMBOS; do
    IFS=: read -r device locale appearance size <<< "$combo"
    ensure_sim "$device"
    udid="$SIM_UDID"
    apply_variation "$udid" "$locale" "$appearance" "$size"
    name="${device}-${locale}-${appearance}-${size}"
    dir="$OUT/run$run/$name"
    rm -rf "$dir"; mkdir -p "$dir"
    args=(--device "$udid" test --format junit --output "$dir/report.xml" --test-output-dir "$dir")
    [ -n "$TAGS" ] && args+=(--include-tags "$TAGS")
    echo "==> [$run/$REPEAT] $name ${TAGS:+(tags: $TAGS)}"
    combo_start=$(date +%s)
    status=PASS
    "$MAESTRO" "${args[@]}" "$target" > "$dir/maestro.log" 2>&1 || status=FAIL
    # Maestro は $dir/<日時>/<flow 名>/ に書く。日時の階層を外して、スクリーンショットを
    # $dir/<flow 名>/takeScreenshot/*.png で見られるようにする
    for stamped in "$dir"/20*/; do
      [ -d "$stamped" ] || continue
      mv "$stamped"* "$dir"/ 2>/dev/null || true
      rmdir "$stamped" 2>/dev/null || true
    done
    secs=$(( $(date +%s) - combo_start ))
    record_results "$run" "$name" "$dir/report.xml"
    printf '%s\t%s\t(combo total)\t%s\t%s\n' "$run" "$name" "$status" "$secs" >> "$RESULTS"
    echo "    $status ${secs}s  → $dir"
    if [ "$status" = FAIL ]; then
      failed_combos=$((failed_combos + 1))
      grep -E "FAILED|Assertion|not found|Element" "$dir/maestro.log" | head -10 || true
    fi
  done
done

echo
echo "==> summary ($(( $(date +%s) - total_start ))s, results: $RESULTS)"
awk -F'\t' 'NR > 1 && $3 != "(combo total)" { n[$3]++; t[$3] += $5; if ($4 != "PASS") f[$3]++ }
  END { for (k in n) printf "  %-28s runs %2d  fail %2d  avg %5.1fs\n", k, n[k], f[k] + 0, t[k] / n[k] }' "$RESULTS" | sort
awk -F'\t' '$3 == "(combo total)" { printf "  [run %s] %-26s %s %ss\n", $1, $2, $4, $5 }' "$RESULTS"
[ "$failed_combos" -eq 0 ] || { echo "failed combos: $failed_combos" >&2; exit 1; }
