# Scabbard local baseline benchmark summary

## Host and repository
- CPU model: Intel(R) Xeon(R) CPU E5-2673 v4 @ 2.30GHz
- OS/version: PRETTY_NAME="Ubuntu 24.04.4 LTS";NAME="Ubuntu";VERSION_ID="24.04";VERSION="24.04.4 LTS (Noble Numbat)";VERSION_CODENAME=noble;ID=ubuntu;ID_LIKE=debian;HOME_URL="https://www.ubuntu.com/";SUPPORT_URL="https://help.ubuntu.com/";BUG_REPORT_URL="https://bugs.launchpad.net/ubuntu/";PRIVACY_POLICY_URL="https://www.ubuntu.com/legal/terms-and-policies/privacy-policy";UBUNTU_CODENAME=noble;LOGO=ubuntu-logo
- Compiler: gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0
- Branch: work
- Commit: 4b2b5dee2f06a9771353183b0dc8e3598e591818
- Git status before task:
```
?? bench_scabbard_baseline/
?? scripts/
```
- Git status after benchmark generation: yes
- Git status after task:
```
?? bench_scabbard_baseline/
?? scripts/
```
- Exact command used: `ITERS=1000 bash scripts/bench_scabbard_all.sh`

## Repository audit
- Detected variants: Sable, Espada, Florete.
- Detected levels: Sable levels 1/3/5 via LightSaber/Saber/FireSaber selectors in api.h; Espada level 3 fixed parameter set; Florete level 3 fixed parameter set; no additional Sable/Espada/Florete levels were found in C or AVX directories.
- Detected reference directories: C/Espada,C/Florete,C/Sable
- Detected AVX2/optimized directories: AVX/Espada,AVX/Florete,AVX/Sable
- Unavailable benchmark targets: none; both reference and AVX2 directories are present for all primary targets.
- Official build/correctness commands from repository readmes/Makefiles: `make test/test_kex` from each implementation directory, followed by `./test/test_kex`; optional `test/PQCgenKAT_kem` and `test/kem` are built/run only when their source files are present because C/Sable Makefile references optional missing test sources.
- API: public KEM API `crypto_kem_keypair`, `crypto_kem_enc`, and `crypto_kem_dec`.
- AVX2 evidence: AVX directories use `-mavx2`, `-msse2avx`, `fips202x4`, `KeccakP-1600-times4-SIMD256`, `immintrin.h`, `__m256i`, and/or `_mm256_*` intrinsics.

## Size-constant mapping
- Sable: standard `CRYPTO_PUBLICKEYBYTES`, `CRYPTO_CIPHERTEXTBYTES`, `CRYPTO_SECRETKEYBYTES`, and `CRYPTO_BYTES` are selected from Sable's `api.h` LightSaber/Saber/FireSaber blocks by the isolated benchmark override header.
- Espada: C parameter headers expose `mlwr_PUBLICKEYBYTES`, `mlwr_BYTES_CCA_DEC`, `mlwr_SECRETKEYBYTES`, and `mlwr_KEYBYTES`; AVX headers map these to standard `CRYPTO_*` constants. The benchmark override provides the same standard constants without modifying source files.
- Florete: C parameter headers expose `rlwr_PUBLICKEYBYTES`, `rlwr_BYTES_CCA_DEC`, `rlwr_SECRETKEYBYTES`, and `rlwr_KEYBYTES`; AVX headers map these to standard `CRYPTO_*` constants. The benchmark override provides the same standard constants without modifying source files.

## Timing and reproducibility
- Timing method: rdtsc_rdtscp_lfence_median_cycles; median cycle counts are reported as kCycles.
- Iterations: 1000 for every available target.
- Caveats: local baseline only; no CPU pinning; no fixed CPU frequency; turbo/boost not disabled by this script; VM/container noise possible; cross-run variance not measured.

## Results suitability
Every CSV row from this run has build_status=success, correctness_status=pass, source_dir, build_command, flags, commit, timing_method, and size constants, so each is suitable as a local baseline row for a Viper comparison draft. These rows are not paper-ready unless rerun in a controlled benchmarking environment.

## CSV results

| Variant | Level | implementation | pk_bytes | ct_bytes | sk_bytes | ss_bytes | build_status | kat_status | correctness_status | iterations | KG_kCycles | Enc_kCycles | Dec_kCycles | source_dir | notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sable | 1 | reference | 608 | 672 | 1376 | 32 | success | pass | pass | 1000 | 88.046 | 84.049 | 78.525 | C/Sable | table_target=yes |
| Sable | 3 | reference | 896 | 1024 | 2016 | 32 | success | pass | pass | 1000 | 146.944 | 145.553 | 143.046 | C/Sable | table_target=yes |
| Sable | 5 | reference | 1312 | 1376 | 2912 | 32 | success | pass | pass | 1000 | 210.766 | 229.054 | 229.142 | C/Sable | table_target=yes |
| Espada | 3 | reference | 1280 | 1696 | 1728 | 32 | success | pass | pass | 1000 | 345.014 | 347.949 | 333.695 | C/Espada | table_target=yes |
| Florete | 3 | reference | 896 | 1248 | 1152 | 32 | success | pass | pass | 1000 | 125.577 | 125.249 | 150.119 | C/Florete | table_target=yes |
| Sable | 1 | avx2 | 608 | 672 | 1376 | 32 | success | pass | pass | 1000 | 69.184 | 61.286 | 49.005 | AVX/Sable | table_target=yes |
| Sable | 3 | avx2 | 896 | 1024 | 2016 | 32 | success | pass | pass | 1000 | 109.281 | 99.518 | 86.118 | AVX/Sable | table_target=yes |
| Sable | 5 | avx2 | 1312 | 1376 | 2912 | 32 | success | pass | pass | 1000 | 150.208 | 145.530 | 132.710 | AVX/Sable | table_target=yes |
| Espada | 3 | avx2 | 1280 | 1696 | 1728 | 32 | success | pass | pass | 1000 | 287.031 | 288.483 | 266.373 | AVX/Espada | table_target=yes |
| Florete | 3 | avx2 | 896 | 1248 | 1152 | 32 | success | pass | pass | 1000 | 103.388 | 114.908 | 115.194 | AVX/Florete | table_target=yes |

## Logs
Full logs are under `bench_scabbard_baseline/results/logs/`.
