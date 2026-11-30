#!/usr/bin/env bash
#
# mayhem/build.sh — build this repo's fuzz harness(es). EDIT per repo.
#
# Runs inside the commit image (mayhem/Dockerfile) as `mayhem` in /mayhem. The base image
# (ghcr.io/savantenvs/base) already exports the build contract — use these, don't redefine:
#   CC, CXX             stock clang / clang++
#   LIB_FUZZING_ENGINE  -fsanitize=fuzzer   (link into each harness that has a LLVMFuzzer entry)
#   SANITIZER_FLAGS     -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer
#                       (ASan + UBSan, both set to HALT — so Mayhem catches memory AND UB defects)
#   DEBUG_FLAGS         -g -gdwarf-3   (DWARF debug info — always on for fuzz/standalone builds,
#                       independent of the sanitizer off-switch; DWARF version must be < 4)
#   RUST_DEBUG_FLAGS    -C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3
#                       (thread through RUSTFLAGS on every cargo-fuzz build)
#   GO_DEBUG_FLAGS      -gcflags=all=-N -l
#                       (thread through go build / go-fuzz-build so the linked ELF keeps symbols)
#   SRC                 /mayhem (the repo source)
#
# Contract: build EVERYTHING here — one runnable binary per fuzz harness, AND the project's test
# suite (so mayhem/test.sh only has to RUN it, never compile). Keep it ADDITIVE (build upstream as
# upstream documents; don't edit upstream files). IMPORTANT: build the PROJECT ITSELF with
# $SANITIZER_FLAGS and $DEBUG_FLAGS (not just the harness) so the fuzzed code is instrumented
# AND carries DWARF < 4 symbols — otherwise ASan/UBSan only see the harness, not the library
# you're trying to find bugs in, and backtraces won't resolve project source lines. Build the TEST
# suite with the project's NORMAL flags (a clean, independent build) so test.sh stays an honest
# functional oracle and won't false-fail on benign UB. Leave the test binary/runner where test.sh
# expects it.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs come from the ENVIRONMENT (overridable), with sane defaults — no if-statements,
# just parameter-expansion fallbacks. Default sanitizers are the base's ASan+UBSan (halting); override
# per build via the Dockerfile's `--build-arg SANITIZER_FLAGS="..."`.
# NB: SANITIZER_FLAGS uses `=` (no colon) on purpose — `=` only fills when the var is UNSET, so an
# explicit EMPTY value (`--build-arg SANITIZER_FLAGS=`) is honored and builds with NO sanitizers
# (useful when you want the program's natural crash / full backtrace, not an ASan report). The other
# knobs use `:=` (default on empty too). MAYHEM_JOBS sets build parallelism (falls back to nproc).
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
# DEBUG_FLAGS carries DWARF debug info INDEPENDENTLY of the sanitizer off-switch (so an empty
# SANITIZER_FLAGS still yields DWARF symbols). DWARF MUST be < 4 (Mayhem triage can't read >=4); clang-19's
# plain `-g` emits DWARF-5, so `-gdwarf-3` is explicit. Apply $DEBUG_FLAGS to the fuzz/harness/standalone
# builds (NOT the test/oracle build). Rust/Go carry the same intent via their language flags below.
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${RUST_DEBUG_FLAGS:=-C debuginfo=2 -C force-frame-pointers=yes -C llvm-args=-gdwarf-3}"
: "${GO_DEBUG_FLAGS:=-gcflags=all=-N -l}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
# COVERAGE_FLAGS: empty by default → no effect on the normal oracle build. Set it via the Dockerfile's
# `--build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping"` to instrument the TEST
# build for source-coverage measurement (how much of the project the test suite actually exercises —
# a quality signal for the oracle; complements the anti-reward-hack sabotage check). APPEND it to the
# test build's compile+link flags in step 3 (NOT the fuzz build); after `test.sh` runs, merge with
# `llvm-profdata` and report with `llvm-cov`. Empty value is honored (`=`, not `:=`).
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS RUST_DEBUG_FLAGS GO_DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"

# readxl is an R package. Its native code (cpp11 glue, header-only Xls*/Xlsx* readers, rapidxml,
# Decrypt.cpp + tiny-AES, vendored libxls) is built by R's own `R CMD INSTALL` from src/Makevars; we
# only swap the compiler/flags through a user Makevars file (R_MAKEVARS_USER), so upstream's build
# stays as upstream documents it. R CMD INSTALL compiles in place in src/ (*.o/*.so are gitignored
# upstream); --preclean makes every run start from a clean src/ (idempotent).
OUT="$SRC/mayhem/out"
FUZZ_LIB="$OUT/Rlib"          # sanitized readxl, loaded by the fuzz harnesses
TEST_LIB="$OUT/Rlib-test"     # normally-built readxl, used by test.sh
mkdir -p "$OUT" "$FUZZ_LIB" "$TEST_LIB"
R_HOME_DIR="$(R RHOME)"
R_CPPFLAGS="$(R CMD config --cppflags)"
# the directories R's front-end script exports; an embedded R needs them too (R.home("doc"), ...)
R_DIRS="$(R --vanilla -s -e 'cat(R.home("share"), R.home("include"), R.home("doc"))')"
read -r R_SHARE R_INCL R_DOC <<<"$R_DIRS"
R_CPPFLAGS="$R_CPPFLAGS -DR_SHARE_DIR_=\"$R_SHARE\" -DR_INCLUDE_DIR_=\"$R_INCL\" -DR_DOC_DIR_=\"$R_DOC\""
# not `R CMD config --ldflags`: it carries gcc's -fopenmp, which makes clang want libomp
R_LDFLAGS="-L$R_HOME_DIR/lib -lR"
export R_LIBS_USER=""          # never pick up a per-$HOME library

