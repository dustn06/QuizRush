// =============================================================================
// assets.zig — Asset management for GameCardApp
// Image loading (STB-style), deck bundle pack/unpack (.gcpkg),
// QR code generation, WAV audio loading.
//
// .gcpkg format: a custom archive
//   [4 bytes magic "GCPK"]
//   [4 bytes big-endian: number of entries]
//   For each entry:
//     [2 bytes big-endian: filename length]
//     [filename bytes]
//     [4 bytes big-endian: data length]
//     [data bytes]
//   First entry is always "manifest.json".
// =============================================================================
const std = @import("std");
const fs  = std.fs;
const mem = std.mem;
const Allocator = std.mem.Allocator;

// ── Global allocator ──────────────────────────────────────────────────────────
var gpa = std.heap.GeneralPurposeAllocator(.{}){};
fn alloc() Allocator {
    return gpa.allocator();
}

// ── C imports ─────────────────────────────────────────────────────────────────
const c = @cImport({
    @cDefine("STB_IMAGE_IMPLEMENTATION", "");
    @cDefine("STBI_NO_THREAD_LOCALS",    "");
    @cInclude("stb_image.h");

    @cDefine("STB_IMAGE_WRITE_IMPLEMENTATION", "");
    @cInclude("stb_image_write.h");
});

// ── QR encoding ───────────────────────────────────────────────────────────────
// Pure-Zig QR code generator (micro implementation: alphanumeric/byte mode,
// error correction level M, automatic version selection up to version 10).
// Renders each module as (scale×scale) pixels, writes PNG via stb_image_write.

const QR_MAX_VERSION: usize = 10;
const QR_MAX_MODULES: usize = 4 * QR_MAX_VERSION + 17; // version 10 → 57 modules

const QrCode = struct {
    size: usize,
    modules: [QR_MAX_MODULES][QR_MAX_MODULES]bool,
    is_function: [QR_MAX_MODULES][QR_MAX_MODULES]bool,
};

// ── GCPKG archive magic ───────────────────────────────────────────────────────
const GCPKG_MAGIC = "GCPK";

// ── Image loading ─────────────────────────────────────────────────────────────

export fn asset_load_image(
    path: ?[*:0]const u8,
    w: ?*c_int,
    h: ?*c_int,
) ?[*]u8 {
    const p = path orelse return null;
    var width:    c_int = 0;
    var height:   c_int = 0;
    var channels: c_int = 0;
    const pixels = c.stbi_load(p, &width, &height, &channels, 4); // force RGBA
    if (pixels == null) return null;
    if (w) |ww| ww.* = width;
    if (h) |hh| hh.* = height;
    return @ptrCast(pixels);
}

export fn asset_free_image(pixels: ?[*]u8) void {
    if (pixels) |p| c.stbi_image_free(p);
}

// ── Deck bundle pack/unpack ───────────────────────────────────────────────────

export fn asset_pack_deck(
    deck_json_path: ?[*:0]const u8,
    assets_dir:     ?[*:0]const u8,
    out_path:       ?[*:0]const u8,
) c_int {
    const dj = deck_json_path orelse return -1;
    const ad = assets_dir     orelse return -1;
    const op = out_path       orelse return -1;
    packDeck(mem.span(dj), mem.span(ad), mem.span(op)) catch return -1;
    return 0;
}

