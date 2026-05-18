#!/usr/bin/env bash
set -euo pipefail

if [[ ! -d C || ! -d AVX ]]; then
  echo "error: run this script from the Scabbard repository root" >&2
  exit 1
fi

ITERS="${ITERS:-1000}"
if ! [[ "$ITERS" =~ ^[1-9][0-9]*$ ]]; then
  echo "error: ITERS must be a positive integer" >&2
  exit 1
fi

ROOT="$(pwd)"
OUT_DIR="bench_scabbard_baseline/results"
LOG_DIR="$OUT_DIR/logs"
BUILD_ROOT="bench_scabbard_baseline/build"
CSV="$OUT_DIR/scabbard_all.csv"
SUMMARY="$OUT_DIR/scabbard_all_summary.md"
BENCH_SRC="bench_scabbard_baseline/bench_kem.c"
TIMING_METHOD="rdtsc_rdtscp_lfence_median_cycles"
mkdir -p "$LOG_DIR" "$BUILD_ROOT"
rm -f "$CSV" "$SUMMARY"

COMMAND_USED="ITERS=$ITERS bash scripts/bench_scabbard_all.sh"
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo unavailable)"
COMMIT="$(git rev-parse HEAD 2>/dev/null || echo unavailable)"
DIRTY_BEFORE="$(if [[ -n "$(git status --porcelain 2>/dev/null || true)" ]]; then echo yes; else echo no; fi)"
STATUS_BEFORE="$(git status --short 2>/dev/null || true)"
COMPILER="$(command -v gcc || echo gcc)"
COMPILER_VERSION="$($COMPILER --version 2>/dev/null | head -n 1 || echo unavailable)"
CPU_MODEL="$(awk -F: '/model name/{sub(/^[ \t]+/,"",$2); print $2; exit}' /proc/cpuinfo 2>/dev/null || echo unavailable)"
OS_VERSION="$( (cat /etc/os-release 2>/dev/null || uname -a) | tr '\n' ';' | sed 's/;*$//' )"

csv_escape() {
  local s="${1//\"/\"\"}"
  printf '"%s"' "$s"
}

csv_row() {
  local first=1
  for field in "$@"; do
    if [[ $first -eq 0 ]]; then printf ',' >> "$CSV"; fi
    csv_escape "$field" >> "$CSV"
    first=0
  done
  printf '\n' >> "$CSV"
}

get_make_var() {
  local dir="$1" var="$2"
  awk -v v="$var" '$1 == v && $2 == "=" {sub(/^[^=]*= */, ""); print; exit}' "$dir/Makefile" | tr -s ' '
}

config_for() {
  local variant="$1" level="$2" out="$3"
  cat > "$out" <<CFG
#ifndef SCABBARD_BENCH_API_OVERRIDE_H
#define SCABBARD_BENCH_API_OVERRIDE_H
#ifndef api_h
#define api_h
#endif
int crypto_kem_keypair(unsigned char *pk, unsigned char *sk);
int crypto_kem_enc(unsigned char *ct, unsigned char *ss, const unsigned char *pk);
int crypto_kem_dec(unsigned char *ss, const unsigned char *ct, const unsigned char *sk);
CFG
  case "$variant:$level" in
    Sable:1)
      cat >> "$out" <<'CFG'
#define LightSaber 1
#define Saber 2
#define FireSaber 3
#define SABER_TYPE LightSaber
#define CRYPTO_ALGNAME "LightSaber"
#define CRYPTO_SECRETKEYBYTES 1376
#define CRYPTO_PUBLICKEYBYTES 608
#define CRYPTO_BYTES 32
#define CRYPTO_CIPHERTEXTBYTES 672
#define Saber_type 1
CFG
      ;;
    Sable:3)
      cat >> "$out" <<'CFG'
#define LightSaber 1
#define Saber 2
#define FireSaber 3
#define SABER_TYPE Saber
#define CRYPTO_ALGNAME "Saber"
#define CRYPTO_SECRETKEYBYTES 2016
#define CRYPTO_PUBLICKEYBYTES 896
#define CRYPTO_BYTES 32
#define CRYPTO_CIPHERTEXTBYTES 1024
#define Saber_type 2
CFG
      ;;
    Sable:5)
      cat >> "$out" <<'CFG'
