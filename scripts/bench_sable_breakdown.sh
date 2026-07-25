#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd); levels=all; impl=all; warmup=1000; reps=10000; cpu=0; output="$ROOT/results/sable_breakdown"
while (($#)); do case "$1" in --levels) levels=$2;shift 2;; --impl) impl=$2;shift 2;; --warmup) warmup=$2;shift 2;; --reps) reps=$2;shift 2;; --cpu) cpu=$2;shift 2;; --output) output=$2;shift 2;; -h|--help) sed -n '2,16p' "$0";exit;; *) echo "unknown option: $1" >&2;exit 2;; esac;done
stamp=$(date -u +%Y%m%dT%H%M%SZ); out="${output}_${stamp}"; mkdir -p "$out/bin"; exec > >(tee "$out/run.log") 2>&1
case "$levels" in all) level_list="LightSaber Saber FireSaber";; *) level_list=${levels//,/ };; esac
case "$impl" in all) impl_list="ref avx2";; *) impl_list=${impl//,/ };; esac
{
 echo "timestamp_utc=$stamp"; echo "git_commit=$(git -C "$ROOT" rev-parse HEAD)"; echo "host=$(uname -a)"; echo "compiler=$(cc --version | head -1)"; echo "levels=$level_list"; echo "implementations=$impl_list"; echo "warmup=$warmup";echo "repetitions=$reps";echo "cpu=$cpu"; echo "rng=repository AES-CTR DRBG, deterministically reinitialized outside timed regions";
} > "$out/metadata.txt"
: > "$out/correctness.txt"; : > "$out/native_raw.csv"; first=1
sources_ref='pack_unpack.c poly.c rng.c fips202.c verify.c cbd.c SABER_indcpa.c kem.c'
sources_avx='pack_unpack.c poly.c verify.c fips202.c fips202x4.c SABER_indcpa.c kem.c cbd.c crypto_stream_aes256ctr.c keccak4x/KeccakP-1600-times4-SIMD256.c rng.c cpucycles.c'
for implementation in $impl_list; do
 case "$implementation" in ref) dir="$ROOT/C/Sable"; sources=$sources_ref; flags='';; avx2) dir="$ROOT/AVX/Sable"; sources=$sources_avx; flags='-mavx2 -msse2avx -maes'; grep -qw avx2 /proc/cpuinfo || { echo 'avx2 unavailable: skipped' | tee -a "$out/metadata.txt";continue;};; *) echo "invalid implementation: $implementation";exit 2;; esac
 # The repository's official correctness entry point is test/test_kex.
 (cd "$dir"; cc -O3 -fcommon $flags $sources test/test_kex.c -lcrypto -o "$out/bin/correctness-$implementation"; taskset -c "$cpu" "$out/bin/correctness-$implementation") >> "$out/correctness.txt" 2>&1
 for level in $level_list; do
  case "$level" in LightSaber|Saber|FireSaber) :;; *) echo "invalid formal parameter set: $level";exit 2;; esac
  bin="$out/bin/bench-$implementation-$level"
  (cd "$dir"; cc -O3 -fcommon $flags -DSABER_TYPE="$level" -DBENCH_IMPL='"'$implementation'"' -I. $sources "$ROOT/benchmarks/sable_breakdown/bench.c" -lcrypto -o "$bin")
  tmp="$out/$implementation-$level.csv"; taskset -c "$cpu" "$bin" "$warmup" "$reps" > "$tmp"
  if ((first));then cat "$tmp" >> "$out/native_raw.csv";first=0;else tail -n +2 "$tmp" >> "$out/native_raw.csv";fi
 done
done
python3 "$ROOT/benchmark_breakdown/normalize_raw.py" --input "$out/native_raw.csv" --output "$out/raw.csv"
python3 "$ROOT/benchmark_breakdown/breakdown_stats.py" \
  --input "$out/raw.csv" --summary-csv "$out/summary.csv" --summary-md "$out/summary.md"
rm -rf "$out/bin" "$out"/ref-*.csv "$out"/avx2-*.csv
echo "results: $out"