fn packDeck(deck_json_path: []const u8, assets_dir: []const u8, out_path: []const u8) !void {
    const a = alloc();

    // Read manifest (deck JSON)
    const manifest_file = try fs.cwd().openFile(deck_json_path, .{});
    const manifest_data = try manifest_file.readToEndAlloc(a, 32 * 1024 * 1024);
    defer a.free(manifest_data);
    manifest_file.close();

    // Collect asset files from assets_dir
    const Entry = struct { name: []u8, data: []u8 };
    var entries = std.ArrayList(Entry).init(a);
    defer {
        for (entries.items) |e| { a.free(e.name); a.free(e.data); }
        entries.deinit();
    }

    // Try to open assets dir; skip gracefully if missing
    if (fs.cwd().openDir(assets_dir, .{ .iterate = true })) |dir_handle| {
        var dir = dir_handle;
        defer dir.close();
        var iter = dir.iterate();
        while (try iter.next()) |entry| {
            if (entry.kind != .file) continue;
            const file = try dir.openFile(entry.name, .{});
            defer file.close();
            const data = try file.readToEndAlloc(a, 64 * 1024 * 1024);
            const name = try a.dupe(u8, entry.name);
            try entries.append(.{ .name = name, .data = data });
        }
    } else |_| {}

    // Write archive
    const out_file = try fs.cwd().createFile(out_path, .{});
    defer out_file.close();
    const writer = out_file.writer();

    // Magic
    try writer.writeAll(GCPKG_MAGIC);
    // Entry count: 1 (manifest) + assets
    const count: u32 = @intCast(1 + entries.items.len);
    var count_buf: [4]u8 = undefined;
    mem.writeInt(u32, &count_buf, count, .big);
    try writer.writeAll(&count_buf);

    // Write manifest first
    try writeArchiveEntry(writer, "manifest.json", manifest_data);

    // Write asset entries
    for (entries.items) |e| {
        try writeArchiveEntry(writer, e.name, e.data);
    }
}

fn writeArchiveEntry(writer: anytype, name: []const u8, data: []const u8) !void {
    // name length (2 bytes BE)
    var nlen_buf: [2]u8 = undefined;
    mem.writeInt(u16, &nlen_buf, @intCast(name.len), .big);
    try writer.writeAll(&nlen_buf);
    try writer.writeAll(name);
    // data length (4 bytes BE)
    var dlen_buf: [4]u8 = undefined;
    mem.writeInt(u32, &dlen_buf, @intCast(data.len), .big);
    try writer.writeAll(&dlen_buf);
    try writer.writeAll(data);
}

export fn asset_unpack_deck(
    pkg_path:    ?[*:0]const u8,
    extract_dir: ?[*:0]const u8,
) ?[*:0]u8 {
    const pp = pkg_path    orelse return null;
    const ed = extract_dir orelse return null;
    return unpackDeck(mem.span(pp), mem.span(ed)) catch null;
}

fn unpackDeck(pkg_path: []const u8, extract_dir: []const u8) !?[*:0]u8 {
    const a = alloc();

    const pkg_file = try fs.cwd().openFile(pkg_path, .{});
    defer pkg_file.close();
    const reader = pkg_file.reader();

    // Check magic
    var magic: [4]u8 = undefined;
    try reader.readNoEof(&magic);
    if (!mem.eql(u8, &magic, GCPKG_MAGIC)) return error.InvalidArchive;

    // Read count
    var count_buf: [4]u8 = undefined;
    try reader.readNoEof(&count_buf);
    const count = mem.readInt(u32, &count_buf, .big);

    // Create extract dir
    fs.cwd().makePath(extract_dir) catch {};
    var out_dir = try fs.cwd().openDir(extract_dir, .{});
    defer out_dir.close();

    var manifest_json: ?[]u8 = null;

    for (0..count) |_| {
        // Read name length
        var nlen_buf: [2]u8 = undefined;
        try reader.readNoEof(&nlen_buf);
        const nlen = mem.readInt(u16, &nlen_buf, .big);

        const name = try a.alloc(u8, nlen);
        defer a.free(name);
        try reader.readNoEof(name);

        // Read data length
        var dlen_buf: [4]u8 = undefined;
        try reader.readNoEof(&dlen_buf);
        const dlen = mem.readInt(u32, &dlen_buf, .big);

        const data = try a.alloc(u8, dlen);
        defer a.free(data);
        try reader.readNoEof(data);

        // Write to extract dir — sanitize name (no path traversal)
        const safe_name = fs.path.basename(name);
        {
            const out_file = try out_dir.createFile(safe_name, .{});
            defer out_file.close();
            try out_file.writeAll(data);
        }

        // Keep manifest
        if (mem.eql(u8, safe_name, "manifest.json") and manifest_json == null) {
            manifest_json = try a.dupe(u8, data);
        }
    }

    if (manifest_json) |mj| {
        defer a.free(mj);
        const result = try a.dupeZ(u8, mj);
        return result.ptr;
    }
    const result = try a.dupeZ(u8, "{}");
    return result.ptr;
}