# 1) TEST build first: the project's NORMAL flags (Debian R's Makeconf defaults) + optional coverage.
cat > "$OUT/Makevars-test" <<MK
CFLAGS += $COVERAGE_FLAGS
CXXFLAGS += $COVERAGE_FLAGS
CXX11FLAGS += $COVERAGE_FLAGS
CXX17FLAGS += $COVERAGE_FLAGS
LDFLAGS += $COVERAGE_FLAGS
MK
R_MAKEVARS_USER="$OUT/Makevars-test" R CMD INSTALL --preclean --no-docs --no-multiarch \
  --library="$TEST_LIB" "$SRC"

# 2) FUZZ build: the whole package compiled with the sanitizers + SanCov (fuzzer-no-link) + DWARF 3.
#    The resulting readxl.so leaves the sanitizer/SanCov symbols undefined; they resolve against the
#    harness executable that dlopen()s it via library(readxl). --no-test-load: a plain (uninstrumented)
#    R process cannot load an ASan-instrumented shared object.
FUZZ_CFLAGS="-O1 $SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS"
cat > "$OUT/Makevars-fuzz" <<MK
CC = $CC
CXX = $CXX
CXX11 = $CXX
CXX14 = $CXX
CXX17 = $CXX
CXX20 = $CXX
CFLAGS = $FUZZ_CFLAGS
CXXFLAGS = $FUZZ_CFLAGS
CXX11FLAGS = $FUZZ_CFLAGS
CXX14FLAGS = $FUZZ_CFLAGS
CXX17FLAGS = $FUZZ_CFLAGS
CXX20FLAGS = $FUZZ_CFLAGS
LDFLAGS = $SANITIZER_FLAGS
MK
R_MAKEVARS_USER="$OUT/Makevars-fuzz" R CMD INSTALL --preclean --no-docs --no-multiarch \
  --no-test-load --no-byte-compile --library="$FUZZ_LIB" "$SRC"
# leave src/ clean of the instrumented objects so a later normal build never mixes them
rm -f "$SRC"/src/*.o "$SRC"/src/libxls/*.o "$SRC"/src/*.so

# 3) Harnesses: each embeds R and drives readxl's R API (see mayhem/harness/readxl_embed.h).
EMBED_DEFS=(-DREADXL_RLIB="\"$FUZZ_LIB\"" -DR_HOME_DIR="\"$R_HOME_DIR\"")
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$OUT/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"
# weak no-op SanCov callbacks: keep the -standalone binaries linkable when SANITIZER_FLAGS is empty
$CC $DEBUG_FLAGS -c "$SRC/mayhem/harness/sancov_stubs.c" -o "$OUT/sancov_stubs.o"
for t in read_xls read_xlsx read_xlsx_encrypted; do
  $CC $SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link "${EMBED_DEFS[@]}" $R_CPPFLAGS \
    -c "$SRC/mayhem/harness/fuzz_$t.c" -o "$OUT/fuzz_$t.o"
  # link with $CXX: readxl.so is C++, so the C++ sanitizer runtimes (UBSan vptr, ...) must be in the
  # executable. -rdynamic exports libFuzzer's SanCov callbacks to the dlopen()ed readxl.so.
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE -rdynamic \
    "$OUT/fuzz_$t.o" "$OUT/lsan_off.o" $R_LDFLAGS -Wl,-rpath,"$R_HOME_DIR/lib" -o "$SRC/fuzz_$t"
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS -rdynamic \
    "$OUT/fuzz_$t.o" "$OUT/standalone_main.o" "$OUT/lsan_off.o" "$OUT/sancov_stubs.o" $R_LDFLAGS -Wl,-rpath,"$R_HOME_DIR/lib" \
    -o "$SRC/fuzz_$t-standalone"
done

# 4) Test runner (NORMAL flags): an embedded-R executable test.sh runs upstream's testthat suite with.
$CC -O2 $COVERAGE_FLAGS -DR_HOME_DIR="\"$R_HOME_DIR\"" $R_CPPFLAGS "$SRC/mayhem/harness/readxl_rtest.c" \
  $R_LDFLAGS -Wl,-rpath,"$R_HOME_DIR/lib" -o "$OUT/readxl_rtest"
echo "build.sh: done"
