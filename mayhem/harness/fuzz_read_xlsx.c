/* readxl .xlsx (zip + rapidxml workbook/styles/sharedStrings/sheet readers): excel_sheets + read_xlsx. */
#define FUZZ_SUFFIX ".xlsx"
#define FUZZ_R_BODY \
  "q <- function(e) tryCatch(suppressWarnings(e), error = function(c) NULL)\n" \
  "q(readxl::excel_sheets(p))\n" \
  "q(readxl::read_xlsx(p, sheet = 1, progress = FALSE))\n" \
  "q(readxl::read_xlsx(p, sheet = 1, col_types = 'list', col_names = FALSE, progress = FALSE))\n"
#include "readxl_embed.h"
