#include "zipwriter.h"

#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>

typedef struct {
    char *name;
    uint16_t flags, method, dtime, ddate, made;
    uint32_t crc, csize, usize, offset, extattr;
} record;

struct zipwriter {
    FILE *out;
    uint64_t offset;
    record *recs;
    size_t count, cap;
};

// MARK: ZipCrypto

typedef struct {
    uint32_t k0, k1, k2;
} zc;

static uint32_t crc_byte(uint32_t crc, uint8_t b) {
    // Bitwise CRC-32 step; speed does not matter here, only called per byte via update.
    static uint32_t table[256];
    static int init;
    if (!init) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[i] = c;
        }
        init = 1;
    }
    return table[(crc ^ b) & 0xff] ^ (crc >> 8);
}

static void zc_update(zc *c, uint8_t b) {
    c->k0 = crc_byte(c->k0, b);
    c->k1 = (c->k1 + (c->k0 & 0xff)) * 134775813u + 1;
    c->k2 = crc_byte(c->k2, (uint8_t)(c->k1 >> 24));
}

static void zc_init(zc *c, const char *password) {
    c->k0 = 0x12345678u;
    c->k1 = 0x23456789u;
    c->k2 = 0x34567890u;
    for (const unsigned char *p = (const unsigned char *)password; *p; p++) zc_update(c, *p);
}

static void zc_encrypt(zc *c, uint8_t *buf, size_t n) {
    for (size_t i = 0; i < n; i++) {
        uint16_t t = (uint16_t)(c->k2 | 2);
        uint8_t stream = (uint8_t)((uint16_t)(t * (t ^ 1)) >> 8);
        uint8_t plain = buf[i];
        buf[i] = plain ^ stream;
        zc_update(c, plain);
    }
}

// MARK: Output helpers

static int put(zipwriter *w, const void *p, size_t n) {
    if (fwrite(p, 1, n, w->out) != n) return -1;
    w->offset += n;
    return 0;
}
static void le16(uint8_t *b, uint16_t v) { b[0] = v & 0xff; b[1] = v >> 8; }
static void le32(uint8_t *b, uint32_t v) { for (int i = 0; i < 4; i++) b[i] = (v >> (8 * i)) & 0xff; }

static void dos_time(time_t t, uint16_t *dt, uint16_t *dd) {
    struct tm tm;
    localtime_r(&t, &tm);
    int year = tm.tm_year + 1900;
    if (year < 1980) {
        *dd = (1 << 5) | 1;  // 1980-01-01
        *dt = 0;
        return;
    }
    if (year > 2107) year = 2107;
    *dd = (uint16_t)(((year - 1980) << 9) | ((tm.tm_mon + 1) << 5) | tm.tm_mday);
    *dt = (uint16_t)((tm.tm_hour << 11) | (tm.tm_min << 5) | (tm.tm_sec / 2));
}

zipwriter *zw_create(int fd) {
    zipwriter *w = calloc(1, sizeof *w);
    if (!w) return NULL;
    w->out = fdopen(fd, "wb");
    if (!w->out) {
        free(w);
        return NULL;
    }
    return w;
}

static zw_status add_record(zipwriter *w, record *r) {
    if (w->count >= 0xFFFE) return ZW_ERR_TOO_BIG;
    if (w->count == w->cap) {
        size_t cap = w->cap ? w->cap * 2 : 64;
        record *n = realloc(w->recs, cap * sizeof *n);
        if (!n) return ZW_ERR_MEMORY;
        w->recs = n;
        w->cap = cap;
    }
    w->recs[w->count++] = *r;
    return ZW_OK;
}

static int has_non_ascii(const char *s) {
    for (; *s; s++) if ((unsigned char)*s >= 0x80) return 1;
    return 0;
}

static zw_status write_local_header(zipwriter *w, record *r, size_t namelen) {
    uint8_t h[30];
    le32(h, 0x04034b50);
    le16(h + 4, 20);
    le16(h + 6, r->flags);
    le16(h + 8, r->method);
    le16(h + 10, r->dtime);
    le16(h + 12, r->ddate);
    le32(h + 14, r->crc);
    le32(h + 18, r->csize);
    le32(h + 22, r->usize);
    le16(h + 26, (uint16_t)namelen);
    le16(h + 28, 0);
    if (put(w, h, sizeof h) || put(w, r->name, namelen)) return ZW_ERR_WRITE;
    return ZW_OK;
}

