/*
 * Shared embedded-R driver for the readxl fuzz harnesses.
 *
 * readxl's native code (vendored libxls, rapidxml, the Xls/Xlsx readers, Decrypt.cpp) is only
 * reachable through its R API: every C/C++ entry point takes and returns R objects (cpp11), and the
 * xlsx path calls back into R (utils::unzip/unz) for zip extraction. So each harness embeds R once
 * (LLVMFuzzerInitialize), loads the sanitizer-instrumented readxl from READXL_RLIB, and per input
 * writes the bytes to a scratch file and calls one R closure, FUZZ_R_BODY, on its path.
 *
 * State kept across inputs, on purpose: the R interpreter itself (its heap is garbage-collected) and
 * the loaded namespaces. Nothing an input can change persists: the scratch file is rewritten for every
 * input, the closure is fixed, and R-level errors/warnings are caught inside the closure.
 * R signals malformed spreadsheets as R errors (longjmp to the top-level context, readxl's own error
 * contract); R_tryEvalSilent is R's documented embedding API for evaluating a call under that context.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CSTACK_DEFNS 1
#include <Rinternals.h>
#include <Rembedded.h>
#include <Rinterface.h>
#include <R_ext/Parse.h>

#ifndef READXL_RLIB
#error "READXL_RLIB (the R library holding the instrumented readxl) must be defined"
#endif
#ifndef R_HOME_DIR
#error "R_HOME_DIR must be defined"
#endif

static char fuzz_path[4096];
static SEXP fuzz_fn = NULL;

static SEXP fuzz_eval_string(const char *code) {
  ParseStatus st;
  SEXP src = PROTECT(Rf_mkString(code));
  SEXP exprs = PROTECT(R_ParseVector(src, -1, &st, R_NilValue));
  if (st != PARSE_OK) {
    fprintf(stderr, "embedded R: parse error in harness code\n");
    abort();
  }
  SEXP val = R_NilValue;
  for (R_xlen_t i = 0; i < Rf_xlength(exprs); i++) {
    int err = 0;
    val = R_tryEvalSilent(VECTOR_ELT(exprs, i), R_GlobalEnv, &err);
    if (err) {
      fprintf(stderr, "embedded R: harness setup failed: %s\n", R_curErrorBuf());
      abort();
    }
  }
  UNPROTECT(2);
  return val;
}

int LLVMFuzzerInitialize(int *argc, char ***argv) {
  (void)argc; (void)argv;
  /* what Debian's R front-end script exports before starting R */
  setenv("R_HOME", R_HOME_DIR, 0);
  setenv("R_SHARE_DIR", R_SHARE_DIR_, 0);
  setenv("R_INCLUDE_DIR", R_INCLUDE_DIR_, 0);
  setenv("R_DOC_DIR", R_DOC_DIR_, 0);
  char *rargv[] = {"R", "--vanilla", "--quiet", "--no-save", "--no-echo", NULL};
  R_SignalHandlers = 0;               /* leave SIGSEGV/SIGINT to libFuzzer and the sanitizers */
  Rf_initEmbeddedR(5, rargv);
  R_CStackLimit = (uintptr_t)-1;      /* sanitizer frames are bigger than R's stack estimate */
  R_Interactive = FALSE;              /* never prompt (e.g. for a password) */

  const char *tmp = getenv("TMPDIR");
  if (!tmp || !*tmp) tmp = "/tmp";
  snprintf(fuzz_path, sizeof fuzz_path, "%s/readxl-fuzz-%ld%s", tmp, (long)getpid(), FUZZ_SUFFIX);

  fuzz_eval_string(
      ".libPaths(c('" READXL_RLIB "', .libPaths()))\n"
      "suppressPackageStartupMessages({ library(readxl); library(tibble) })\n"
      "options(readxl.show_progress = FALSE, warn = -1)\n");
  fuzz_fn = fuzz_eval_string("function(p) {\n" FUZZ_R_BODY "\n invisible(NULL) }");
  R_PreserveObject(fuzz_fn);
  return 0;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  FILE *f = fopen(fuzz_path, "wb");
  if (!f) { perror(fuzz_path); abort(); }
  if (size && fwrite(data, 1, size, f) != size) { perror("fwrite"); abort(); }
  fclose(f);

  SEXP call = PROTECT(Rf_lang2(fuzz_fn, Rf_mkString(fuzz_path)));
  int err = 0;
  R_tryEvalSilent(call, R_GlobalEnv, &err);
  UNPROTECT(1);
  return 0;
}
