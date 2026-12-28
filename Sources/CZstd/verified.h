#include <zstd.h>
#include <stdlib.h>
#include <string.h>

static inline size_t verified_zstd(const void *input, size_t count, void *output, size_t capacity) {
    if (count != 122880 || !input || !output) return 0;
    ZSTD_CCtx *ctx = ZSTD_createCCtx();
    if (!ctx) return 0;
    size_t bytes = 0;
    if (!ZSTD_isError(ZSTD_CCtx_setParameter(ctx, ZSTD_c_compressionLevel, 17)) &&
        !ZSTD_isError(ZSTD_CCtx_setParameter(ctx, ZSTD_c_windowLog, 17)) &&
        !ZSTD_isError(ZSTD_CCtx_setParameter(ctx, ZSTD_c_contentSizeFlag, 1)) &&
        !ZSTD_isError(ZSTD_CCtx_setParameter(ctx, ZSTD_c_checksumFlag, 0))) {
        bytes = ZSTD_compress2(ctx, output, capacity, input, count);
    }
    if (ZSTD_isError(ZSTD_freeCCtx(ctx)) || !bytes || ZSTD_isError(bytes) || bytes > capacity ||
        ZSTD_findFrameCompressedSize(output, bytes) != bytes ||
        ZSTD_getFrameContentSize(output, bytes) != count) return 0;

    void *check = malloc(count);
    if (!check) return 0;
    size_t decoded = ZSTD_decompress(check, count, output, bytes);
    if (ZSTD_isError(decoded) || decoded != count || memcmp(input, check, count) != 0) bytes = 0;
    free(check);
    return bytes;
}