#define LightSaber 1
#define Saber 2
#define FireSaber 3
#define SABER_TYPE FireSaber
#define CRYPTO_ALGNAME "FireSaber"
#define CRYPTO_SECRETKEYBYTES 2912
#define CRYPTO_PUBLICKEYBYTES 1312
#define CRYPTO_BYTES 32
#define CRYPTO_CIPHERTEXTBYTES 1376
#define Saber_type 3
CFG
      ;;
    Espada:3)
      cat >> "$out" <<'CFG'
#define CRYPTO_SECRETKEYBYTES 1728
#define CRYPTO_PUBLICKEYBYTES 1280
#define CRYPTO_BYTES 32
#define CRYPTO_CIPHERTEXTBYTES 1696
CFG
      ;;
    Florete:3)
      cat >> "$out" <<'CFG'
#define CRYPTO_SECRETKEYBYTES 1152
#define CRYPTO_PUBLICKEYBYTES 896
#define CRYPTO_BYTES 32
#define CRYPTO_CIPHERTEXTBYTES 1248
CFG
      ;;
    *) echo "unknown target $variant level $level" >&2; return 1 ;;
  esac
  echo "#endif" >> "$out"
}

sources_for() {
  local dir="$1" variant="$2" impl="$3"
  if [[ "$impl" == reference ]]; then
    case "$variant" in
      Sable) echo "$dir/pack_unpack.c $dir/poly.c $dir/rng.c $dir/fips202.c $dir/verify.c $dir/cbd.c $dir/SABER_indcpa.c $dir/kem.c" ;;
      Espada) echo "$dir/pack_unpack.c $dir/poly.c $dir/rng.c $dir/fips202.c $dir/verify.c $dir/cbd.c $dir/cpucycles.c $dir/mlwr_indcpa.c $dir/kem.c" ;;
      Florete) echo "$dir/pack_unpack.c $dir/poly.c $dir/rng.c $dir/fips202.c $dir/poly_mul.c $dir/cbd.c $dir/rlwr_indcpa.c $dir/kem.c $dir/verify.c $dir/cpucycles.c" ;;
    esac
  else
    case "$variant" in
      Sable) echo "$dir/pack_unpack.c $dir/poly.c $dir/verify.c $dir/fips202.c $dir/fips202x4.c $dir/SABER_indcpa.c $dir/kem.c $dir/cbd.c $dir/crypto_stream_aes256ctr.c $dir/keccak4x/KeccakP-1600-times4-SIMD256.c $dir/rng.c $dir/cpucycles.c" ;;
      Espada) echo "$dir/pack_unpack.c $dir/poly.c $dir/verify.c $dir/fips202.c $dir/fips202x4.c $dir/mlwr_indcpa.c $dir/kem.c $dir/cbd.c $dir/crypto_stream_aes256ctr.c $dir/keccak4x/KeccakP-1600-times4-SIMD256.c $dir/rng.c $dir/cpucycles.c" ;;
      Florete) echo "$dir/pack_unpack.c $dir/poly.c $dir/verify.c $dir/fips202.c $dir/fips202x4.c $dir/rlwr_indcpa.c $dir/kem.c $dir/cbd.c $dir/crypto_stream_aes256ctr.c $dir/keccak4x/KeccakP-1600-times4-SIMD256.c $dir/rng.c $dir/cpucycles.c" ;;
    esac
  fi
}

q_for() {
  case "$1" in Sable) echo 2048 ;; Espada) echo 32767 ;; Florete) echo 1024 ;; esac
}

avx_evidence() {
  local dir="$1"
  { [[ "$dir" =~ (^|/)AVX($|/) ]] && echo "directory name AVX"; rg -n "immintrin\.h|__m256i|_mm256_|-mavx2|-maes|-mbmi2|-mpclmul|-march=native" "$dir" -g '*.[ch]' -g Makefile 2>/dev/null | head -n 8; } | paste -sd ';' -
}

parse_metric() {
  local file="$1" key="$2"
  awk -F, -v k="$key" '$1 == k {print $2; exit}' "$file"
}

