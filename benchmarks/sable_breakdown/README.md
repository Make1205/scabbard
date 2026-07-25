# Sable KEM component cycle benchmark

This opt-in benchmark covers the repository's three formal names (`LightSaber`, `Saber`, and `FireSaber`) in both real implementations: portable `C/Sable` (`ref`) and `AVX/Sable` (`avx2`). It does not alter the default parameter (`Saber`) or normal Makefile targets. The official correctness entry point, `test/test_kex`, runs before measurements for every selected implementation.

## Boundaries and fused code

The implementation fuses several requested phases, so this benchmark deliberately does not rewrite cryptographic code to manufacture artificial boundaries:

* `matrix_vector_multiplication_fused` calls `indcpa_kem_keypair`; it includes seed/hash expansion, `GenMatrix`, `GenSecret`, matrix-vector/polynomial multiplication and accumulation, reduction/rounding, and `POLSEC2BS`/`POLVEC2BS` packing.
* `indcpa_encryption_fused` calls `indcpa_kem_enc`; it includes public-key unpacking, `GenMatrix` (the transposed use occurs in the matrix-vector call), ephemeral `GenSecret`, matrix-vector multiplication, `InnerProd`/vector-vector multiplication, reduction/rounding, message encoding/reconciliation, and ciphertext packing.
* `indcpa_decryption_fused` calls `indcpa_kem_dec`; it includes ciphertext and secret-key unpacking, `InnerProd`, reduction, reconciliation, and `POL2MSG` decoding.
* `fo_reencryption_verification_finalization_fused` is the remainder of `crypto_kem_dec`: hash/coin derivation, deterministic `indcpa_kem_enc`, `verify`, rejection-key selection through `cmov`, and final hashing. `kem_wrapper_overhead` similarly contains the CCA/KEM work surrounding IND-CPA key generation or encryption.

These labels keep the optimized fusion intact and make the Reviewer C areas (matrix generation, polynomial/matrix-vector multiplication, rounding, packing, and FO work) explicit. Component values are paired measurements on identical deterministic DRBG streams; they are diagnostic rather than additive instruction-level attribution. Negative differences caused by paired-measurement noise are clamped to zero and remain visible through measurement residuals.

The serialized x86 counter is `LFENCE; RDTSC`; timer overhead is sampled for every repetition. The runner pins execution with `taskset`, stores every sample, and derives both CSV and Markdown from `raw.csv`, ensuring summaries remain consistent. No system RNG call occurs inside a timed benchmark region: the repository AES-CTR DRBG is reinitialized with fixed per-repetition entropy before operations. Ref and AVX2 receive the same streams.

## Run

```sh
./scripts/bench_sable_breakdown.sh --levels all --impl all --warmup 1000 --reps 10000 --cpu 0 --output results/sable_breakdown
```

For a quick build/correctness smoke check only, use `--warmup 1 --reps 2`. Output is written to a timestamped directory containing `metadata.txt`, `correctness.txt`, `raw.csv`, `summary.csv`, `summary.md`, and `run.log`. AVX2 is skipped (and recorded in metadata) when the host does not advertise AVX2. The counter is x86-only; cycle figures are not portable across machines, frequency states, compilers, or system load.
