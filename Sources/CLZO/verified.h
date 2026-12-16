#include <lzo1x.h>
#include <stdlib.h>
#include <string.h>

static inline size_t verified_lzo(const unsigned char *input, size_t count, unsigned char *output, size_t capacity) {
    if (count != 61440 || capacity < count + count/16 + 64 + 3 || lzo_init() != LZO_E_OK) return 0;
    void *work = malloc(LZO1X_999_MEM_COMPRESS);
    if (!work) return 0;
    lzo_uint bytes = capacity;
    int status = lzo1x_999_compress(input, count, output, &bytes, work);
    free(work);
    if (status != LZO_E_OK || bytes > capacity) return 0;
    unsigned char check[61440];
    lzo_uint size = sizeof(check);
    if (lzo1x_decompress_safe(output, bytes, check, &size, NULL) != LZO_E_OK ||
        size != count || memcmp(input, check, count) != 0) return 0;
    return bytes;
}