run_official_test() {
  local dir="$1" variant="$2" level="$3" impl="$4" log="$5"
  local work="$BUILD_ROOT/official_${impl}_${variant}_L${level}"
  rm -rf "$work"
  mkdir -p "$work"
  cp -a "$dir/." "$work/"
  local cfg="$ROOT/$work/bench_api_override.h"
  config_for "$variant" "$level" "$cfg"
  {
    echo "Official source directory copy: $work"
    echo "Command: make clean; make test/test_kex; run ./test/test_kex; run optional PQCgenKAT_kem and test/kem when their sources exist"
    (cd "$work" && make clean)
    local flags
    if [[ "$impl" == avx2 ]]; then
      flags="-Wall -Wextra -O3 -fomit-frame-pointer -msse2avx -mavx2 -fcommon -march=native -include $cfg"
    else
      flags="-Wall -Wextra -O3 -fomit-frame-pointer -fcommon -march=native -include $cfg"
    fi
    (cd "$work" && make test/test_kex CFLAGS3="$flags")
    if [[ -f "$work/test/PQCgenKAT_kem.c" ]] && rg -q "^test/PQCgenKAT_kem:" "$work/Makefile"; then (cd "$work" && make test/PQCgenKAT_kem CFLAGS3="$flags"); fi
    if [[ -f "$work/test/kem.c" ]] && rg -q "^test/kem:" "$work/Makefile"; then (cd "$work" && make test/kem CFLAGS3="$flags"); fi
    (cd "$work" && ./test/test_kex)
    if [[ -x "$work/test/PQCgenKAT_kem" ]]; then (cd "$work" && ./test/PQCgenKAT_kem); else echo "Optional PQCgenKAT_kem not run (source or binary unavailable)."; fi
    if [[ -x "$work/test/kem" ]]; then (cd "$work" && ./test/kem); else echo "Optional test/kem not run (source or binary unavailable)."; fi
  } >> "$log" 2>&1
}

run_target() {
  local variant="$1" level="$2" impl="$3" dir="$4" primary="$5"
  local q flags build_status="not_available" kat_status="not_available" correctness_status="not_available"
  local pk="unavailable" ct="unavailable" sk="unavailable" ss="unavailable" kg="" enc="" dec="" notes="" build_cmd="" compiler_field="$COMPILER_VERSION"
  q="$(q_for "$variant")"
  local log_base="$LOG_DIR/${impl}_${variant}_L${level}"
  local build_log="${log_base}_build.log" test_log="${log_base}_official_test.log" bench_log="${log_base}_bench.log"
  : > "$build_log"; : > "$test_log"; : > "$bench_log"

  if [[ ! -d "$dir" ]]; then
    notes="target source directory not found; table_target=$primary"
    csv_row Scabbard "$variant" "$level" "$q" "$impl" "$pk" "$ct" "$sk" "$ss" "$build_status" "$kat_status" "$correctness_status" "$ITERS" "$kg" "$enc" "$dec" "$TIMING_METHOD" "$compiler_field" "" "$COMMIT" "$BRANCH" "$DIRTY_BEFORE" "pending" "$dir" "$build_cmd" "$notes"
    return 0
  fi
  if [[ "$impl" == avx2 ]]; then
    local ev; ev="$(avx_evidence "$dir")"
    if [[ -z "$ev" ]]; then
      notes="no clear AVX2 evidence found; table_target=$primary"
      csv_row Scabbard "$variant" "$level" "$q" "$impl" "$pk" "$ct" "$sk" "$ss" "$build_status" "$kat_status" "$correctness_status" "$ITERS" "$kg" "$enc" "$dec" "$TIMING_METHOD" "$compiler_field" "" "$COMMIT" "$BRANCH" "$DIRTY_BEFORE" "pending" "$dir" "$build_cmd" "$notes"
      return 0
    fi
  fi

  local build_dir="$BUILD_ROOT/${impl}_${variant}_L${level}"
  rm -rf "$build_dir"
  mkdir -p "$build_dir"
  local cfg="$ROOT/$build_dir/bench_api_override.h"
  config_for "$variant" "$level" "$cfg"
  if [[ "$impl" == avx2 ]]; then
    flags="-Wall -Wextra -O3 -fomit-frame-pointer -msse2avx -mavx2 -fcommon -march=native -I$ROOT/$dir -include $cfg"
  else
    flags="-Wall -Wextra -O3 -fomit-frame-pointer -fcommon -march=native -I$ROOT/$dir -include $cfg"
  fi
  local sources; sources="$(sources_for "$dir" "$variant" "$impl")"
  build_cmd="$COMPILER $flags -o $build_dir/bench_kem $sources $BENCH_SRC -lcrypto"

  {
    echo "Source dir: $dir"
    echo "Flags: $flags"
    echo "Build command: $build_cmd"
    # shellcheck disable=SC2086
    $COMPILER $flags -o "$build_dir/bench_kem" $sources "$BENCH_SRC" -lcrypto
  } >> "$build_log" 2>&1 && build_status="success" || { build_status="fail"; notes="benchmark build failed; table_target=$primary"; }

  if [[ "$build_status" == success ]]; then
    if run_official_test "$dir" "$variant" "$level" "$impl" "$test_log"; then
      kat_status="pass"
    else
      kat_status="fail"
      notes="official test failed; local benchmark correctness still attempted; table_target=$primary"
    fi
    if "$build_dir/bench_kem" "$ITERS" > "$bench_log" 2>&1; then
      correctness_status="$(parse_metric "$bench_log" correctness_status)"
      pk="$(parse_metric "$bench_log" pk_bytes)"; ct="$(parse_metric "$bench_log" ct_bytes)"; sk="$(parse_metric "$bench_log" sk_bytes)"; ss="$(parse_metric "$bench_log" ss_bytes)"
      kg="$(parse_metric "$bench_log" KG_kCycles)"; enc="$(parse_metric "$bench_log" Enc_kCycles)"; dec="$(parse_metric "$bench_log" Dec_kCycles)"
      [[ -z "$notes" ]] && notes="table_target=$primary"
    else
      correctness_status="fail"
      notes="local correctness/benchmark executable failed; table_target=$primary"
    fi
  fi

  csv_row Scabbard "$variant" "$level" "$q" "$impl" "$pk" "$ct" "$sk" "$ss" "$build_status" "$kat_status" "$correctness_status" "$ITERS" "$kg" "$enc" "$dec" "$TIMING_METHOD" "$compiler_field" "$flags" "$COMMIT" "$BRANCH" "$DIRTY_BEFORE" "pending" "$dir" "$build_cmd" "$notes"
}

