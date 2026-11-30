/* readxl .xls (BIFF/OLE2 via vendored libxls): excel_sheets + read_xls through readxl's R API. */
#define FUZZ_SUFFIX ".xls"
#define FUZZ_R_BODY \
  "q <- function(e) tryCatch(suppressWarnings(e), error = function(c) NULL)\n" \
  "q(readxl::excel_sheets(p))\n" \
  "q(readxl::read_xls(p, sheet = 1, progress = FALSE))\n" \
  "q(readxl::read_xls(p, sheet = 1, col_types = 'list', col_names = FALSE, progress = FALSE))\n"
#include "readxl_embed.h"
