# Runs upstream's testthat suite (tests/testthat) against the readxl installed in READXL_TEST_RLIB
# and prints one machine-readable summary line: READXL_TESTS passed=<n> failed=<n> skipped=<n>.
options(testthat.summary.max_reports = Inf, testthat.progress.max_fails = Inf)
lib <- Sys.getenv("READXL_TEST_RLIB")
.libPaths(c(lib, .libPaths()))
suppressPackageStartupMessages({ library(testthat); library(readxl) })
res <- testthat::test_dir("tests/testthat", package = "readxl", load_package = "installed",
                          reporter = "summary", stop_on_failure = FALSE, stop_on_warning = FALSE)
# classify each test_that() block from its expectation objects
cls <- function(t, k) any(vapply(t$results, function(e) inherits(e, k), logical(1)))
bad <- vapply(res, function(t) cls(t, c("expectation_failure", "expectation_error", "error")), logical(1))
skip <- !bad & vapply(res, function(t) cls(t, "expectation_skip"), logical(1))
cat(sprintf("READXL_TESTS passed=%d failed=%d skipped=%d\n", sum(!bad & !skip), sum(bad), sum(skip)))
for (t in res[bad]) cat("FAILED:", t$file, "-", t$test, "\n")
