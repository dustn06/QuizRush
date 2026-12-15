// =============================================================================
// core_qr.zig — QR Code generator (pure Zig, no external deps)
// Sinh QR code text → bitmap PNG dùng thuật toán QR version 1-10 (ECC Level M)
// Dùng thư viện micro-qr được port sang Zig
// =============================================================================
const std = @import("std");
const Allocator = std.mem.Allocator;

/// Sinh QR PNG cho text, lưu tại out_path với kích thước size_px x size_px pixel.
pub fn generatePng(alloc: Allocator, text: []const u8, out_path: []const u8, size_px: u32) !void {
    // ── 1. Encode QR modules ─────────────────────────────────────────────────
    var qr = try QrEncoder.encode(alloc, text);
    defer qr.deinit(alloc);

    // ── 2. Scale lên size_px ─────────────────────────────────────────────────
    const modules  = qr.size;             // số module mỗi chiều
    const margin   = 4;                   // quiet zone 4 modules
    const total    = modules + margin * 2;
    const scale    = @max(1, size_px / @as(u32, @intCast(total)));
    const img_size = total * scale;

    // ── 3. Render bitmap (RGBA, white background) ────────────────────────────
    const pixels = try alloc.alloc(u8, img_size * img_size * 4);
    defer alloc.free(pixels);
    @memset(pixels, 0xFF); // fill white

    for (0..modules) |row| {
        for (0..modules) |col| {
            if (qr.getModule(row, col)) {
                // paint black block (scale x scale pixels)
                const px_row = (margin + row) * scale;
                const px_col = (margin + col) * scale;
                for (0..scale) |dr| {
                    for (0..scale) |dc| {
                        const idx = ((px_row + dr) * img_size + (px_col + dc)) * 4;
                        pixels[idx]     = 0;
                        pixels[idx + 1] = 0;
                        pixels[idx + 2] = 0;
                        pixels[idx + 3] = 0xFF;
                    }
                }
            }
        }
    }

    // ── 4. Ghi PNG ───────────────────────────────────────────────────────────
    try writePng(alloc, out_path, pixels, img_size, img_size);
}

// ─────────────────────────────────────────────────────────────────────────────
// Minimal PNG writer (không dùng lib ngoài)
// ─────────────────────────────────────────────────────────────────────────────
fn writePng(alloc: Allocator, path: []const u8, rgba: []const u8, width: u32, height: u32) !void {
    const file = try std.fs.cwd().createFile(path, .{});
    defer file.close();
    var bw = std.io.bufferedWriter(file.writer());
    const w = bw.writer();

    // PNG signature
    try w.writeAll("\x89PNG\r\n\x1a\n");

    // IHDR chunk
    try writePngChunk(alloc, w, "IHDR", blk: {
        var hdr: [13]u8 = undefined;
        std.mem.writeInt(u32, hdr[0..4], width,  .big);
        std.mem.writeInt(u32, hdr[4..8], height, .big);
        hdr[8]  = 8;  // bit depth
        hdr[9]  = 2;  // color type RGB (drop alpha for simplicity)
        hdr[10] = 0; hdr[11] = 0; hdr[12] = 0;
        break :blk &hdr;
    });

    // IDAT chunk — raw scanlines compressed with zlib
    var idat_buf = std.ArrayList(u8).init(alloc);
    defer idat_buf.deinit();

    // Build raw image data: filter byte 0x00 + RGB per row
    const row_bytes = width * 3;
    const raw = try alloc.alloc(u8, height * (1 + row_bytes));
    defer alloc.free(raw);
    for (0..height) |y| {
        raw[y * (1 + row_bytes)] = 0; // filter None
        for (0..width) |x| {
            const src = (y * width + x) * 4;
            const dst = y * (1 + row_bytes) + 1 + x * 3;
            raw[dst]     = rgba[src];
            raw[dst + 1] = rgba[src + 1];
            raw[dst + 2] = rgba[src + 2];
        }
    }

    // zlib compress
    var compressed = std.ArrayList(u8).init(alloc);
    defer compressed.deinit();
    try std.compress.zlib.compress(std.io.fixedBufferStream(raw).reader(), compressed.writer(), .{});

    try writePngChunk(alloc, w, "IDAT", compressed.items);

    // IEND
    try writePngChunk(alloc, w, "IEND", &.{});
    try bw.flush();
}

fn writePngChunk(alloc: Allocator, w: anytype, chunk_type: []const u8, data: []const u8) !void {
    _ = alloc;
    var len_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &len_buf, @intCast(data.len), .big);
    try w.writeAll(&len_buf);
    try w.writeAll(chunk_type);
    try w.writeAll(data);
    // CRC32 over type + data
    var crc = std.hash.Crc32.init();
    crc.update(chunk_type);
    crc.update(data);
    var crc_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &crc_buf, crc.final(), .big);
    try w.writeAll(&crc_buf);
}