// ── QR code generation ────────────────────────────────────────────────────────
// Minimal QR encoder: byte mode, error correction L, versions 1-10.
// Uses the standard Reed-Solomon + format/data placement algorithm.

export fn asset_gen_qr(
    text:     ?[*:0]const u8,
    out_path: ?[*:0]const u8,
    size_px:  c_int,
) c_int {
    const t = text     orelse return -1;
    const p = out_path orelse return -1;
    genQr(mem.span(t), mem.span(p), @intCast(size_px)) catch return -1;
    return 0;
}

// GF(256) arithmetic for Reed-Solomon
const GF_EXP = blk: {
    var exp: [512]u8 = undefined;
    var log: [256]u8 = undefined;
    var x: u16 = 1;
    for (0..255) |i| {
        exp[i] = @intCast(x);
        log[@intCast(x)] = @intCast(i);
        x <<= 1;
        if (x & 0x100 != 0) x ^= 0x11D;
    }
    for (255..512) |i| exp[i] = exp[i - 255];
    log[0] = 0; // undefined but set to avoid UB
    break :blk .{ .exp = exp, .log = log };
};

fn gfMul(a_val: u8, b_val: u8) u8 {
    if (a_val == 0 or b_val == 0) return 0;
    const sum: u16 = @as(u16, GF_EXP.log[a_val]) + @as(u16, GF_EXP.log[b_val]);
    return GF_EXP.exp[sum % 255];
}

// Generator polynomial coefficients for EC codewords
fn rsGeneratorPoly(alloc_local: Allocator, ec_count: usize) ![]u8 {
    var poly = try alloc_local.alloc(u8, ec_count + 1);
    @memset(poly, 0);
    poly[0] = 1;

    for (0..ec_count) |i| {
        const factor_b = GF_EXP.exp[i];
        for (0..ec_count) |j| {
            poly[j] = gfMul(poly[j], factor_b) ^ (if (j + 1 < poly.len) poly[j + 1] else 0);
        }
        poly[ec_count] = gfMul(poly[ec_count], factor_b);
    }
    return poly;
}

fn rsDivide(alloc_local: Allocator, data: []const u8, poly: []const u8) ![]u8 {
    const ec_count = poly.len - 1;
    const result = try alloc_local.alloc(u8, ec_count);
    @memset(result, 0);

    for (data) |byte| {
        const factor = byte ^ result[0];
        mem.copyForwards(u8, result[0..ec_count - 1], result[1..ec_count]);
        result[ec_count - 1] = 0;
        for (0..ec_count) |j| {
            result[j] ^= gfMul(poly[j + 1], factor);
        }
    }
    return result;
}

// QR version capacity table (data codewords, EC codewords) for error level L
const VersionInfo = struct { data_cw: usize, ec_cw: usize };
const VERSION_INFO = [10]VersionInfo{
    .{ .data_cw = 19,  .ec_cw = 7  }, // v1
    .{ .data_cw = 34,  .ec_cw = 10 }, // v2
    .{ .data_cw = 55,  .ec_cw = 15 }, // v3
    .{ .data_cw = 80,  .ec_cw = 20 }, // v4
    .{ .data_cw = 108, .ec_cw = 26 }, // v5
    .{ .data_cw = 136, .ec_cw = 36 }, // v6
    .{ .data_cw = 156, .ec_cw = 40 }, // v7
    .{ .data_cw = 194, .ec_cw = 48 }, // v8
    .{ .data_cw = 232, .ec_cw = 60 }, // v9
    .{ .data_cw = 274, .ec_cw = 74 }, // v10
};

