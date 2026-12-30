#+private
package zstd

import "core:c"

LIB :: (
	"lib/linux_amd64/libzstd.a"  when ODIN_OS == .Linux   && ODIN_ARCH == .amd64
	else "lib/linux_arm64/libzstd.a"  when ODIN_OS == .Linux   && ODIN_ARCH == .arm64
	else "lib/windows_amd64/zstd.lib" when ODIN_OS == .Windows && ODIN_ARCH == .amd64
	else "lib/darwin_arm64/libzstd.a" when ODIN_OS == .Darwin  && ODIN_ARCH == .arm64
	else "lib/darwin_amd64/libzstd.a" when ODIN_OS == .Darwin  && ODIN_ARCH == .amd64
	else ""
)

when LIB == "" {
	#panic("zstd: unsupported target; run src/build.sh for a supported target")
}
when LIB != "" {
	when !#exists(LIB) {
		#panic("zstd: missing static library " + LIB + "; run src/build.sh to build it")
	}
}

foreign import zstd_lib { LIB }

CCtx :: struct {}
DCtx :: struct {}

Alloc_Proc :: #type proc "c" (opaque: rawptr, size: c.size_t) -> rawptr
Free_Proc :: #type proc "c" (opaque: rawptr, address: rawptr)
Custom_Mem :: struct { custom_alloc: Alloc_Proc, custom_free: Free_Proc, opaque: rawptr }

Reset_Directive :: enum c.int { Session_Only = 1, Parameters = 2, Session_And_Parameters = 3 }
C_Param :: enum c.int {
	Format                        = 10, // ZSTD_c_format = ZSTD_c_experimentalParam2
	Compression_Level             = 100,
	Window_Log                    = 101,
	Enable_Long_Distance_Matching = 160,
	Content_Size_Flag             = 200,
	Checksum_Flag                 = 201,
}
D_Param :: enum c.int { Format = 1000 } // ZSTD_d_format = ZSTD_d_experimentalParam1
Format :: enum c.int { Zstd1 = 0, Magicless = 1 }
Frame_Type :: enum c.int { Frame = 0, Skippable = 1 }

Frame_Header :: struct {
	content_size, window_size: c.ulonglong,
	block_size_max: c.uint,
	frame_type: Frame_Type,
	header_size, dict_id, checksum_flag, _reserved1, _reserved2: c.uint,
}
CONTENTSIZE_UNKNOWN :: ~c.ulonglong(0)
CONTENTSIZE_ERROR :: ~c.ulonglong(0) - 1
SKIPPABLE_MAGIC :: u32le(0x184D2A50)
@(default_calling_convention = "c")
foreign zstd_lib {
	@(link_name = "ZSTD_compressBound")       zstd_compress_bound     :: proc(src_size: c.size_t) -> c.size_t ---
	@(link_name = "ZSTD_isError")             zstd_is_error           :: proc(code: c.size_t) -> c.uint ---
	@(link_name = "ZSTD_getErrorCode")        zstd_get_error_code     :: proc(code: c.size_t) -> Error ---
	@(link_name = "ZSTD_createCCtx_advanced") zstd_create_cctx        :: proc(mem: Custom_Mem) -> ^CCtx ---
	@(link_name = "ZSTD_freeCCtx")            zstd_free_cctx          :: proc(cctx: ^CCtx) -> c.size_t ---
	@(link_name = "ZSTD_createDCtx_advanced") zstd_create_dctx        :: proc(mem: Custom_Mem) -> ^DCtx ---
	@(link_name = "ZSTD_freeDCtx")            zstd_free_dctx          :: proc(dctx: ^DCtx) -> c.size_t ---
	@(link_name = "ZSTD_CCtx_reset") zstd_cctx_reset :: proc(cctx: ^CCtx, reset: Reset_Directive) -> c.size_t ---
	@(link_name = "ZSTD_DCtx_reset") zstd_dctx_reset :: proc(dctx: ^DCtx, reset: Reset_Directive) -> c.size_t ---
	@(link_name = "ZSTD_CCtx_setParameter")
	zstd_cctx_set_parameter :: proc(cctx: ^CCtx, param: C_Param, value: c.int) -> c.size_t ---
	@(link_name = "ZSTD_compress2")
	zstd_compress2 :: proc(
		cctx: ^CCtx, dst: rawptr, dst_capacity: c.size_t, src: rawptr, src_size: c.size_t,
	) -> c.size_t ---
	@(link_name = "ZSTD_decompressDCtx")
	zstd_decompress_dctx :: proc(
		dctx: ^DCtx, dst: rawptr, dst_capacity: c.size_t, src: rawptr, src_size: c.size_t,
	) -> c.size_t ---
	@(link_name = "ZSTD_DCtx_setParameter")
	zstd_dctx_set_parameter :: proc(dctx: ^DCtx, param: D_Param, value: c.int) -> c.size_t ---
	@(link_name = "ZSTD_CCtx_refPrefix")
	zstd_cctx_ref_prefix :: proc(cctx: ^CCtx, prefix: rawptr, prefix_size: c.size_t) -> c.size_t ---
	@(link_name = "ZSTD_DCtx_refPrefix")
	zstd_dctx_ref_prefix :: proc(dctx: ^DCtx, prefix: rawptr, prefix_size: c.size_t) -> c.size_t ---
	@(link_name = "ZSTD_decompressBound")
	zstd_decompress_bound :: proc(src: rawptr, src_size: c.size_t) -> c.ulonglong ---
	@(link_name = "ZSTD_findFrameCompressedSize")
	zstd_find_frame_compressed_size :: proc(src: rawptr, src_size: c.size_t) -> c.size_t ---
	@(link_name = "ZSTD_getFrameHeader")
	zstd_get_frame_header :: proc(zfh: ^Frame_Header, src: rawptr, src_size: c.size_t) -> c.size_t ---
}