static zw_status start_record(zipwriter *w, record *r, const char *name, time_t mtime, mode_t unix_mode, int dir) {
    size_t namelen = strlen(name);
    if (namelen > 0xFFFF || w->offset >= 0xFFFFFFF0ull) return ZW_ERR_TOO_BIG;
    memset(r, 0, sizeof *r);
    r->name = strdup(name);
    if (!r->name) return ZW_ERR_MEMORY;
    r->flags = has_non_ascii(name) ? 0x0800 : 0;
    r->made = (uint16_t)((3 << 8) | 20);  // Unix, spec 2.0
    r->extattr = ((uint32_t)((dir ? S_IFDIR : S_IFREG) | (unix_mode & 0777)) << 16) | (dir ? 0x10 : 0);
    r->offset = (uint32_t)w->offset;
    dos_time(mtime, &r->dtime, &r->ddate);
    return ZW_OK;
}

zw_status zw_add_dir(zipwriter *w, const char *name, time_t mtime, mode_t mode) {
    record r;
    zw_status s = start_record(w, &r, name, mtime, mode, 1);
    if (s) return s;
    r.method = 0;
    if ((s = write_local_header(w, &r, strlen(name)))) { free(r.name); return s; }
    if ((s = add_record(w, &r))) { free(r.name); return s; }
    return ZW_OK;
}

static zw_status read_full(FILE *f, void *buf, size_t n, size_t *got) {
    *got = fread(buf, 1, n, f);
    if (*got < n && ferror(f)) return ZW_ERR_OPEN_SOURCE;
    return ZW_OK;
}

zw_status zw_add_file(zipwriter *w, const char *name, const char *path, int64_t expected_size,
                      time_t mtime, mode_t mode, const char *password) {
    if (expected_size > ZW_MAX_FILE_SIZE) return ZW_ERR_TOO_BIG;
    record r;
    zw_status s = start_record(w, &r, name, mtime, mode, 0);
    if (s) return s;
    size_t namelen = strlen(name);
    FILE *src = NULL, *tmp = NULL;
    uint8_t *buf = malloc(1 << 16), *obuf = malloc(1 << 16);
    if (!buf || !obuf) { s = ZW_ERR_MEMORY; goto fail; }

    if (expected_size == 0) {
        // Nothing to protect: store an empty, unencrypted entry.
        r.method = 0;
        if ((s = write_local_header(w, &r, namelen))) goto fail;
        if ((s = add_record(w, &r))) goto fail;
        free(buf); free(obuf);
        return ZW_OK;
    }

    src = fopen(path, "rb");
    if (!src) { s = ZW_ERR_OPEN_SOURCE; goto fail; }

    // Pass 1: CRC-32.
    uLong crc = crc32(0L, Z_NULL, 0);
    int64_t total = 0;
    size_t n;
    for (;;) {
        if ((s = read_full(src, buf, 1 << 16, &n))) goto fail;
        if (n == 0) break;
        crc = crc32(crc, buf, (uInt)n);
        total += (int64_t)n;
    }
    if (total != expected_size) { s = ZW_ERR_CHANGED; goto fail; }

    // Pass 2: raw deflate into a temporary file.
    tmp = tmpfile();
    if (!tmp) { s = ZW_ERR_WRITE; goto fail; }
    rewind(src);
    z_stream z;
    memset(&z, 0, sizeof z);
    if (deflateInit2(&z, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY) != Z_OK) { s = ZW_ERR_MEMORY; goto fail; }
    uLong crc2 = crc32(0L, Z_NULL, 0);
    int64_t total2 = 0, deflated = 0;
    int flush = Z_NO_FLUSH, ret;
    do {
        if ((s = read_full(src, buf, 1 << 16, &n))) { deflateEnd(&z); goto fail; }
        crc2 = crc32(crc2, buf, (uInt)n);
        total2 += (int64_t)n;
        flush = n < (1 << 16) ? Z_FINISH : Z_NO_FLUSH;
        z.next_in = buf;
        z.avail_in = (uInt)n;
        do {
            z.next_out = obuf;
            z.avail_out = 1 << 16;
            ret = deflate(&z, flush);
            size_t have = (1 << 16) - z.avail_out;
            if (have && fwrite(obuf, 1, have, tmp) != have) { deflateEnd(&z); s = ZW_ERR_WRITE; goto fail; }
            deflated += (int64_t)have;
        } while (z.avail_out == 0);
    } while (flush != Z_FINISH);
    deflateEnd(&z);
    if (ret != Z_STREAM_END || total2 != expected_size || crc2 != crc) { s = ZW_ERR_CHANGED; goto fail; }

    FILE *payload;
    int64_t payload_len;
    if (deflated < expected_size) {
        r.method = 8;
        rewind(tmp);
        payload = tmp;
        payload_len = deflated;
    } else {
        r.method = 0;
        rewind(src);
        payload = src;
        payload_len = expected_size;
    }
    r.flags |= 0x0001;  // encrypted
    r.crc = (uint32_t)crc;
    r.usize = (uint32_t)expected_size;
    r.csize = (uint32_t)(payload_len + 12);
    if ((s = write_local_header(w, &r, namelen))) goto fail;

    zc c;
    zc_init(&c, password);
    uint8_t header[12];
    arc4random_buf(header, 11);
    header[11] = (uint8_t)(r.crc >> 24);
    zc_encrypt(&c, header, sizeof header);
    if (put(w, header, sizeof header)) { s = ZW_ERR_WRITE; goto fail; }

    int64_t written = 0;
    for (;;) {
        if ((s = read_full(payload, buf, 1 << 16, &n))) goto fail;
        if (n == 0) break;
        zc_encrypt(&c, buf, n);
        if (put(w, buf, n)) { s = ZW_ERR_WRITE; goto fail; }
        written += (int64_t)n;
    }
    if (written != payload_len) { s = ZW_ERR_CHANGED; goto fail; }

    fclose(src);
    fclose(tmp);
    free(buf);
    free(obuf);
    if ((s = add_record(w, &r))) { free(r.name); return s; }
    return ZW_OK;

fail:
    if (src) fclose(src);
    if (tmp) fclose(tmp);
    free(buf);
    free(obuf);
    free(r.name);
    return s;
}

