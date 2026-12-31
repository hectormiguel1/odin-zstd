package zstd

import "base:runtime"
import "core:c"
import core_compress "core:compress"
import "core:log"
import "core:math/bits"

DEFAULT_LEVEL :: 3
Error :: enum i32 {
	None = 0, Generic = 1, Unknown_Prefix = 10, Version_Unsupported = 12,
	Frame_Parameter_Unsupported = 14, Window_Too_Large = 16, Corruption_Detected = 20,
	Checksum_Wrong = 22, Literals_Header_Wrong = 24, Dictionary_Corrupted = 30,
	Dictionary_Wrong = 32, Dictionary_Creation_Failed = 34, Parameter_Unsupported = 40,
	Parameter_Combination_Unsupported = 41, Parameter_Out_Of_Bound = 42, Table_Log_Too_Large = 44,
	Max_Symbol_Value_Too_Large = 46, Max_Symbol_Value_Too_Small = 48,
	Cannot_Produce_Uncompressed_Block = 49, Stability_Condition_Not_Respected = 50,
	Stage_Wrong = 60, Init_Missing = 62, Memory_Allocation = 64, Workspace_Too_Small = 66,
	Output_Too_Small = 70, Input_Size_Wrong = 72, Output_Buffer_Null = 74,
	No_Forward_Progress_Dest_Full = 80, No_Forward_Progress_Input_Empty = 82,
}
Frame_Flag :: enum { Checksum, No_Magic, No_Size }
Frame_Options :: struct { flags: bit_set[Frame_Flag], window_log: int, prefix: []u8 }
Encoder :: struct { allocator: runtime.Allocator, ctx: ^CCtx }
Decoder :: struct { allocator: runtime.Allocator, ctx: ^DCtx }
Frame :: struct { size: int, content_size: i64, window_size: int, skippable: bool }
@(private = "file") Alloc_Box :: struct { allocator: runtime.Allocator, live: int }
@(private = "file") custom_alloc :: proc "c" (opaque: rawptr, size: c.size_t) -> rawptr {
	context = runtime.default_context()
	box := (^Alloc_Box)(opaque)
	if size > c.size_t(max(int)) do return nil
	bytes, err := runtime.mem_alloc_bytes(max(int(size), 1), 16, box.allocator)
	if err != .None do return nil
	box.live += 1
	return raw_data(bytes)
}
@(private = "file") custom_free :: proc "c" (opaque: rawptr, address: rawptr) {
	if address == nil do return
	context = runtime.default_context()
	box := (^Alloc_Box)(opaque)
	_ = runtime.mem_free(address, box.allocator)
	box.live -= 1
	if box.live == 0 do free(box, box.allocator)
}
@(private = "file") ensure_ctx :: proc(slot: ^^$T, alloc: ^runtime.Allocator,
	create: proc "c" (Custom_Mem) -> ^T) -> (^T, Error) {
	if slot^ != nil do return slot^, .None
	if alloc.procedure == nil do alloc^ = context.allocator
	box := new(Alloc_Box, alloc^)
	if box == nil {
		log.error("zstd: failed to allocate context state")
		return nil, .Memory_Allocation
	}
	box^ = {alloc^, 1}
	ctx := create({custom_alloc, custom_free, box})
	box.live -= 1
	if box.live == 0 do free(box, alloc^)
	if ctx == nil {
		log.error("zstd: failed to create codec context")
		return nil, .Memory_Allocation
	}
	slot^ = ctx
	log.debug("zstd: created codec context")
	return ctx, .None
}
@(private = "file") check_code :: proc(res: c.size_t, operation: string, location := #caller_location) -> Error {
	if zstd_is_error(res) != 0 {
		err := zstd_get_error_code(res)
		level := log.Level.Warning if err == .Output_Too_Small else log.Level.Error
		log.logf(level, "zstd: %s failed (%v)", operation, err, location=location)
		return err
	}
	return .None
}
@(private = "file") slice_ptr :: proc(s: []u8, fallback: ^u8) -> ^u8 {
	if len(s) > 0 do return raw_data(s)
	return fallback
}
encoder_destroy :: proc(e: ^Encoder) {
	if e != nil && e.ctx != nil {
		_ = zstd_free_cctx(e.ctx)
		e.ctx = nil
		log.debug("zstd: destroyed encoder context")
	}
}
decoder_destroy :: proc(d: ^Decoder) {
	if d != nil && d.ctx != nil {
		_ = zstd_free_dctx(d.ctx)
		d.ctx = nil
		log.debug("zstd: destroyed decoder context")
	}
}
compress_bound :: proc(length: int) -> int {
	if length < 0 {
		log.warnf("zstd: negative compression input size %d", length)
		return -1
	}
	res := zstd_compress_bound(c.size_t(length))
	if zstd_is_error(res) != 0 || res > c.size_t(max(int)) {
		log.warnf("zstd: no usable compression bound for %d input bytes", length)
		return -1
	}
	return int(res)
}
compress_to_slice :: proc(e: ^Encoder, output, input: []u8, level := DEFAULT_LEVEL,
	frame := Frame_Options{}) -> (written: int, err: Error) {
	if e == nil {
		log.warn("zstd: compression requires an encoder")
		return 0, .Output_Buffer_Null
	}
	ctx := ensure_ctx(&e.ctx, &e.allocator, zstd_create_cctx) or_return
	check_code(zstd_cctx_reset(ctx, .Session_And_Parameters), "resetting encoder") or_return
	check_code(zstd_cctx_set_parameter(ctx, .Compression_Level, c.int(level)), "setting compression level") or_return
	if .Checksum in frame.flags {
		check_code(zstd_cctx_set_parameter(ctx, .Checksum_Flag, 1), "enabling checksum") or_return
	}
	if .No_Size in frame.flags {
		check_code(zstd_cctx_set_parameter(ctx, .Content_Size_Flag, 0), "disabling content size") or_return
	}
	if .No_Magic in frame.flags {
		check_code(zstd_cctx_set_parameter(ctx, .Format, c.int(Format.Magicless)), "setting encoder format") or_return
	}
	window_log := frame.window_log
	if window_log == 0 && len(frame.prefix) > 0 {
		total := uint(len(frame.prefix)) + uint(len(input))
		max_log := 31
		if size_of(uintptr) != 8 do max_log = 30
		window_log = clamp(bits.len_uint(max(total, 1) - 1), 10, max_log)
	}
	if window_log != 0 {
		check_code(zstd_cctx_set_parameter(ctx, .Window_Log, c.int(window_log)), "setting compression window log") or_return
	}
	if len(frame.prefix) > 0 {
		check_code(zstd_cctx_set_parameter(ctx, .Enable_Long_Distance_Matching, 1), "enabling long-distance matching") or_return
		check_code(zstd_cctx_ref_prefix(ctx, raw_data(frame.prefix), c.size_t(len(frame.prefix))),
			"setting encoder prefix") or_return
	}
	log.debugf("zstd: compressing %d bytes into a %d-byte buffer (level=%d, flags=%v, window_log=%d, prefix_bytes=%d)",
		len(input), len(output), level, frame.flags, window_log, len(frame.prefix))
	dummy: u8
	n := zstd_compress2(ctx, slice_ptr(output, &dummy), c.size_t(len(output)),
		slice_ptr(input, &dummy), c.size_t(len(input)))
	check_code(n, "compressing input") or_return
	log.infof("zstd: compressed %d bytes to %d bytes", len(input), n)
	return int(n), .None
}
decompress_to_slice :: proc(d: ^Decoder, output, input: []u8,
	frame := Frame_Options{}) -> (written: int, err: Error) {
	if d == nil {
		log.warn("zstd: decompression requires a decoder")
		return 0, .Output_Buffer_Null
	}
	ctx := ensure_ctx(&d.ctx, &d.allocator, zstd_create_dctx) or_return
	check_code(zstd_dctx_reset(ctx, .Session_And_Parameters), "resetting decoder") or_return
	if .No_Magic in frame.flags {
		check_code(zstd_dctx_set_parameter(ctx, .Format, c.int(Format.Magicless)), "setting decoder format") or_return
	}
	if len(frame.prefix) > 0 {
		check_code(zstd_dctx_ref_prefix(ctx, raw_data(frame.prefix), c.size_t(len(frame.prefix))),
			"setting decoder prefix") or_return
	}
	log.debugf("zstd: decompressing %d bytes into a %d-byte buffer (flags=%v, prefix_bytes=%d)",
		len(input), len(output), frame.flags, len(frame.prefix))
	dummy: u8
	n := zstd_decompress_dctx(ctx, slice_ptr(output, &dummy), c.size_t(len(output)),
		slice_ptr(input, &dummy), c.size_t(len(input)))
	check_code(n, "decompressing input") or_return
	log.infof("zstd: decompressed %d bytes to %d bytes", len(input), n)
	return int(n), .None
}
compress_to_dynamic :: proc(output: ^[dynamic]u8, input: []u8, level := DEFAULT_LEVEL,
	frame := Frame_Options{}, allocator := context.allocator) -> Error {
	if output == nil {
		log.warn("zstd: compression requires an output buffer")
		return .Output_Buffer_Null
	}
	bound := compress_bound(len(input))
	if bound < 0 do return .Input_Size_Wrong
	if output.allocator.procedure == nil do output.allocator = allocator
	start := len(output)
	if bound > max(int) - start {
		log.warnf("zstd: compression bound %d overflows output length %d", bound, start)
		return .Output_Too_Small
	}
	if non_zero_resize(output, start + bound) != .None {
		log.errorf("zstd: failed to resize compression output to %d bytes", start + bound)
		return .Memory_Allocation
	}
	enc := Encoder{allocator = allocator}
	defer encoder_destroy(&enc)
	written, err := compress_to_slice(&enc, output[start:], input, level, frame)
	if err == .None do _ = non_zero_resize(output, start + written)
	else do _ = non_zero_resize(output, start)
	return err
}
compress :: proc{compress_to_slice, compress_to_dynamic}
decompress_to_dynamic :: proc(output: ^[dynamic]u8, input: []u8, frame := Frame_Options{},
	max_output_size := core_compress.COMPRESS_OUTPUT_ALLOCATE_MAX, allocator := context.allocator) -> Error {
	if output == nil {
		log.warn("zstd: decompression requires an output buffer")
		return .Output_Buffer_Null
	}
	if .No_Magic in frame.flags {
		log.warn("zstd: dynamic decompression does not support magicless frames")
		return .Parameter_Unsupported
	}
	if max_output_size < 0 {
		log.warnf("zstd: negative decompression output limit %d", max_output_size)
		return .Parameter_Out_Of_Bound
	}
	dummy: u8
	src := slice_ptr(input, &dummy)
	bound := zstd_decompress_bound(src, c.size_t(len(input)))
	if bound == CONTENTSIZE_ERROR {
		err := check_code(zstd_find_frame_compressed_size(src, c.size_t(len(input))), "finding compressed frame size")
		if err == .None {
			log.errorf("zstd: invalid decompression bound for %d input bytes", len(input))
			return .Corruption_Detected
		}
		return err
	}
	if bound > c.ulonglong(max_output_size) {
		log.warnf("zstd: decompression bound %d exceeds the %d-byte output limit", bound, max_output_size)
		return .Output_Too_Small
	}
	if output.allocator.procedure == nil do output.allocator = allocator
	start := len(output)
	if int(bound) > max(int) - start {
		log.warnf("zstd: decompression bound %d overflows output length %d", bound, start)
		return .Output_Too_Small
	}
	if non_zero_resize(output, start + int(bound)) != .None {
		log.errorf("zstd: failed to resize decompression output to %d bytes", start + int(bound))
		return .Memory_Allocation
	}
	dec := Decoder{allocator = allocator}
	defer decoder_destroy(&dec)
	written, err := decompress_to_slice(&dec, output[start:], input, frame)
	if err == .None do _ = non_zero_resize(output, start + written)
	else do _ = non_zero_resize(output, start)
	return err
}
decompress :: proc{decompress_to_slice, decompress_to_dynamic}
frame_info :: proc(input: []u8) -> (frame: Frame, err: Error) {
	if len(input) == 0 {
		log.warn("zstd: cannot inspect an empty frame buffer")
		return {}, .Input_Size_Wrong
	}
	hdr: Frame_Header
	rc := zstd_get_frame_header(&hdr, raw_data(input), c.size_t(len(input)))
	check_code(rc, "reading frame header") or_return
	if rc > 0 {
		log.warnf("zstd: incomplete frame header (%d bytes available, %d required)", len(input), rc)
		return {}, .Input_Size_Wrong
	}
	sz := zstd_find_frame_compressed_size(raw_data(input), c.size_t(len(input)))
	check_code(sz, "finding compressed frame size") or_return
	content := i64(-1)
	if hdr.content_size != CONTENTSIZE_UNKNOWN {
		if hdr.content_size > c.ulonglong(max(i64)) {
			log.warnf("zstd: frame content size %d exceeds the supported range", hdr.content_size)
			return {}, .Frame_Parameter_Unsupported
		}
		content = i64(hdr.content_size)
	}
	log.debugf("zstd: inspected %d-byte frame (content_size=%d, window_size=%d, skippable=%v)",
		sz, content, hdr.window_size, hdr.frame_type == .Skippable)
	return Frame{size = int(sz), content_size = content, window_size = int(hdr.window_size),
		skippable = hdr.frame_type == .Skippable}, .None
}
append_skippable :: proc(output: ^[dynamic]u8, content: []u8) -> Error {
	if output == nil {
		log.warn("zstd: appending a skippable frame requires an output buffer")
		return .Output_Buffer_Null
	}
	if len(content) > int(max(u32)) {
		log.warnf("zstd: skippable frame payload of %d bytes exceeds the supported size", len(content))
		return .Input_Size_Wrong
	}
	start := len(output)
	if len(content) > max(int) - 8 - start {
		log.warnf("zstd: skippable frame with %d payload bytes overflows output length %d", len(content), start)
		return .Output_Too_Small
	}
	if non_zero_resize(output, start + 8 + len(content)) != .None {
		log.errorf("zstd: failed to resize skippable frame output to %d bytes", start + 8 + len(content))
		return .Memory_Allocation
	}
	header := transmute([8]u8)[2]u32le{SKIPPABLE_MAGIC, u32le(len(content))}
	copy(output[start:], header[:])
	copy(output[start + 8:], content)
	log.infof("zstd: appended skippable frame with %d payload bytes", len(content))
	return .None
}
