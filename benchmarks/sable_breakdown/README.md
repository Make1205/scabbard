# Sable KEM component cycle benchmark

## Coverage and output

The opt-in benchmark covers the repository's formal parameter sets in security-level order: `LightSaber`, `Saber`, and `FireSaber`. It runs the real portable implementation in `C/Sable` as `ref` and, when supported by the host, the real implementation in `AVX/Sable` as `avx2`. Normal builds still default to `Saber`. The repository correctness entry point `test/test_kex` runs before measurement.

A successful run produces `metadata.txt`, `correctness.txt`, `native_raw.csv`, standardized `raw.csv`, `summary.csv`, `summary.md`, and `run.log`. `native_raw.csv` preserves the benchmark driver's original output and is never overwritten by normalization. Standard `raw.csv` has exactly:

```text
parameter_set,implementation,operation,component,repetition,cycles
```

Each measured component and accounting item has one cycles sample per repetition. Public parameter names are used consistently; operations are `kem_keypair`, `kem_enc`, and `kem_dec`; implementations are `ref` and `avx2`. Accounting names are normalized to `uninstrumented total`, `instrumented total`, `component sum`, `residual cycles`, and `timer overhead`.

`summary.csv` contains parameter set, implementation, operation, component, samples, median, arithmetic mean, minimum, maximum, linearly interpolated p25/p75, population standard deviation, and percentage of operation. Median is the primary reported statistic. The percentage denominator is always the matching **uninstrumented total median**, matching the other project summaries; instrumented total is the same operation with measurement hooks/accounting enabled.

For every aligned `(parameter_set, implementation, operation, repetition)`, normalization strictly derives:

```text
component sum = sum(all measured, mutually exclusive non-accounting components)
residual cycles = instrumented total - component sum - timer overhead
```

These derived per-repetition values are summarized only afterward. A negative residual is retained and warned about, never clamped. Consequently, adding independent component medians is not an exact total and is not used as accounting. The validator rejects empty/malformed input, invalid measured cycles, duplicate samples, unknown operations or parameter sets, missing totals/operations, misaligned repetition sets/counts, conflicting supplied accounting, and undefined percentages. Summary files are atomically installed only after validation.

## Instrumentation boundaries and ordering

The implementation fuses stages; the benchmark does not rewrite cryptographic code to manufacture artificial boundaries:

* KeyGen `matrix_vector_multiplication_fused` calls `indcpa_kem_keypair` and includes seed/hash expansion, `GenMatrix`, `GenSecret`, matrix-vector/polynomial multiplication and accumulation, reduction/rounding, and `POLSEC2BS`/`POLVEC2BS` packing.
* Encapsulation `indcpa_encryption_fused` calls `indcpa_kem_enc` and includes public-key unpacking, transposed matrix use, ephemeral sampling, matrix-vector multiplication, `InnerProd`, reduction/rounding, message encoding/reconciliation, and ciphertext packing.
* Decapsulation `indcpa_decryption_fused` calls `indcpa_kem_dec` and includes ciphertext/secret-key unpacking, `InnerProd`, reduction, reconciliation, and `POL2MSG`. `fo_reencryption_verification_finalization_fused` contains derivation, deterministic re-encryption, verification, rejection selection, and final hashing.

The summary generator defines explicit execution order for these current fused labels, followed by accounting order; it does not alphabetize algorithm phases. Components whose complete sample set is zero remain in `raw.csv` and `summary.csv` but are hidden from Markdown unless `--include-zero-components` is supplied. Unknown non-accounting component labels are retained after known execution-ordered labels, which is a documented coverage limitation rather than invented attribution.

## Commands

Complete run (formal performance must be run on the designated local test host):

```sh
./scripts/bench_sable_breakdown.sh --levels all --impl all --warmup 1000 --reps 10000 --cpu 0 --output results/sable_breakdown
```

Normalize existing native output without changing it, then generate summaries offline:

```sh
python3 benchmark_breakdown/normalize_raw.py --input /path/to/native_raw.csv --output /path/to/raw.csv
python3 benchmark_breakdown/breakdown_stats.py --input /path/to/raw.csv --summary-csv /path/to/summary.csv --summary-md /path/to/summary.md
```

To include all-zero components in Markdown, append `--include-zero-components` to the second command. The normalizer also accepts a directory of component CSV files and aggregates all `*.csv` files into a separate output. The x86 `LFENCE; RDTSC` measurements remain machine-specific; the repository DRBG is reinitialized deterministically outside timed regions, and AVX2 is skipped and recorded when unavailable.