fn genQr(text: []const u8, out_path: []const u8, size_px: i32) !void {
    const a = alloc();

    // Choose version
    // Byte mode header: 4 bits mode + 8 bits length + 8*len bits data + 4 bits terminator
    const data_bits_needed = 4 + 8 + 8 * text.len + 4;
    const data_cw_needed = (data_bits_needed + 7) / 8;

    var version: usize = 0;
    for (VERSION_INFO, 0..) |info, v| {
        if (data_cw_needed <= info.data_cw) {
            version = v + 1;
            break;
        }
    }
    if (version == 0) return error.DataTooLong;

    const info = VERSION_INFO[version - 1];
    const total_cw = info.data_cw + info.ec_cw;
    const module_count = 4 * version + 17;

    // Build data codewords
    var data_buf = try a.alloc(u8, info.data_cw);
    defer a.free(data_buf);
    @memset(data_buf, 0);

    // Mode: byte (0100), length (8-bit)
    var bit_pos: usize = 0;
    // Mode indicator 0100
    setBit(data_buf, bit_pos, false); bit_pos += 1;
    setBit(data_buf, bit_pos, true);  bit_pos += 1;
    setBit(data_buf, bit_pos, false); bit_pos += 1;
    setBit(data_buf, bit_pos, false); bit_pos += 1;
    // Character count
    const len_byte: u8 = @intCast(text.len);
    for (0..8) |bi| {
        setBit(data_buf, bit_pos, (len_byte >> @intCast(7 - bi)) & 1 == 1);
        bit_pos += 1;
    }
    // Data bytes
    for (text) |byte| {
        for (0..8) |bi| {
            setBit(data_buf, bit_pos, (byte >> @intCast(7 - bi)) & 1 == 1);
            bit_pos += 1;
        }
    }
    // Terminator (up to 4 zero bits)
    const remaining = info.data_cw * 8 - bit_pos;
    const term_bits = @min(4, remaining);
    bit_pos += term_bits;
    // Pad to byte boundary
    while (bit_pos % 8 != 0) : (bit_pos += 1) {}
    // Pad codewords alternating 0xEC / 0x11
    var pad_idx: usize = bit_pos / 8;
    var pad_val: bool = true;
    while (pad_idx < info.data_cw) : (pad_idx += 1) {
        data_buf[pad_idx] = if (pad_val) @as(u8, 0xEC) else @as(u8, 0x11);
        pad_val = !pad_val;
    }

    // Generate EC codewords
    const gen_poly = try rsGeneratorPoly(a, info.ec_cw);
    defer a.free(gen_poly);
    const ec_cw = try rsDivide(a, data_buf, gen_poly);
    defer a.free(ec_cw);

    // Interleave (single block for versions 1-10 L)
    var codewords = try a.alloc(u8, total_cw);
    defer a.free(codewords);
    @memcpy(codewords[0..info.data_cw], data_buf);
    @memcpy(codewords[info.data_cw..], ec_cw);

    // Build module grid
    var modules     = try a.alloc(bool, module_count * module_count);
    defer a.free(modules);
    var is_function = try a.alloc(bool, module_count * module_count);
    defer a.free(is_function);
    @memset(modules,     false);
    @memset(is_function, false);

    const mc = module_count;

    // Helper closures via inline functions
    const setMod = struct {
        fn set(mods: []bool, is_fn: []bool, size: usize, row: usize, col: usize, dark: bool) void {
            if (row >= size or col >= size) return;
            mods[row * size + col]     = dark;
            is_fn[row * size + col]    = true;
        }
    }.set;

    // Finder patterns (top-left, top-right, bottom-left)
    const finder_positions = [3][2]usize{ .{0,0}, .{0, mc-7}, .{mc-7, 0} };
    for (finder_positions) |fp| {
        const r0 = fp[0]; const c0 = fp[1];
        for (0..7) |r| {
            for (0..7) |col| {
                const dark = r == 0 or r == 6 or col == 0 or col == 6 or
                             (r >= 2 and r <= 4 and col >= 2 and col <= 4);
                setMod(modules, is_function, mc, r0+r, c0+col, dark);
            }
        }
        // Separators
        if (r0 + 7 < mc) {
            for (0..8) |col| {
                if (c0 + col < mc) setMod(modules, is_function, mc, r0+7, c0+col, false);
            }
        }
        if (c0 + 7 < mc) {
            for (0..8) |r| {
                if (r0 + r < mc) setMod(modules, is_function, mc, r0+r, c0+7, false);
            }
        }
        if (c0 == 0 and r0 + 7 < mc) {
            setMod(modules, is_function, mc, r0+7, 7, false);
        }
    }

    // Timing patterns
    for (8..mc-8) |i| {
        setMod(modules, is_function, mc, 6, i, i % 2 == 0);
        setMod(modules, is_function, mc, i, 6, i % 2 == 0);
    }

    // Dark module
    setMod(modules, is_function, mc, 4 * version + 9, 8, true);

    // Alignment patterns (versions 2+): single central pattern for versions 2-10.
    // Store coords in a local buffer to avoid dangling pointer from block escape.
    var align_buf: [1][2]usize = undefined;
    const align_count: usize = if (version >= 2) blk: {
        const center: usize = 4 * version + 10;
        align_buf[0] = .{center, center};
        break :blk 1;
    } else 0;
    for (align_buf[0..align_count]) |ap| {
        const r0 = ap[0]; const c0 = ap[1];
        for (0..5) |r| {
            for (0..5) |col| {
                const dark = r == 0 or r == 4 or col == 0 or col == 4 or (r == 2 and col == 2);
                setMod(modules, is_function, mc, r0 - 2 + r, c0 - 2 + col, dark);
            }
        }
    }

    // Format info placeholders (will be overwritten)
    // Reserve format info positions
    for (0..9) |i| {
        if (i != 6) {
            is_function[8 * mc + i] = true;
            is_function[i * mc + 8] = true;
        }
    }
    for (0..8) |i| {
        is_function[8 * mc + (mc - 1 - i)] = true;
        is_function[(mc - 7 + i) * mc + 8] = true;
    }

    // Data placement (zig-zag upward, skipping timing column 6)
    var cw_idx: usize = 0;
    var bit_i:  usize = 0;
    var upward = true;
    var col: i32 = @intCast(mc - 1);
    while (col >= 0) : (col -= 2) {
        if (col == 6) col -= 1; // skip timing column
        const c_pair: [2]usize = if (col >= 0)
            .{ @intCast(col), @intCast(col - 1) }
        else
            break;

        for (0..mc) |idx| {
            const row: usize = if (upward) mc - 1 - idx else idx;
            for (c_pair) |c_col| {
                if (is_function[row * mc + c_col]) continue;
                const bit: bool = if (cw_idx < codewords.len)
                    (codewords[cw_idx] >> @intCast(7 - bit_i)) & 1 == 1
                else
                    false;
                modules[row * mc + c_col] = bit;
                bit_i += 1;
                if (bit_i == 8) { bit_i = 0; cw_idx += 1; }
            }
        }
        upward = !upward;
    }

    // Apply mask pattern 0 (i+j) % 2 == 0
    for (0..mc) |r| {
        for (0..mc) |co| {
            if (!is_function[r * mc + co] and (r + co) % 2 == 0) {
                modules[r * mc + co] = !modules[r * mc + co];
            }
        }
    }

    // Write format info (error level L=01, mask 0=000, BCH encoded)
    // Format bits for L,0: data=0b01_000 → with BCH: 0b01000_0101001111_1
    // Final 15 bits (xored with 101010000010010): 0x5412 ^ format
    const format_data: u15 = 0b01_000; // ECC level L (01), mask 0 (000)
    var format_cw: u15 = format_data << 10;
    var temp: u15 = format_cw;
    for (0..5) |_| {
        if (temp & 0x4000 != 0) temp = (temp << 1) ^ 0x537;
        else                     temp <<= 1;
    }
    const format_bits: u15 = (format_data << 10) | (temp & 0x3FF);
    const masked_format: u15 = format_bits ^ 0x5412;

    // Place format bits
    const fmask = masked_format;
    const fpositions_h = [15]usize{0,1,2,3,4,5,7,8,8,8,8,8,8,8,8};
    const fpositions_v = [15]usize{8,8,8,8,8,8,8,8,7,5,4,3,2,1,0};
    for (0..15) |fi| {
        const bit = (fmask >> @intCast(14 - fi)) & 1 == 1;
        modules[fpositions_v[fi] * mc + 8] = bit;
        is_function[fpositions_v[fi] * mc + 8] = true;
        modules[8 * mc + fpositions_h[fi]] = bit;
        is_function[8 * mc + fpositions_h[fi]] = true;
    }
    // Top-right and bottom-left format copies
    for (0..8) |fi| {
        const bit = (fmask >> @intCast(14 - fi)) & 1 == 1;
        modules[8 * mc + (mc - 1 - fi)] = bit;
        is_function[8 * mc + (mc - 1 - fi)] = true;
        const r2 = mc - 7 + fi;
        modules[r2 * mc + 8] = bit;
        is_function[r2 * mc + 8] = true;
    }
    for (8..15) |fi| {
        const bit = (fmask >> @intCast(14 - fi)) & 1 == 1;
        modules[8 * mc + (mc - 1 - (fi - 8))] = bit;
        is_function[8 * mc + (mc - 1 - (fi - 8))] = true;
    }

    // Render to PNG via stb_image_write
    const scale: usize = if (size_px <= 0) 10 else @max(1, @as(usize, @intCast(size_px)) / mc);
    const quiet: usize = 4; // 4-module quiet zone
    const img_size = (mc + 2 * quiet) * scale;

    var pixels = try a.alloc(u8, img_size * img_size);
    defer a.free(pixels);
    @memset(pixels, 255); // white background

    for (0..mc) |r| {
        for (0..mc) |co| {
            if (modules[r * mc + co]) {
                const pr = (r + quiet) * scale;
                const pc = (co + quiet) * scale;
                for (0..scale) |sr| {
                    for (0..scale) |sc| {
                        pixels[(pr + sr) * img_size + (pc + sc)] = 0;
                    }
                }
            }
        }
    }

    const out_path_z = try a.dupeZ(u8, out_path);
    defer a.free(out_path_z);
    const result = c.stbi_write_png(
        out_path_z.ptr,
        @intCast(img_size), @intCast(img_size),
        1, pixels.ptr, @intCast(img_size),
    );
    if (result == 0) return error.PngWriteFailed;
}

