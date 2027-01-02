# odin-zstd

Static Odin bindings for official `facebook/zstd` `v1.6.0` (commit
`916e8e70b33317d469a41ee837e47317807815c8`).

This package compresses and decompresses whole buffers in memory. `lib/` is
built from pinned upstream `facebook/zstd` `v1.6.0` with `ZSTD_malloc`,
`ZSTD_calloc`, and `ZSTD_free` disabled, so zstd never calls libc `malloc`.
All working memory comes from the caller's Odin allocator. The prebuilt
libraries live in `lib/`, so downstream builds do not need a C compiler.
Their symbols stay hidden to avoid clashes with a system `libzstd` in the
same process.

## Example

Vendor this repository at `zstd/` next to `main.odin`:

```odin
package main

import "core:bytes"
import "core:fmt"
import "zstd"

main :: proc() {
	prefix := transmute([]u8)string("header v1: shared prefix bytes\n")
	payload := transmute([]u8)string("header v1: shared prefix bytes\nline 2\n")
	opts := zstd.Frame_Options{flags = {.Checksum}, prefix = prefix}

	packed: [dynamic]u8
	defer delete(packed)
	err := zstd.compress(&packed, payload, zstd.DEFAULT_LEVEL, opts)
	assert(err == .None)
	first_len := len(packed)

	err = zstd.append_skippable(&packed, transmute([]u8)string("index"))
	assert(err == .None)

	enc: zstd.Encoder
	defer zstd.encoder_destroy(&enc)
	dec: zstd.Decoder
	defer zstd.decoder_destroy(&dec)

	block_buf := make([]u8, zstd.compress_bound(len(payload)))
	defer delete(block_buf)
	n, enc_err := zstd.compress(&enc, block_buf, payload)
	assert(enc_err == .None)
	_, alloc_err := append(&packed, ..block_buf[:n])
	assert(alloc_err == .None)

	out_buf := make([]u8, len(payload))
	defer delete(out_buf)
	dec_n, dec_err := zstd.decompress(&dec, out_buf, block_buf[:n])
	assert(dec_err == .None)
	assert(bytes.equal(out_buf[:dec_n], payload))

	unpacked: [dynamic]u8
	defer delete(unpacked)
	err = zstd.decompress(&unpacked, packed[:first_len], opts)
	assert(err == .None)
	assert(bytes.equal(unpacked[:], payload))

	for off := 0; off < len(packed); {
		info, info_err := zstd.frame_info(packed[off:])
		assert(info_err == .None)
		fmt.printfln("offset=%d size=%d content=%d window=%d skippable=%v",
			off, info.size, info.content_size, info.window_size, info.skippable)
		off += info.size
	}
}
```

## Prebuilt targets

| Target | Archive | Zig target |
| --- | --- | --- |
| `linux_amd64` | `lib/linux_amd64/libzstd.a` | `x86_64-linux-musl` |
| `linux_arm64` | `lib/linux_arm64/libzstd.a` | `aarch64-linux-musl` |
| `windows_amd64` | `lib/windows_amd64/zstd.lib` | `x86_64-windows-msvc` |
| `darwin_arm64` | `lib/darwin_arm64/libzstd.a` | `aarch64-macos` |
| `darwin_amd64` | `lib/darwin_amd64/libzstd.a` | `x86_64-macos` |

Rebuild all five archives with `bash src/build.sh`. It fetches that pinned
commit into scratch and rebuilds all five archives (requires `git`,
`python3`, `zig`, `llvm-nm`).

## Compatibility and scope

`odin-version.txt` pins the checked compiler, Odin `dev-2026-12a`
(`dev-2026-12-nightly:0cb00f8`).
This package leaves out streaming APIs, dictionary training, internal zstd
threads, and magicless dynamic decompression. `.No_Magic` works with
`decompress_to_slice`; the dynamic overload returns `.Parameter_Unsupported`.
An `Encoder` or `Decoder` is ready at its zero value and is for one thread at
a time.

## License

MIT for the Odin package and build script. BSD 3-Clause for bundled Zstandard
1.6.0 (`lib/`). See [LICENSE](LICENSE).
