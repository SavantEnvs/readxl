# syntax=docker/dockerfile:1.7
#
# Commit-image Dockerfile (SMALL form, PREFERRED) — builds ON TOP of the org C/C++ base
# image (ghcr.io/savantenvs/base). The base already provides debian + clang/llvm +
# libFuzzer/afl++ + the identities + the build-contract ENV, so this only adds the
# per-commit build (built on top of the prebuilt base, rather than building the toolchain in-image).
#
# Build (from the repo root):
#   DOCKER_BUILDKIT=1 docker build -f mayhem/Dockerfile \
#       --build-arg COMMIT=$(git rev-parse HEAD) \
#       [--build-arg SOURCE_DATE_EPOCH=$(date +%s)] \
#       -t mytag .

# The org base, pinned to a fixed DATE-tagged base (YYYYMMDD; shared by all integrations
# minted against it). Use the current dated tag; pin by digest in production: ...base@sha256:<digest>.
FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
# SOURCE_DATE_EPOCH stays an ARG (available to build.sh); do NOT bake it as an ENV — an
# empty value breaks clang ("must be a non-negative decimal integer") both here and for
# any in-image rebuild. build.sh unsets it when empty.
ARG SOURCE_DATE_EPOCH

# Sanitizer override: the base exports SANITIZER_FLAGS (ASan+UBSan, halting) as the default.
# To change it for a build (e.g. ASan-only, or add MSan): --build-arg SANITIZER_FLAGS="...".
# Declare it WITHOUT a default (no '='): an undefaulted ARG lets the base ENV flow through to
# build.sh when not passed, and an explicit --build-arg overrides it. (An empty default — `=` —
# would instead shadow the base ENV and silently wipe the sanitizers.)
ARG SANITIZER_FLAGS
# Coverage (optional, off by default): instrument the TEST build to measure how much of the project
# the suite exercises — --build-arg COVERAGE_FLAGS="-fprofile-instr-generate -fcoverage-mapping".
# Empty by default (no effect on the normal oracle build); build.sh appends it to the test build only.
ARG COVERAGE_FLAGS=
# Build parallelism (optional). build.sh falls back to nproc when unset: --build-arg MAYHEM_JOBS=8
ARG MAYHEM_JOBS=

# readxl is an R package: its native code (cpp11 glue, libxls, rapidxml, Decrypt.cpp) only runs
# inside an R process, so the image carries R + the package's R dependencies from apt. The fuzz
# harnesses embed R (libR) and drive readxl's public R API.
USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends \
        r-base-core r-base-dev r-cran-progress r-cran-cellranger r-cran-cli r-cran-rlang \
        r-cran-tibble r-cran-testthat r-cran-withr \
 && rm -rf /var/lib/apt/lists/*

# DESCRIPTION needs cpp11 >= 0.5.5 (LinkingTo, header-only); Debian ships 0.5.2. Install the pinned
# CRAN tarball into a read-only R library under /opt/toolchains/deps (no compiled code, no .so).
ARG CPP11_VER=0.5.5
ARG CPP11_SHA256=72486beb0605c1229bf3d422cd536224af8dc09bd389a3116f62f4c7705c62f4
RUN d=/opt/toolchains/deps/cpp11-${CPP11_VER} && mkdir -p "$d/src" "$d/lib" \
 && ( curl -fsSL -o /tmp/cpp11.tgz https://cran.r-project.org/src/contrib/Archive/cpp11/cpp11_${CPP11_VER}.tar.gz \
   || curl -fsSL -o /tmp/cpp11.tgz https://cran.r-project.org/src/contrib/cpp11_${CPP11_VER}.tar.gz ) \
 && echo "${CPP11_SHA256}  /tmp/cpp11.tgz" | sha256sum -c - \
 && tar -xzf /tmp/cpp11.tgz --strip-components=1 -C "$d/src" \
 && R CMD INSTALL --no-test-load --library="$d/lib" "$d/src" \
 && rm -f /tmp/cpp11.tgz && chmod -R a+rX,go-w "$d"
# readxl calls rlang::check_string() (exported since rlang 1.2.0); Debian ships rlang 1.1.5, so the
# decrypt path would error before decrypting. Install the pinned CRAN release into R's standard
# site library (compiled with R's default toolchain, uninstrumented, like the apt packages).
ARG RLANG_VER=1.3.0
ARG RLANG_SHA256=80aa537d49e72265f443a15e8936128af583caa5e572086518b503cbf064279c
RUN ( curl -fsSL -o /tmp/rlang.tgz https://cran.r-project.org/src/contrib/Archive/rlang/rlang_${RLANG_VER}.tar.gz \
   || curl -fsSL -o /tmp/rlang.tgz https://cran.r-project.org/src/contrib/rlang_${RLANG_VER}.tar.gz ) \
 && echo "${RLANG_SHA256}  /tmp/rlang.tgz" | sha256sum -c - \
 && R CMD INSTALL --library=/usr/local/lib/R/site-library /tmp/rlang.tgz \
 && rm -f /tmp/rlang.tgz
ENV R_LIBS_SITE=/opt/toolchains/deps/cpp11-0.5.5/lib:/usr/local/lib/R/site-library:/usr/lib/R/site-library:/usr/lib/R/library
USER mayhem

# Source enters from the build CONTEXT (the CI checkout): the FULL repo (incl. .git
# history) is copied to /mayhem as `mayhem`; build.sh builds in place.
USER mayhem
WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

# Anything a Dockerfile step materializes into the tree (downloaded fixtures, generated headers,
# vendored deps) MUST be committed or (re)created by build.sh: rlenv's patch grader runs
# `git clean -ffdX` before every graded build, so a gitignored, untracked file is gone by then and
# every honest patch scores zero (SPEC §6.2 item 16; verify-repo.sh checks it).
#
# OPTIONAL compile-cache pre-fill (SPEC §6.2 item 18). Bases minted with /opt/mayhem/ccache/prefill
# run the build under rlenv's pinned ccache, so the patch grader's first (otherwise cold) rebuild is
# warm — this is what keeps large C/C++ targets inside the build time limit. Older bases fall back to
# the plain build; a missing or stale pre-fill only costs a cold cache. Never enable ccache in
# build.sh or via ENV/PATH, and keep the compiler resolving by name (CC=clang) or nothing is cached.
RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

# Run the project's functional tests at build time IF the repo ships them (mayhem/test.sh is
# optional — omit it only when the repo has no tests meaningful for RL). A failing suite fails the
# image build, so the commit image is guaranteed to build AND pass its own tests.
RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh — repo ships no functional tests"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