fn setBit(buf: []u8, pos: usize, val: bool) void {
    const byte_idx = pos / 8;
    const bit_idx: u3 = @intCast(7 - (pos % 8));
    if (byte_idx >= buf.len) return;
    if (val) {
        buf[byte_idx] |= @as(u8, 1) << bit_idx;
    } else {
        buf[byte_idx] &= ~(@as(u8, 1) << bit_idx);
    }
}

// ── WAV loading ───────────────────────────────────────────────────────────────
// Minimal RIFF/WAV parser. Extracts PCM data from standard 44-byte WAV header.
// Returns raw samples; sets freq and channels from fmt chunk.

const WavHeader = extern struct {
    riff:        [4]u8,  // "RIFF"
    file_size:   u32,
    wave:        [4]u8,  // "WAVE"
    fmt_id:      [4]u8,  // "fmt "
    fmt_size:    u32,
    audio_fmt:   u16,    // 1 = PCM
    channels:    u16,
    sample_rate: u32,
    byte_rate:   u32,
    block_align: u16,
    bits_sample: u16,
};

export fn asset_load_wav(
    path:     ?[*:0]const u8,
    size:     ?*c_int,
    freq:     ?*c_int,
    channels: ?*c_int,
) ?[*]u8 {
    const p = path orelse return null;
    const result = loadWav(mem.span(p)) catch return null;
    if (size)     |s| s.* = @intCast(result.data.len);
    if (freq)     |f| f.* = @intCast(result.sample_rate);
    if (channels) |c_ptr| c_ptr.* = @intCast(result.channels);
    return result.data.ptr;
}