static void free_all(zipwriter *w) {
    for (size_t i = 0; i < w->count; i++) free(w->recs[i].name);
    free(w->recs);
    if (w->out) fclose(w->out);
    free(w);
}

void zw_abort(zipwriter *w) { if (w) free_all(w); }

zw_status zw_finish(zipwriter *w) {
    zw_status s = ZW_OK;
    uint64_t cd_start = w->offset;
    for (size_t i = 0; i < w->count && !s; i++) {
        record *r = &w->recs[i];
        size_t nl = strlen(r->name);
        uint8_t h[46];
        le32(h, 0x02014b50);
        le16(h + 4, r->made);
        le16(h + 6, 20);
        le16(h + 8, r->flags);
        le16(h + 10, r->method);
        le16(h + 12, r->dtime);
        le16(h + 14, r->ddate);
        le32(h + 16, r->crc);
        le32(h + 20, r->csize);
        le32(h + 24, r->usize);
        le16(h + 28, (uint16_t)nl);
        le16(h + 30, 0);
        le16(h + 32, 0);
        le16(h + 34, 0);
        le16(h + 36, 0);
        le32(h + 38, r->extattr);
        le32(h + 42, r->offset);
        if (put(w, h, sizeof h) || put(w, r->name, nl)) s = ZW_ERR_WRITE;
    }
    uint64_t cd_size = w->offset - cd_start;
    if (!s && w->offset >= 0xFFFFFFF0ull) s = ZW_ERR_TOO_BIG;
    if (!s) {
        uint8_t e[22];
        le32(e, 0x06054b50);
        le16(e + 4, 0);
        le16(e + 6, 0);
        le16(e + 8, (uint16_t)w->count);
        le16(e + 10, (uint16_t)w->count);
        le32(e + 12, (uint32_t)cd_size);
        le32(e + 16, (uint32_t)cd_start);
        le16(e + 20, 0);
        if (put(w, e, sizeof e)) s = ZW_ERR_WRITE;
    }
    if (!s && fflush(w->out) != 0) s = ZW_ERR_WRITE;
    FILE *out = w->out;
    w->out = NULL;
    if (fclose(out) != 0 && !s) s = ZW_ERR_WRITE;
    free_all(w);
    return s;
}
