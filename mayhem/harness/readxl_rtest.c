/*
 * readxl_rtest: embedded-R runner for mayhem/test.sh. Starts R in-process (like the fuzz harnesses),
 * then sources the R script named by argv[1] with the remaining args available as commandArgs().
 * test.sh runs upstream's testthat suite through it against the normally-built readxl, so the
 * suite exercises a project-built executable (a neutered runner prints no results and the oracle fails).
 */
#include <stdio.h>
#include <stdlib.h>
#include <Rinternals.h>
#include <Rembedded.h>
#include <R_ext/Parse.h>

int main(int argc, char **argv) {
  if (argc < 2) { fprintf(stderr, "usage: %s script.R [args...]\n", argv[0]); return 2; }
  /* what Debian's R front-end script exports before starting R */
  setenv("R_HOME", R_HOME_DIR, 0);
  setenv("R_SHARE_DIR", R_SHARE_DIR_, 0);
  setenv("R_INCLUDE_DIR", R_INCLUDE_DIR_, 0);
  setenv("R_DOC_DIR", R_DOC_DIR_, 0);
  setenv("READXL_RTEST_SCRIPT", argv[1], 1);
  char *rargv[] = {"R", "--vanilla", "--quiet", "--no-save", "--no-echo", NULL};
  Rf_initEmbeddedR(5, rargv);
  ParseStatus st;
  SEXP src = PROTECT(Rf_mkString("source(Sys.getenv('READXL_RTEST_SCRIPT'))"));
  SEXP ex = PROTECT(R_ParseVector(src, -1, &st, R_NilValue));
  int err = 0;
  R_tryEval(VECTOR_ELT(ex, 0), R_GlobalEnv, &err);
  UNPROTECT(2);
  Rf_endEmbeddedR(0);
  return err ? 1 : 0;
}
