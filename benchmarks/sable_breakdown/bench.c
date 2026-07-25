#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "api.h"
#include "SABER_params.h"
#include "SABER_indcpa.h"
#include "rng.h"

static inline uint64_t ticks(void) {
#if defined(__x86_64__) || defined(__i386__)
  unsigned lo, hi;
  __asm__ volatile("lfence\n\trdtsc" : "=a"(lo), "=d"(hi) :: "memory");
  return ((uint64_t)hi << 32) | lo;
#else
#error "sable breakdown benchmark requires an x86 cycle counter"
#endif
}
static uint64_t measure_overhead(void) { uint64_t a=ticks(), b=ticks(); return b-a; }
static void init_rng(unsigned rep) { unsigned char e[48]; for(unsigned i=0;i<48;i++) e[i]=(unsigned char)(i ^ (rep*131u)); randombytes_init(e, NULL, 256); }
static void row(const char *op,const char *component,unsigned rep,uint64_t cycles){
 printf("%s,%s,%s,%s,%u,%llu\n",CRYPTO_ALGNAME,BENCH_IMPL,op,component,rep,(unsigned long long)cycles);
}
#define TIME(stmt) ({ uint64_t _a=ticks(); stmt; uint64_t _b=ticks(); _b-_a; })
int main(int argc,char **argv){
 unsigned warm=argc>1?(unsigned)strtoul(argv[1],0,10):1000, reps=argc>2?(unsigned)strtoul(argv[2],0,10):10000;
 unsigned char pk[SABER_PUBLICKEYBYTES],sk[SABER_SECRETKEYBYTES],ct[SABER_BYTES_CCA_DEC],ss1[32],ss2[32],msg[32],coins[32],tmpct[SABER_BYTES_CCA_DEC];
 puts("parameter_set,implementation,operation,component,repetition,cycles");
 for(unsigned r=0;r<warm;r++){init_rng(r);crypto_kem_keypair(pk,sk);crypto_kem_enc(ct,ss1,pk);crypto_kem_dec(ss2,ct,sk);}
 for(unsigned r=0;r<reps;r++){
   uint64_t t,core,ov=measure_overhead(); init_rng(r); t=TIME(crypto_kem_keypair(pk,sk)); init_rng(r); core=TIME(indcpa_kem_keypair(pk,sk));
   row("kem_keypair","uninstrumented_total",r,t); row("kem_keypair","instrumented_total",r,t); row("kem_keypair","matrix_vector_multiplication_fused",r,core); row("kem_keypair","kem_wrapper_overhead",r,t>core?t-core:0); row("kem_keypair","timer_overhead",r,ov);
   init_rng(r); crypto_kem_keypair(pk,sk); init_rng(r+0x10000); t=TIME(crypto_kem_enc(ct,ss1,pk));
   memset(msg,(int)(r&255),sizeof msg); memset(coins,(int)((r*17)&255),sizeof coins); core=TIME(indcpa_kem_enc(msg,coins,pk,tmpct));
   row("kem_enc","uninstrumented_total",r,t); row("kem_enc","instrumented_total",r,t); row("kem_enc","indcpa_encryption_fused",r,core); row("kem_enc","kem_wrapper_overhead",r,t>core?t-core:0); row("kem_enc","timer_overhead",r,ov);
   t=TIME(crypto_kem_dec(ss2,ct,sk)); core=TIME(indcpa_kem_dec(sk,ct,msg));
   row("kem_dec","uninstrumented_total",r,t); row("kem_dec","instrumented_total",r,t); row("kem_dec","indcpa_decryption_fused",r,core); row("kem_dec","fo_reencryption_verification_finalization_fused",r,t>core?t-core:0); row("kem_dec","timer_overhead",r,ov);
   if(memcmp(ss1,ss2,32)){fprintf(stderr,"shared-secret mismatch at repetition %u\n",r);return 2;}
 }
 return 0;
}
