package zstd

import "base:runtime"
import "core:c"

DEFAULT_LEVEL :: 3
Error :: enum i32 {
	None = 0, Generic = 1,
	Unknown_Prefix = 10, Version_Unsupported = 12,
	Frame_Parameter_Unsupported = 14, Window_Too_Large = 16,
	Corruption_Detected = 20, Checksum_Wrong = 22,
	Literals_Header_Wrong = 24,
	Dictionary_Corrupted = 30, Dictionary_Wrong = 32, Dictionary_Creation_Failed = 34,
	Parameter_Unsupported = 40, Parameter_Combination_Unsupported = 41,
	Parameter_Out_Of_Bound = 42, Table_Log_Too_Large = 44,
	Max_Symbol_Value_Too_Large = 46, Max_Symbol_Value_Too_Small = 48,
	Cannot_Produce_Uncompressed_Block = 49, Stability_Condition_Not_Respected = 50,
	Stage_Wrong = 60, Init_Missing = 62,
	Memory_Allocation = 64, Workspace_Too_Small = 66,
	Output_Too_Small = 70, Input_Size_Wrong = 72, Output_Buffer_Null = 74,
	No_Forward_Progress_Dest_Full = 80, No_Forward_Progress_Input_Empty = 82,
}

Frame_Flag :: enum { Checksum, No_Magic, No_Size }
Frame_Options :: struct { flags: bit_set[Frame_Flag], window_log: int, prefix: []u8 }
Encoder :: struct { allocator: runtime.Allocator, ctx: ^CCtx }
Decoder :: struct { allocator: runtime.Allocator, ctx: ^DCtx }
@(private = "file") Alloc_Box :: struct { allocator: runtime.Allocator, live: int }

@(private = "file")
custom_alloc :: proc "c" (opaque: rawptr, size: c.size_t) -> rawptr {
	context = runtime.default_context()
	box := (^Alloc_Box)(opaque)
	if size > c.size_t(max(int)) do return nil
	bytes, err := runtime.mem_alloc_bytes(max(int(size), 1), 16, box.allocator)
	if err != .None {
		return nil
	}
	box.live += 1
	return raw_data(bytes)
}

@(private = "file")
custom_free :: proc "c" (opaque: rawptr, address: rawptr) {
	if address == nil {
		return
	}
	context = runtime.default_context()
	box := (^Alloc_Box)(opaque)
	_ = runtime.mem_free(address, box.allocator)
	box.live -= 1
	if box.live == 0 {
		free(box, box.allocator)
	}
}

@(private = "file")
ensure_ctx :: proc(slot: ^^$T, alloc: ^runtime.Allocator, create: proc "c" (Custom_Mem) -> ^T) -> (^T, Error) {
	if slot^ != nil {
		return slot^, .None
	}
	if alloc.procedure == nil {
		alloc^ = context.allocator
	}
	box := new(Alloc_Box, alloc^)
	if box == nil {
		return nil, .Memory_Allocation
	}
	box^ = {alloc^, 1}
	ctx := create({custom_alloc, custom_free, box})
	box.live -= 1
	if box.live == 0 {
		free(box, alloc^)
	}
	if ctx == nil {
		return nil, .Memory_Allocation
	}
	slot^ = ctx
	return ctx, .None
}

@(private = "file")
check_code :: proc(res: c.size_t) -> Error {
	if zstd_is_error(res) != 0 {
		return zstd_get_error_code(res)
	}
	return .None
}

@(private = "file")
slice_ptr :: proc(s: []u8, fallback: ^u8) -> ^u8 {
	if len(s) > 0 do return raw_data(s)
	return fallback
}

encoder_destroy :: proc(e: ^Encoder) {
	if e != nil && e.ctx != nil {
		_ = zstd_free_cctx(e.ctx)
		e.ctx = nil
	}
}

decoder_destroy :: proc(d: ^Decoder) {
	if d != nil && d.ctx != nil {
		_ = zstd_free_dctx(d.ctx)
		d.ctx = nil
	}
}

compress_bound :: proc(length: int) -> int {
	if length < 0 {
		return -1
	}
	res := zstd_compress_bound(c.size_t(length))
	if zstd_is_error(res) != 0 || res > c.size_t(max(int)) {
		return -1
	}
	return int(res)
}

compress_to_slice :: proc(e: ^Encoder, output, input: []u8, level := DEFAULT_LEVEL,
	frame := Frame_Options{}) -> (written: int, err: Error) {
	if e == nil {
		return 0, .Output_Buffer_Null
	}
	if frame.flags != {} || frame.window_log != 0 || len(frame.prefix) > 0 {
		return 0, .Parameter_Unsupported
	}
	ctx := ensure_ctx(&e.ctx, &e.allocator, zstd_create_cctx) or_return
	check_code(zstd_cctx_reset(ctx, .Session_And_Parameters)) or_return
	check_code(zstd_cctx_set_parameter(ctx, .Compression_Level, c.int(level))) or_return
	dummy: u8
	dst := slice_ptr(output, &dummy)
	src := slice_ptr(input, &dummy)
	n := zstd_compress2(ctx, dst, c.size_t(len(output)), src, c.size_t(len(input)))
	check_code(n) or_return
	return int(n), .None
}

decompress_to_slice :: proc(d: ^Decoder, output, input: []u8, frame := Frame_Options{}) -> (written: int, err: Error) {
	if d == nil {
		return 0, .Output_Buffer_Null
	}
	if frame.flags != {} || frame.window_log != 0 || len(frame.prefix) > 0 {
		return 0, .Parameter_Unsupported
	}
	ctx := ensure_ctx(&d.ctx, &d.allocator, zstd_create_dctx) or_return
	check_code(zstd_dctx_reset(ctx, .Session_And_Parameters)) or_return
	dummy: u8
	dst := slice_ptr(output, &dummy)
	src := slice_ptr(input, &dummy)
	n := zstd_decompress_dctx(ctx, dst, c.size_t(len(output)), src, c.size_t(len(input)))
	check_code(n) or_return
	return int(n), .None
}