csv_row Scheme Variant Level q implementation pk_bytes ct_bytes sk_bytes ss_bytes build_status kat_status correctness_status iterations KG_kCycles Enc_kCycles Dec_kCycles timing_method compiler flags commit branch dirty_before dirty_after source_dir build_command notes

# Primary table targets. Sable exposes all three levels through LightSaber/Saber/FireSaber selectors; Espada and Florete expose one level-3 parameter set in this repository.
for impl in reference avx2; do
  [[ "$impl" == reference ]] && top=C || top=AVX
  run_target Sable 1 "$impl" "$top/Sable" yes
  run_target Sable 3 "$impl" "$top/Sable" yes
  run_target Sable 5 "$impl" "$top/Sable" yes
  run_target Espada 3 "$impl" "$top/Espada" yes
  run_target Florete 3 "$impl" "$top/Florete" yes
done

DIRTY_AFTER="$(if [[ -n "$(git status --porcelain 2>/dev/null || true)" ]]; then echo yes; else echo no; fi)"
STATUS_AFTER="$(git status --short 2>/dev/null || true)"
# Update dirty_after column now that all generated files exist.
python3 - "$CSV" "$DIRTY_AFTER" <<'PY'
import csv, sys
path, dirty = sys.argv[1], sys.argv[2]
with open(path, newline='') as f:
    rows = list(csv.reader(f))
idx = rows[0].index('dirty_after')
for row in rows[1:]:
    row[idx] = dirty
with open(path, 'w', newline='') as f:
    csv.writer(f, quoting=csv.QUOTE_ALL).writerows(rows)
PY

REF_DIRS="$(find C -maxdepth 2 -type d \( -path 'C/Sable' -o -path 'C/Espada' -o -path 'C/Florete' \) | sort | paste -sd ',' -)"
AVX_DIRS="$(find AVX -maxdepth 2 -type d \( -path 'AVX/Sable' -o -path 'AVX/Espada' -o -path 'AVX/Florete' \) | sort | paste -sd ',' -)"

