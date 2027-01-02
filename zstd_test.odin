#+test
#+feature dynamic-literals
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
CLI_HELLO :: #load("testdata/hello.zst")
CLI_NOSIZE :: #load("testdata/nosize.zst")
CLI_MULTI :: #load("testdata/multi.zst")
@(test)
round_trip :: proc(t: ^testing.T) {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	track.bad_free_callback = mem.tracking_allocator_bad_free_callback_add_to_array
	context.allocator = mem.tracking_allocator(&track)
	defer mem.tracking_allocator_destroy(&track)
	defer testing.expectf(t, len(track.allocation_map) == 0 && len(track.bad_free_array) == 0, "leaks")
	defer context.allocator = track.backing
	testing.expect(t, compress_bound(-1) == -1)
	zeros, out := make([]u8, 4 << 20), make([]u8, 4 << 20)
	packed, mod := make([]u8, compress_bound(len(zeros))), make([]u8, 3 << 20)
	defer delete(zeros)
	defer delete(out)
	defer delete(packed)
	defer delete(mod)
	state := u32(0x9e3779b9)
	for &b in mod {
		state ~= state << 13
		state ~= state >> 17
		state ~= state << 5
		b = u8(state)
	}
	enc, dec := Encoder{}, Decoder{}
	defer encoder_destroy(&enc)
	defer decoder_destroy(&dec)
	rows := [5]struct { level: int, input: []u8, frame: Frame_Options } {
		{1, {}, {}}, {1, mod[:1 << 16], {flags = {.No_Magic}, window_log = 12}},
		{9, transmute([]u8)string("The quick brown fox jumps over the lazy dog, again and again."), {flags = {.No_Size}}},
		{DEFAULT_LEVEL, {0x42}, {flags = {.Checksum}}}, {DEFAULT_LEVEL, zeros, {flags = {.Checksum, .No_Size}}},
	}
	written, err := 0, Error.None
	for row, n in rows {
		written, err = compress_to_slice(&enc, packed[:compress_bound(len(row.input))], row.input, row.level, row.frame)
		testing.expect(t, err == .None && written > 0 && (len(row.input) < 1 << 20 || len(row.input) / written >= 20_000))
		decoded, derr := decompress_to_slice(&dec, out[:len(row.input)], packed[:written], row.frame)
		testing.expectf(t, derr == .None && bytes.equal(out[:decoded], row.input), "unpack %d", n)
		dyn: [dynamic]u8
		if .No_Magic in row.frame.flags {
			testing.expect(t, decompress(&dyn, packed[:written], row.frame) == .Parameter_Unsupported)
		} else {
			testing.expect(t, compress(&dyn, row.input, row.level, row.frame) == .None)
			back: [dynamic]u8
			derr = decompress(&back, dyn[:], row.frame)
			testing.expectf(t, derr == .None && bytes.equal(back[:], row.input), "dyn unpack %d", n)
			delete(back)
		}
		delete(dyn)
	}
	packed[written - 1] ~= 0xff
	_, werr := decompress_to_slice(&dec, out, packed[:written])
	testing.expect(t, werr == .Checksum_Wrong)
	for i in 0 ..< 100 {
		mod[0] = u8(i)
		written, err = compress_to_slice(&enc, packed, mod[:4096], DEFAULT_LEVEL, rows[1].frame)
		decoded, berr := decompress_to_slice(&dec, out[:4096], packed[:written], rows[1].frame)
		testing.expect(t, err == .None && berr == .None && bytes.equal(out[:decoded], mod[:4096]))
	}
	slots, threads := [8]Worker_Data{}, [8]^thread.Thread{}
	for i in 0 ..< 8 {
		slots[i] = {CLI_MULTI, transmute([]u8)string("part one part two"), false}
		threads[i] = thread.create_and_start_with_poly_data(&slots[i], decode_worker)
	}
	thread.join_multiple(..threads[:])
	for handle, i in threads {
		thread.destroy(handle)
		testing.expect(t, slots[i].ok, "worker failed")
	}
	base := zeros[:3 << 20]
	copy(base, mod)
	copy(mod[len(mod) - 64:], transmute([]u8)string("0123456789abcdef"))
	plain, perr := compress_to_slice(&enc, packed, mod)
	pref, qerr := compress_to_slice(&enc, out, mod, DEFAULT_LEVEL, Frame_Options{prefix = base})
	testing.expect(t, perr == .None && qerr == .None && pref * 100 < plain)
	got, gerr := decompress_to_slice(&dec, packed[:len(mod)], out[:pref], Frame_Options{prefix = base})
	testing.expect(t, gerr == .None && bytes.equal(packed[:got], mod))
	pdyn: [dynamic]u8
	testing.expect(t, decompress(&pdyn, out[:pref], Frame_Options{prefix = base}) == .None && bytes.equal(pdyn[:], mod))
	delete(pdyn)
	part1, part2 := transmute([]u8)string("first frame payload"), transmute([]u8)string("second frame payload")
	idx := transmute([]u8)string("idx-v1")
	stream: [dynamic]u8
	defer delete(stream)
	testing.expect(t, compress(&stream, part1) == .None)
	testing.expect(t, append_skippable(&stream, idx) == .None)
	testing.expect(t, compress(&stream, part2) == .None)
	sizes, off := [3]int{len(part1), len(idx), len(part2)}, 0
	for i in 0 ..< 3 {
		info, ferr := frame_info(stream[off:])
		testing.expectf(t, ferr == .None && info.skippable == (i == 1) && info.content_size == i64(sizes[i]), "frame %d", i)
		testing.expect(t, info.skippable || info.window_size > 0)
		off += info.size
	}
	testing.expect(t, off == len(stream))
	joined := [dynamic]u8{u8('>')}
	defer delete(joined)
	testing.expect(t, decompress(&joined, stream[:]) == .None)
	testing.expect(t, len(joined) == 1 + len(part1) + len(part2) && joined[0] == u8('>'))
	testing.expect(t, bytes.equal(joined[1:1 + len(part1)], part1) && bytes.equal(joined[1 + len(part1):], part2))
	clear(&joined)
	testing.expect(t, decompress(&joined, CLI_HELLO) == .None && string(joined[:]) == "hello zstd 1.6.0\n")
	clear(&joined)
	testing.expect(t, decompress(&joined, CLI_NOSIZE) == .None && string(joined[:]) == "streamed frame without size\n")
	clear(&joined)
	testing.expect(t, decompress(&joined, CLI_MULTI) == .None && string(joined[:]) == "part one part two")
	ninfo, nferr := frame_info(CLI_NOSIZE)
	testing.expect(t, nferr == .None && ninfo.content_size == -1)
	hello := transmute([]u8)CLI_HELLO
	testing.expect(t, len(hello) >= 21) // twenty cuts need twenty distinct offsets
	for i in 0 ..< 20 {
		cut := 1 + i * (len(hello) - 1) / 20
		_, terr := decompress_to_slice(&dec, out[:64], hello[:cut])
		mark := [dynamic]u8{u8(0xaa)}
		testing.expectf(t, terr != .None && decompress(&mark, hello[:cut]) != .None && len(mark) == 1, "cut %d", cut)
		delete(mark)
	}
	_, cerr := compress_to_slice(&enc, packed[:4], part1)
	_, derr := decompress_to_slice(&dec, out[:16], CLI_HELLO)
	testing.expect(t, cerr == .Output_Too_Small && derr == .Output_Too_Small)
	small := [dynamic]u8{u8(0xaa)}
	testing.expect(t, decompress(&small, CLI_HELLO, Frame_Options{}, 16) == .Output_Too_Small && len(small) == 1)
	testing.expect(t, compress(&small, part1, DEFAULT_LEVEL, Frame_Options{window_log = 99}) == .Parameter_Out_Of_Bound && len(small) == 1)
	testing.expect(t, decompress(&small, CLI_HELLO, Frame_Options{}, -1) == .Parameter_Out_Of_Bound)
	delete(small)
	_, nerr1 := compress_to_slice(nil, packed[:8], part1)
	_, nerr2 := decompress_to_slice(nil, out[:8], CLI_HELLO)
	nerr3 := decompress_to_dynamic(nil, CLI_HELLO)
	testing.expect(t, nerr1 == .Output_Buffer_Null && nerr2 == .Output_Buffer_Null && nerr3 == .Output_Buffer_Null)
	_, ferr1 := frame_info(nil)
	_, ferr2 := frame_info(transmute([]u8)string("not zstd"))
	testing.expect(t, ferr1 != .None && ferr2 != .None)
}