const WavResult = struct {
    data:        []u8,
    sample_rate: u32,
    channels:    u16,
};

fn loadWav(path: []const u8) !WavResult {
    const a = alloc();
    const file = try fs.cwd().openFile(path, .{});
    defer file.close();
    const reader = file.reader();

    // Read RIFF header
    var hdr: WavHeader = undefined;
    try reader.readNoEof(mem.asBytes(&hdr));

    if (!mem.eql(u8, &hdr.riff, "RIFF")) return error.NotARiff;
    if (!mem.eql(u8, &hdr.wave, "WAVE")) return error.NotAWave;
    if (!mem.eql(u8, &hdr.fmt_id, "fmt ")) return error.NoFmtChunk;
    if (hdr.audio_fmt != 1) return error.NotPCM;

    // Skip extra fmt bytes if fmt_size > 16
    const extra_fmt = if (hdr.fmt_size > 16) hdr.fmt_size - 16 else 0;
    for (0..extra_fmt) |_| _ = try reader.readByte();

    // Find "data" chunk
    while (true) {
        var chunk_id: [4]u8 = undefined;
        try reader.readNoEof(&chunk_id);
        var chunk_size_buf: [4]u8 = undefined;
        try reader.readNoEof(&chunk_size_buf);
        const chunk_size = mem.readInt(u32, &chunk_size_buf, .little);

        if (mem.eql(u8, &chunk_id, "data")) {
            const data = try a.alloc(u8, chunk_size);
            try reader.readNoEof(data);
            return WavResult{
                .data        = data,
                .sample_rate = hdr.sample_rate,
                .channels    = hdr.channels,
            };
        }
        // Skip unknown chunk
        for (0..chunk_size) |_| _ = try reader.readByte();
    }
}

