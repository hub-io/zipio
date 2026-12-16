// Minimal ZIP writer with traditional PKWARE ("ZipCrypto") encryption.
//
// Every entry is written with its final CRC-32 and sizes already in the local
// header (no data descriptor), so the ZipCrypto check byte is the high byte of
// the CRC. This is the layout 7-Zip and Windows Explorer expect. To learn the
// compressed size up front each file is deflated into a temporary file first.
//
// Limits (classic ZIP, no Zip64): each file < 3.98 GiB, archive < 4 GiB,
// fewer than 65535 entries.
#ifndef ZIPWRITER_H
#define ZIPWRITER_H

#include <stdint.h>
#include <stdio.h>
#include <sys/types.h>
#include <time.h>

typedef struct zipwriter zipwriter;

typedef enum {
    ZW_OK = 0,
    ZW_ERR_OPEN_SOURCE,  // source file cannot be opened/read
    ZW_ERR_CHANGED,      // source changed while being read
    ZW_ERR_WRITE,        // output or temporary file write failed
    ZW_ERR_TOO_BIG,      // exceeds classic ZIP limits
    ZW_ERR_MEMORY,
} zw_status;

#define ZW_MAX_FILE_SIZE ((int64_t)4075 << 20)

// Takes ownership of fd (closed by zw_finish / zw_abort).
zipwriter *zw_create(int fd);

// `name` is UTF-8, '/' separated; directories must end with '/'.
zw_status zw_add_dir(zipwriter *w, const char *name, time_t mtime, mode_t mode);
// `password` is ASCII. Empty files are stored without encryption.
zw_status zw_add_file(zipwriter *w, const char *name, const char *path, int64_t expected_size,
                      time_t mtime, mode_t mode, const char *password);

// Writes the central directory and closes the descriptor. Frees the writer.
zw_status zw_finish(zipwriter *w);
// Frees the writer and closes the descriptor without finishing.
void zw_abort(zipwriter *w);

#endif
