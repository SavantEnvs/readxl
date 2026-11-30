/* readxl password-encrypted .xlsx (OLE2 container, EncryptionInfo, Standard/Agile decryption in
 * Decrypt.cpp, tiny-AES, SHA): read_xlsx(password = "cars"), then the decrypted workbook is read. */
#define FUZZ_SUFFIX ".xlsx"
#define FUZZ_R_BODY \
  "q <- function(e) tryCatch(suppressWarnings(e), error = function(c) NULL)\n" \
  "q(readxl::read_xlsx(p, password = 'cars', progress = FALSE))\n"
#include "readxl_embed.h"
