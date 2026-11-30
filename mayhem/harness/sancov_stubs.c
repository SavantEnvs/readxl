// Weak no-op SanCov callbacks for the -standalone (no libFuzzer) binaries. readxl.so and the harness
// objects are always compiled with -fsanitize=fuzzer-no-link, which references these callbacks. With
// the default ASan+UBSan build the sanitizer runtime already provides (weak) definitions; with an
// empty SANITIZER_FLAGS nothing would, so these keep the standalone binaries linkable and loadable.
#include <stddef.h>
#include <stdint.h>
#define W __attribute__((weak, visibility("default")))
W void __sanitizer_cov_8bit_counters_init(uint8_t *b, uint8_t *e) { (void)b; (void)e; }
W void __sanitizer_cov_bool_flag_init(uint8_t *b, uint8_t *e) { (void)b; (void)e; }
W void __sanitizer_cov_pcs_init(const uintptr_t *b, const uintptr_t *e) { (void)b; (void)e; }
W void __sanitizer_cov_trace_pc_guard_init(uint32_t *b, uint32_t *e) { (void)b; (void)e; }
W void __sanitizer_cov_trace_pc_guard(uint32_t *g) { (void)g; }
W void __sanitizer_cov_trace_pc_indir(uintptr_t c) { (void)c; }
W void __sanitizer_cov_trace_cmp1(uint8_t a, uint8_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_cmp2(uint16_t a, uint16_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_cmp4(uint32_t a, uint32_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_cmp8(uint64_t a, uint64_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_const_cmp1(uint8_t a, uint8_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_const_cmp2(uint16_t a, uint16_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_const_cmp4(uint32_t a, uint32_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_const_cmp8(uint64_t a, uint64_t b) { (void)a; (void)b; }
W void __sanitizer_cov_trace_switch(uint64_t v, uint64_t *c) { (void)v; (void)c; }
W void __sanitizer_cov_trace_div4(uint32_t v) { (void)v; }
W void __sanitizer_cov_trace_div8(uint64_t v) { (void)v; }
W void __sanitizer_cov_trace_gep(uintptr_t i) { (void)i; }
// stack-depth tracking (part of -fsanitize=fuzzer-no-link) writes this thread-local
W __attribute__((tls_model("initial-exec"))) __thread uintptr_t __sancov_lowest_stack;
