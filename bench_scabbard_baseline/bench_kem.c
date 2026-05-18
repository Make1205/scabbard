#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "api.h"

#ifndef CRYPTO_PUBLICKEYBYTES
#error "CRYPTO_PUBLICKEYBYTES must be defined by the benchmark config"
#endif
#ifndef CRYPTO_SECRETKEYBYTES
#error "CRYPTO_SECRETKEYBYTES must be defined by the benchmark config"
#endif
#ifndef CRYPTO_CIPHERTEXTBYTES
#error "CRYPTO_CIPHERTEXTBYTES must be defined by the benchmark config"
#endif
#ifndef CRYPTO_BYTES
#error "CRYPTO_BYTES must be defined by the benchmark config"
#endif

static inline uint64_t bench_rdtsc_start(void) {
  unsigned int lo, hi;
  __asm__ __volatile__("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
  return ((uint64_t)hi << 32) | lo;
}

static inline uint64_t bench_rdtsc_stop(void) {
  unsigned int lo, hi;
  __asm__ __volatile__("rdtscp\n\tlfence" : "=a"(lo), "=d"(hi) :: "rcx", "memory");
  return ((uint64_t)hi << 32) | lo;
}

static int cmp_u64(const void *a, const void *b) {
  const uint64_t va = *(const uint64_t *)a;
  const uint64_t vb = *(const uint64_t *)b;
  return (va > vb) - (va < vb);
}

static double median_kcycles(uint64_t *values, size_t n) {
  qsort(values, n, sizeof(values[0]), cmp_u64);
  if (n == 0) {
    return 0.0;
  }
  if ((n & 1u) != 0u) {
    return (double)values[n / 2] / 1000.0;
  }
  return ((double)values[(n / 2) - 1] + (double)values[n / 2]) / 2000.0;
}

static void *xcalloc(size_t count, size_t size) {
  void *p = calloc(count, size);
  if (p == NULL) {
    fprintf(stderr, "allocation failed\n");
    exit(2);
  }
  return p;
}

int main(int argc, char **argv) {
  size_t iters = 1000;
  if (argc > 1) {
    char *end = NULL;
    unsigned long parsed = strtoul(argv[1], &end, 10);
    if (end == argv[1] || *end != '\0' || parsed == 0) {
      fprintf(stderr, "usage: %s [positive_iterations]\n", argv[0]);
      return 2;
    }
    iters = (size_t)parsed;
  }

  unsigned char *pk = xcalloc(CRYPTO_PUBLICKEYBYTES, 1);
  unsigned char *sk = xcalloc(CRYPTO_SECRETKEYBYTES, 1);
  unsigned char *ct = xcalloc(CRYPTO_CIPHERTEXTBYTES, 1);
  unsigned char *ss_enc = xcalloc(CRYPTO_BYTES, 1);
  unsigned char *ss_dec = xcalloc(CRYPTO_BYTES, 1);
  uint64_t *kg = xcalloc(iters, sizeof(uint64_t));
  uint64_t *enc = xcalloc(iters, sizeof(uint64_t));
  uint64_t *dec = xcalloc(iters, sizeof(uint64_t));

  if (crypto_kem_keypair(pk, sk) != 0) {
    fprintf(stderr, "crypto_kem_keypair failed during correctness check\n");
    return 10;
  }
  if (crypto_kem_enc(ct, ss_enc, pk) != 0) {
    fprintf(stderr, "crypto_kem_enc failed during correctness check\n");
    return 11;
  }
  if (crypto_kem_dec(ss_dec, ct, sk) != 0) {
    fprintf(stderr, "crypto_kem_dec failed during correctness check\n");
    return 12;
  }
  if (memcmp(ss_enc, ss_dec, CRYPTO_BYTES) != 0) {
    fprintf(stderr, "shared-secret mismatch during correctness check\n");
    return 13;
  }

  for (size_t i = 0; i < iters; i++) {
    uint64_t start = bench_rdtsc_start();
    int rc = crypto_kem_keypair(pk, sk);
    uint64_t stop = bench_rdtsc_stop();
    if (rc != 0) return 20;
    kg[i] = stop - start;

    start = bench_rdtsc_start();
    rc = crypto_kem_enc(ct, ss_enc, pk);
    stop = bench_rdtsc_stop();
    if (rc != 0) return 21;
    enc[i] = stop - start;

    start = bench_rdtsc_start();
    rc = crypto_kem_dec(ss_dec, ct, sk);
    stop = bench_rdtsc_stop();
    if (rc != 0) return 22;
    dec[i] = stop - start;
    if (memcmp(ss_enc, ss_dec, CRYPTO_BYTES) != 0) return 23;
  }

  printf("correctness_status,pass\n");
  printf("iterations,%zu\n", iters);
  printf("pk_bytes,%d\n", CRYPTO_PUBLICKEYBYTES);
  printf("ct_bytes,%d\n", CRYPTO_CIPHERTEXTBYTES);
  printf("sk_bytes,%d\n", CRYPTO_SECRETKEYBYTES);
  printf("ss_bytes,%d\n", CRYPTO_BYTES);
  printf("KG_kCycles,%.3f\n", median_kcycles(kg, iters));
  printf("Enc_kCycles,%.3f\n", median_kcycles(enc, iters));
  printf("Dec_kCycles,%.3f\n", median_kcycles(dec, iters));

  free(pk);
  free(sk);
  free(ct);
  free(ss_enc);
  free(ss_dec);
  free(kg);
  free(enc);
  free(dec);
  return 0;
}
