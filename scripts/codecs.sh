# Sourced by the build and test scripts.
if ! command -v pkg-config >/dev/null || ! pkg-config --exists lzo2 "libzstd >= 1.4.0"; then
    echo 'Install the build dependencies: brew install pkgconf lzo zstd' >&2
    exit 1
fi
lzo_prefix=$(pkg-config --variable=prefix lzo2)
zstd_prefix=$(pkg-config --variable=prefix libzstd)
# The lzo2.pc file adds include/lzo, but lzo1x.h also includes <lzo/lzoconf.h>.
export CPATH="$lzo_prefix/include${CPATH:+:$CPATH}"