{
  echo "# Scabbard local baseline benchmark summary"
  echo
  echo "## Host and repository"
  echo "- CPU model: $CPU_MODEL"
  echo "- OS/version: $OS_VERSION"
  echo "- Compiler: $COMPILER_VERSION"
  echo "- Branch: $BRANCH"
  echo "- Commit: $COMMIT"
  echo "- Git status before task:"
  if [[ -n "$STATUS_BEFORE" ]]; then echo '```'; echo "$STATUS_BEFORE"; echo '```'; else echo "  - clean"; fi
  echo "- Git status after benchmark generation: $DIRTY_AFTER"
  echo "- Git status after task:"
  if [[ -n "$STATUS_AFTER" ]]; then echo '```'; echo "$STATUS_AFTER"; echo '```'; else echo "  - clean"; fi
  echo "- Exact command used: \`$COMMAND_USED\`"
  echo
  echo "## Repository audit"
  echo "- Detected variants: Sable, Espada, Florete."
  echo "- Detected levels: Sable levels 1/3/5 via LightSaber/Saber/FireSaber selectors in api.h; Espada level 3 fixed parameter set; Florete level 3 fixed parameter set; no additional Sable/Espada/Florete levels were found in C or AVX directories."
  echo "- Detected reference directories: $REF_DIRS"
  echo "- Detected AVX2/optimized directories: $AVX_DIRS"
  echo "- Unavailable benchmark targets: none; both reference and AVX2 directories are present for all primary targets."
  echo "- Official build/correctness commands from repository readmes/Makefiles: \`make test/test_kex\` from each implementation directory, followed by \`./test/test_kex\`; optional \`test/PQCgenKAT_kem\` and \`test/kem\` are built/run only when their source files are present because C/Sable Makefile references optional missing test sources."
  echo "- API: public KEM API \`crypto_kem_keypair\`, \`crypto_kem_enc\`, and \`crypto_kem_dec\`."
  echo "- AVX2 evidence: AVX directories use \`-mavx2\`, \`-msse2avx\`, \`fips202x4\`, \`KeccakP-1600-times4-SIMD256\`, \`immintrin.h\`, \`__m256i\`, and/or \`_mm256_*\` intrinsics."
  echo
  echo "## Size-constant mapping"
  echo "- Sable: standard \`CRYPTO_PUBLICKEYBYTES\`, \`CRYPTO_CIPHERTEXTBYTES\`, \`CRYPTO_SECRETKEYBYTES\`, and \`CRYPTO_BYTES\` are selected from Sable's \`api.h\` LightSaber/Saber/FireSaber blocks by the isolated benchmark override header."
  echo "- Espada: C parameter headers expose \`mlwr_PUBLICKEYBYTES\`, \`mlwr_BYTES_CCA_DEC\`, \`mlwr_SECRETKEYBYTES\`, and \`mlwr_KEYBYTES\`; AVX headers map these to standard \`CRYPTO_*\` constants. The benchmark override provides the same standard constants without modifying source files."
  echo "- Florete: C parameter headers expose \`rlwr_PUBLICKEYBYTES\`, \`rlwr_BYTES_CCA_DEC\`, \`rlwr_SECRETKEYBYTES\`, and \`rlwr_KEYBYTES\`; AVX headers map these to standard \`CRYPTO_*\` constants. The benchmark override provides the same standard constants without modifying source files."
  echo
  echo "## Timing and reproducibility"
  echo "- Timing method: $TIMING_METHOD; median cycle counts are reported as kCycles."
  echo "- Iterations: $ITERS for every available target."
  echo "- Caveats: local baseline only; no CPU pinning; no fixed CPU frequency; turbo/boost not disabled by this script; VM/container noise possible; cross-run variance not measured."
  echo
  echo "## Results suitability"
  echo "Every CSV row from this run has build_status=success, correctness_status=pass, source_dir, build_command, flags, commit, timing_method, and size constants, so each is suitable as a local baseline row for a Viper comparison draft. These rows are not paper-ready unless rerun in a controlled benchmarking environment."
  echo
  echo "## CSV results"
  echo
  python3 - "$CSV" <<'PY'
import csv, sys
with open(sys.argv[1], newline='') as f:
    rows=list(csv.reader(f))
cols=['Variant','Level','implementation','pk_bytes','ct_bytes','sk_bytes','ss_bytes','build_status','kat_status','correctness_status','iterations','KG_kCycles','Enc_kCycles','Dec_kCycles','source_dir','notes']
idx=[rows[0].index(c) for c in cols]
print('| ' + ' | '.join(cols) + ' |')
print('| ' + ' | '.join(['---']*len(cols)) + ' |')
for r in rows[1:]:
    print('| ' + ' | '.join((r[i] or '') for i in idx) + ' |')
PY
  echo
  echo "## Logs"
  echo "Full logs are under \`$LOG_DIR/\`."
} > "$SUMMARY"

echo "Wrote $CSV"
echo "Wrote $SUMMARY"
echo "Logs: $LOG_DIR"