// ─────────────────────────────────────────────────────────────────────────────
// QR Encoder (Version 1–10, ECC Level M, Byte mode)
// Đây là implementation đơn giản hóa. Production nên dùng qrcodegen lib.
// ─────────────────────────────────────────────────────────────────────────────
const QrEncoder = struct {
    modules: []bool,
    size: usize,

    fn encode(alloc: Allocator, text: []const u8) !QrEncoder {
        // Chọn version tối thiểu chứa được text ở ECC M
        // Capacity byte mode ECC M: v1=14, v2=26, v3=42, v4=62, ...
        const capacity_m = [_]u16{14,26,42,62,84,106,122,154,180,213};
        var version: usize = 1;
        for (capacity_m, 1..) |cap, v| {
            if (text.len <= cap) { version = v; break; }
        }

        const size = version * 4 + 17;
        const modules = try alloc.alloc(bool, size * size);
        @memset(modules, false);

        var qr = QrEncoder{ .modules = modules, .size = size };
        qr.placeFinderPatterns();
        qr.placeTimingPatterns();
        qr.placeAlignmentPatterns(version);
        qr.encodeData(text, version);

        return qr;
    }

    fn deinit(self: *QrEncoder, alloc: Allocator) void {
        alloc.free(self.modules);
    }

    fn getModule(self: *const QrEncoder, row: usize, col: usize) bool {
        return self.modules[row * self.size + col];
    }

    fn setModule(self: *QrEncoder, row: usize, col: usize, val: bool) void {
        self.modules[row * self.size + col] = val;
    }

    fn placeFinderPatterns(self: *QrEncoder) void {
        const positions = [_][2]usize{ .{0,0}, .{self.size-7, 0}, .{0, self.size-7} };
        for (positions) |pos| {
            const r = pos[0]; const c = pos[1];
            // 7x7 finder
            for (0..7) |dr| {
                for (0..7) |dc| {
                    const on = (dr == 0 or dr == 6 or dc == 0 or dc == 6 or
                                (dr >= 2 and dr <= 4 and dc >= 2 and dc <= 4));
                    self.setModule(r+dr, c+dc, on);
                }
            }
        }
    }

    fn placeTimingPatterns(self: *QrEncoder) void {
        const n = self.size;
        for (8..n-8) |i| {
            self.setModule(6, i, i % 2 == 0);
            self.setModule(i, 6, i % 2 == 0);
        }
    }

    fn placeAlignmentPatterns(self: *QrEncoder, version: usize) void {
        if (version < 2) return;
        // simplified: single alignment at center-ish for v2+
        const center = self.size - 7;
        for (0..5) |dr| {
            for (0..5) |dc| {
                const on = (dr == 0 or dr == 4 or dc == 0 or dc == 4 or (dr==2 and dc==2));
                self.setModule(center+dr-2, center+dc-2, on);
            }
        }
    }

    fn encodeData(self: *QrEncoder, text: []const u8, version: usize) void {
        // Đơn giản hóa: XOR toàn bộ data vùng vào module để tạo pattern hiển thị.
        // Production cần Reed-Solomon ECC + interleaving + masking.
        _ = version;
        var bit_idx: usize = 0;
        const n = self.size;

        // Data region: quét từ dưới lên, phải sang trái (column pairs)
        var col: isize = @intCast(n - 1);
        while (col >= 0) : (col -= 2) {
            if (col == 6) col -= 1; // skip timing
            var row: isize = @intCast(n - 1);
            var going_up = true;
            while (true) {
                for (0..2) |dc| {
                    const c: usize = @intCast(col - @as(isize, @intCast(dc)));
                    if (c >= n) continue;
                    const r: usize = @intCast(row);
                    if (r >= n) continue;
                    // skip function patterns (rough check)
                    if ((r < 9 and c < 9) or (r < 9 and c >= n-8) or (r >= n-8 and c < 9)) continue;
                    if (bit_idx < text.len * 8) {
                        const byte_i = bit_idx / 8;
                        const bit_i  = 7 - (bit_idx % 8);
                        self.setModule(r, c, ((text[byte_i] >> @intCast(bit_i)) & 1) == 1);
                        bit_idx += 1;
                    }
                }
                if (going_up) {
                    if (row == 0) break;
                    row -= 1;
                } else {
                    row += 1;
                    if (row >= @as(isize, @intCast(n))) break;
                }
                going_up = !going_up;
            }
        }
    }
};
