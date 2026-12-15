# vendor/

Place the following single-file header libraries here before building:

| File                   | Source                                             | Purpose                    |
|------------------------|----------------------------------------------------|----------------------------|
| `stb_image.h`          | https://github.com/nothings/stb/blob/master/stb_image.h          | Image decode (PNG/JPG/BMP) |
| `stb_image_write.h`    | https://github.com/nothings/stb/blob/master/stb_image_write.h    | PNG/BMP write              |

These are header-only C libraries. The `#define STB_IMAGE_IMPLEMENTATION` and
`#define STB_IMAGE_WRITE_IMPLEMENTATION` guards are set in `assets.zig` via
`@cDefine`, so each header is compiled exactly once.

## SQLite

On Windows, install via vcpkg:
    vcpkg install sqlite3:x64-windows

Or build from source: https://sqlite.org/download.html

Ensure `sqlite3.h` and `sqlite3.lib` / `libsqlite3.a` are on your include/lib path,
or add them here and update `build.zig` with `addIncludePath`/`addLibraryPath` pointing here.
