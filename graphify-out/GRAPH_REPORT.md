# Graph Report - docs-semantic-graph-d31ef6b3bd2d42ee  (2027-01-02)

## Corpus Check
- 6 files · ~3,532 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 11 file(s) not represented in the graph (top: .a 4, (none) 3, .zst 3)

## Summary
- 82 nodes · 143 edges · 9 communities
- Extraction: 100% EXTRACTED · 0% INFERRED · 0% AMBIGUOUS
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `963654c6`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- C ABI bindings
- Core types and allocation
- Skippable frames and tests
- Docs and build
- Decompression and frame info
- Compression path
- Decompression path
- Compression bound
- Q: How does dynamic decompression bound output?

## God Nodes (most connected - your core abstractions)
1. `round_trip()` - 19 edges
2. `decompress_to_slice()` - 13 edges
3. `compress_to_slice()` - 12 edges
4. `decompress_to_dynamic()` - 10 edges
5. `check_code()` - 7 edges
6. `odin-zstd` - 7 edges
7. `ensure_ctx()` - 6 edges
8. `compress_to_dynamic()` - 6 edges
9. `frame_info()` - 6 edges
10. `Frame_Options` - 6 edges

## Surprising Connections (you probably didn't know these)
- `round_trip()` --calls--> `compress()`  [EXTRACTED]
  zstd_test.odin → zstd.odin
- `round_trip()` --calls--> `decompress()`  [EXTRACTED]
  zstd_test.odin → zstd.odin
- `round_trip()` --uses--> `DEFAULT_LEVEL`  [EXTRACTED]
  zstd_test.odin → zstd.odin
- `compress_bound()` --calls--> `zstd_compress_bound()`  [EXTRACTED]
  zstd.odin → bindings.odin
- `check_code()` --calls--> `zstd_is_error()`  [EXTRACTED]
  zstd.odin → bindings.odin

## Import Cycles
- None detected.

## Communities (9 total, 0 thin omitted)

### Community 0 - "C ABI bindings"
Cohesion: 0.13
Nodes (14): Alloc_Proc, C_Param, CCtx, CONTENTSIZE_ERROR, CONTENTSIZE_UNKNOWN, Custom_Mem, D_Param, DCtx (+6 more)

### Community 1 - "Core types and allocation"
Cohesion: 0.27
Nodes (9): Alloc_Box, compress(), custom_alloc(), custom_free(), decompress(), DEFAULT_LEVEL, ensure_ctx(), Error (+1 more)

### Community 2 - "Skippable frames and tests"
Cohesion: 0.27
Nodes (10): SKIPPABLE_MAGIC, zstd_free_dctx(), append_skippable(), decoder_destroy(), CLI_HELLO, CLI_MULTI, CLI_NOSIZE, decode_worker() (+2 more)

### Community 3 - "Docs and build"
Cohesion: 0.20
Nodes (9): Pinned Odin compiler version, Decoder, Encoder, Frame_Options, odin-zstd, Prebuilt static library targets, Zstandard v1.6.0 (pinned upstream), build() (+1 more)

### Community 4 - "Decompression and frame info"
Cohesion: 0.22
Nodes (10): zstd_decompress_bound(), zstd_find_frame_compressed_size(), zstd_get_error_code(), zstd_get_frame_header(), check_code(), Decoder, decompress_to_dynamic(), Frame (+2 more)

### Community 5 - "Compression path"
Cohesion: 0.20
Nodes (11): zstd_cctx_ref_prefix(), zstd_cctx_reset(), zstd_cctx_set_parameter(), zstd_compress2(), zstd_create_cctx(), zstd_free_cctx(), compress_to_dynamic(), compress_to_slice() (+3 more)

### Community 6 - "Decompression path"
Cohesion: 0.33
Nodes (6): zstd_create_dctx(), zstd_dctx_ref_prefix(), zstd_dctx_reset(), zstd_dctx_set_parameter(), zstd_decompress_dctx(), decompress_to_slice()

### Community 7 - "Compression bound"
Cohesion: 0.67
Nodes (3): zstd_compress_bound(), zstd_is_error(), compress_bound()

### Community 8 - "Q: How does dynamic decompression bound output?"
Cohesion: 0.40
Nodes (4): Answer, Outcome, Q: How does dynamic decompression bound output?, Source Nodes

## Knowledge Gaps
- **6 isolated node(s):** `Pinned Odin compiler version`, `Decoder`, `Encoder`, `Frame_Options`, `Prebuilt static library targets` (+1 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 28 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `round_trip()` connect `Skippable frames and tests` to `Core types and allocation`, `Decompression and frame info`, `Compression path`, `Decompression path`, `Compression bound`?**
  _High betweenness centrality (0.135) - this node is a cross-community bridge._
- **What connects `Pinned Odin compiler version`, `Decoder`, `Encoder` to the rest of the system?**
  _6 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `C ABI bindings` be split into smaller, more focused modules?**
  _Cohesion score 0.13333333333333333 - nodes in this community are weakly interconnected._
- **Why does `decompress_to_slice()` connect `Decompression path` to `Core types and allocation`, `Skippable frames and tests`, `Decompression and frame info`, `Compression path`?**
  _High betweenness centrality (0.085) - this node is a cross-community bridge._
- **Why does `compress_to_slice()` connect `Compression path` to `Core types and allocation`, `Skippable frames and tests`, `Decompression and frame info`?**
  _High betweenness centrality (0.079) - this node is a cross-community bridge._