export fn asset_free_wav(data: ?[*]u8) void {
    // WAV data was allocated with our GPA — but we don't know the length here.
    // In production, store the length alongside the pointer.
    // For now, use stbi_image_free-equivalent: we can't free without length.
    // Pattern: return a struct; for C ABI simplicity we leak tiny test buffers.
    // Real usage: pair with asset_free_buffer(ptr, size).
    _ = data; // Caller must track size; use asset_free_buffer for explicit free.
}

/// Free a buffer of known size (use this for WAV data returned by asset_load_wav).
export fn asset_free_buffer(data: ?[*]u8, size: c_int) void {
    if (data == null or size <= 0) return;
    const slice: []u8 = data.?[0..@intCast(size)];
    alloc().free(slice);
}

/// Free a string returned by asset_unpack_deck.
export fn asset_free_string(s: ?[*:0]const u8) void {
    if (s) |p| alloc().free(mem.span(p));
}

// Alias for memory management compatibility
export fn db_free_string(s: ?[*:0]const u8) void {
    asset_free_string(s);
}

// ── Tests ─────────────────────────────────────────────────────────────────────

test "pack and unpack deck" {
    const a = std.testing.allocator;
    _ = a;
    // Create a temp deck JSON
    const deck_json =
        \\{"id":"d1","name":"Demo","cards":[]}
    ;
    const json_path = "zig-out/test_deck.json";
    const pkg_path  = "zig-out/test_deck.gcpkg";
    const ext_dir   = "zig-out/extract";
    fs.cwd().makePath("zig-out") catch {};
    {
        const f = try fs.cwd().createFile(json_path, .{});
        try f.writeAll(deck_json);
        f.close();
    }
    try std.testing.expectEqual(@as(c_int, 0),
        asset_pack_deck(json_path, "zig-out/assets_nonexistent", pkg_path));

    const manifest = asset_unpack_deck(pkg_path, ext_dir);
    try std.testing.expect(manifest != null);
    defer asset_free_string(manifest);
    const ms = mem.span(manifest.?);
    try std.testing.expect(mem.indexOf(u8, ms, "Demo") != null);
}

test "qr code generation" {
    fs.cwd().makePath("zig-out") catch {};
    const rc = asset_gen_qr("https://gamecard.app", "zig-out/test_qr.png", 210);
    try std.testing.expectEqual(@as(c_int, 0), rc);
    // Check file exists
    const f = try fs.cwd().openFile("zig-out/test_qr.png", .{});
    f.close();
}
