#!/usr/bin/env bash
# Builds the static libraries in lib/ from pinned upstream facebook/zstd v1.6.0.
set -euo pipefail
url=https://github.com/facebook/zstd.git
tag=v1.6.0
commit=916e8e70b33317d469a41ee837e47317807815c8

cd "$(dirname "$0")/.." && mkdir -p build
scratch=$(mktemp -d "$PWD/build/obj.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
git clone --depth 1 --branch "$tag" "$url" "$scratch/upstream"
test "$(git -C "$scratch/upstream" rev-parse 'HEAD^{commit}')" = "$commit"
grep -v -e 'dictBuilder/' -e '^#define ZSTD_MULTITHREAD$' \
  "$scratch/upstream/build/single_file_libs/zstd-in.c" >"$scratch/zstd-in.c" # no dict training or threads
python3 "$scratch/upstream/build/single_file_libs/combine.py" -r "$scratch/upstream/lib" \
  -x legacy/zstd_legacy.h -o "$scratch/zstd.c" "$scratch/zstd-in.c"
zig_lib=$(zig env | sed -n 's/.*\.lib_dir = "\(.*\)",/\1/p')
flags=(-O3 -DNDEBUG -g0 -fvisibility=hidden -fPIC -DZSTDLIB_VISIBLE= -DZSTDLIB_HIDDEN= -DZSTDERRORLIB_VISIBLE= -DZSTDERRORLIB_HIDDEN=
  -DZSTD_DEPS_MALLOC "-DZSTD_malloc(s)=((void)(s),(void*)0)" "-DZSTD_calloc(n,s)=((void)(n),(void)(s),(void*)0)" "-DZSTD_free(p)=((void)(p))")
arflags=rcs; zig ar --help 2>&1 | grep -q '\[D\]' && arflags=rcsD

# Allowed undefined symbols. Mach-O adds "_". ___bzero is bzero on x86_64 macOS.
linux_ok="memcpy memmove memset"
darwin_ok="_memcpy _memmove _memset _bzero ___bzero _memset_pattern16"
windows_ok="memcpy memmove memset __chkstk"
defined_ok="ZSTD_decompressBound ZSTD_findFrameCompressedSize ZSTD_getFrameHeader ZSTD_createCCtx_advanced
  ZSTD_createDCtx_advanced ZSTD_CCtx_setParameter ZSTD_DCtx_setParameter ZSTD_CCtx_refPrefix ZSTD_DCtx_refPrefix
  ZSTD_compress2 ZSTD_decompressDCtx ZSTD_compressBound ZSTD_isError ZSTD_getErrorCode
  ZSTD_freeCCtx ZSTD_freeDCtx ZSTD_CCtx_reset ZSTD_DCtx_reset"

build() { # zig target, output file, allowed undefined symbols
  local target=$1 out=$2 ok=$3 extra=() obj defs s f
  # Windows: zig's clang cannot parse its MSVC-mode SSE headers, so compile GNU-style.
  # The msvc triple keeps the MSVC ABI and the __chkstk stack probe. The object name keeps
  # zig's cache path out of the CodeView record.
  if [[ $target == x86_64-windows-msvc ]]; then
    extra=(-isystem "$zig_lib/libc/include/any-windows-any" -U_MSC_VER -fno-ms-compatibility
      -Xclang -object-file-name=zstd.obj)
  fi
  obj="$scratch/$(basename "$out").o"
  zig cc -target "$target" "${flags[@]}" "${extra[@]}" -c "$scratch/zstd.c" -o "$obj"
  mkdir -p "$(dirname "$out")"
  rm -f "$out"
  zig ar "$arflags" "$out" "$obj"
  # Mach-O prints bare names, ELF and COFF print "U name". Member headers end in ":".
  for s in $(llvm-nm -u "$out" | awk 'NF && $NF !~ /:$/ { print $NF }'); do
    [[ " $ok " == *" $s "* ]] || { echo "unexpected undefined symbol in $out: $s" >&2; exit 1; }
  done
  defs=$(llvm-nm --defined-only "$out")
  for f in $defined_ok; do
    grep -qE " _?$f\$" <<<"$defs" || { echo "$out does not define $f" >&2; exit 1; }
  done
  echo "built $out"
}

build x86_64-linux-musl lib/linux_amd64/libzstd.a "$linux_ok"
build aarch64-linux-musl lib/linux_arm64/libzstd.a "$linux_ok"
build x86_64-windows-msvc lib/windows_amd64/zstd.lib "$windows_ok"
build aarch64-macos lib/darwin_arm64/libzstd.a "$darwin_ok"
build x86_64-macos lib/darwin_amd64/libzstd.a "$darwin_ok"
