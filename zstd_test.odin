package zstd

import "base:runtime"
import "core:bytes"
import "core:mem"
import "core:testing"
import "core:thread"

Worker_Data :: struct { input, want: []u8, ok: bool }

decode_worker :: proc(data: ^Worker_Data) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, runtime.heap_allocator(), runtime.heap_allocator())
	track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	context.allocator = mem.tracking_allocator(&track)
	defer mem.tracking_allocator_destroy(&track)
	back := make([]u8, len(data.want))
	dec: Decoder
	written, err := decompress_to_slice(&dec, back, data.input)
	decoder_destroy(&dec)
	ok := err == .None && written == len(data.want) && bytes.equal(back, data.want)
	delete(back)
	data.ok = ok && len(track.allocation_map) == 0 && len(track.bad_free_array) == 0
}

@(test)
round_trip :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	context.allocator = mem.tracking_allocator(&track)
	defer mem.tracking_allocator_destroy(&track)
	defer testing.expectf(t, len(track.allocation_map) == 0 && len(track.bad_free_array) == 0, "leaks or bad frees")
	defer context.allocator = track.backing
	testing.expect(t, compress_bound(-1) == -1)
	random := make([]u8, 1 << 16)
	zeros := make([]u8, 4 << 20)
	out := make([]u8, len(zeros))
	packed := make([]u8, compress_bound(len(zeros)))
	defer delete(random)
	defer delete(zeros)
	defer delete(out)
	defer delete(packed)
	state := u32(0x9e3779b9)
	for &b in random {
		state ~= state << 13
		state ~= state >> 17
		state ~= state << 5
		b = u8(state)
	}
	enc: Encoder
	dec: Decoder
	defer encoder_destroy(&enc)
	defer decoder_destroy(&dec)
	rows := [5]struct { level: int, input: []u8 }{
		{DEFAULT_LEVEL, {}}, {1, {0x42}},
		{9, transmute([]u8)string("The quick brown fox jumps over the lazy dog, again and again.")},
		{DEFAULT_LEVEL, zeros}, {1, random},
	}
	written, err := 0, Error.None
	for row, n in rows {
		bound := compress_bound(len(row.input))
		written, err = compress_to_slice(&enc, packed[:bound], row.input, row.level)
		testing.expectf(t, err == .None && written > 0 && written <= bound, "%d lvl %d: %v", n, row.level, err)
		decoded, derr := decompress_to_slice(&dec, out, packed[:written])
		testing.expectf(t, derr == .None && bytes.equal(out[:decoded], row.input), "%d lvl %d", n, row.level)
		testing.expect(t, len(row.input) < 1 << 20 || written > 0 && len(row.input) / written >= 20_000)
	}
	slots: [8]Worker_Data
	threads: [8]^thread.Thread
	for i in 0 ..< 8 {
		slots[i] = {packed[:written], random, false}
		threads[i] = thread.create_and_start_with_poly_data(&slots[i], decode_worker)
	}
	thread.join_multiple(..threads[:])
	for handle, i in threads {
		thread.destroy(handle)
		testing.expect(t, slots[i].ok, "worker failed")
	}
	frame_len, ferr := compress_to_slice(&enc, packed, random[:4096]) // >= 21 bytes for 20 cuts
	testing.expectf(t, ferr == .None && frame_len >= 21, "trunc frame %d: %v", frame_len, ferr)
	broken: Decoder
	defer decoder_destroy(&broken)
	for i in 0 ..< 20 {
		cut := 1 + i * (frame_len - 1) / 20
		_, terr := decompress_to_slice(&broken, out[:4096], packed[:cut])
		testing.expectf(t, terr != .None, "cut %d decoded", cut)
	}
	_, err = decompress_to_slice(&dec, out[:4096], transmute([]u8)string("not zstd"))
	testing.expect(t, err != .None)
	for frame in ([3]Frame_Options{{flags = {.Checksum}}, {window_log = 12}, {prefix = random[:8]}}) {
		_, cerr := compress_to_slice(&enc, packed, random[:4096], DEFAULT_LEVEL, frame)
		_, derr := decompress_to_slice(&dec, out[:4096], packed[:frame_len], frame)
		testing.expectf(t, cerr == .Parameter_Unsupported && derr == .Parameter_Unsupported, "opts %v", frame)
	}
	_, cerr := compress_to_slice(nil, packed, random[:4096])
	_, derr := decompress_to_slice(nil, out, packed[:frame_len])
	testing.expectf(t, cerr == .Output_Buffer_Null && derr == .Output_Buffer_Null, "nil: %v %v", cerr, derr)
	_, derr = decompress_to_slice(&dec, out[:4095], packed[:frame_len]) // before compress overwrites packed
	_, cerr = compress_to_slice(&enc, packed[:frame_len - 1], random[:4096])
	testing.expectf(t, cerr == .Output_Too_Small && derr == .Output_Too_Small, "too small: %v %v", cerr, derr)
	for i in 0 ..< 100 {
		for j in 0 ..< 4096 {
			random[j] = u8('A' + (i + j) % 26)
		}
		written, err = compress_to_slice(&enc, packed, random[:4096])
		decoded, berr := decompress_to_slice(&dec, out[:4096], packed[:written])
		testing.expectf(t, err == .None && berr == .None && bytes.equal(out[:decoded], random[:4096]), "blk %d", i)
	}
}
