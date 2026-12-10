#!/usr/bin/env python3
"""Patch official Linux ARM64 Antigravity CLI (agy) binary for Android GKI kernels.

Applies two required binary rewrites for Android arm64-v8a:
1. TCMalloc VA39 patch: Android 15/16 GKI kernels configure CONFIG_ARM64_VA_BITS=39
   (512 GiB userspace VA), whereas upstream Linux ARM64 agy assumes 48-bit VA and
   aborts in MmapAligned(). Rewrites TCMalloc bitfield extracts/shifts/masks to 39-bit.
2. seccomp faccessat2 -> faccessat: Go's runtime emits syscall 439 (faccessat2,
   0xD28036E0), which Android seccomp kills with SIGSYS. Rewrites to syscall 48
   (faccessat, 0xD2800600).
"""
import pathlib
import shutil
import struct
import sys

WORD_REWRITES = {
    0xD2C20009: 0xD2C00409,
    0xD2C2000A: 0xD2C0040A,
    0xF2C20008: 0xF2DFF408,
    0xF2C20009: 0xF2DFF409,
    0xD2C10009: 0xD2C00209,
    0xD2C1000A: 0xD2C0020A,
    0xF2C38008: 0xF2DFF708,
    0xF2C38009: 0xF2DFF709,
    0x92560A6C: 0x925D0A6C,
    0x92560A6A: 0x925D0A6A,
    0xD2C3000D: 0xD2C0060D,
    0xD2C3000C: 0xD2C0060C,
    0xD2C08008: 0xD2C00108,
}


def patch_agy_arm64(src: pathlib.Path, dst: pathlib.Path) -> dict:
    raw = src.read_bytes()
    if len(raw) < 64 or raw[:4] != b"\x7fELF" or raw[4] != 2 or raw[5] != 1:
        raise SystemExit(f"{src}: expected 64-bit little-endian ELF")
    e_machine = struct.unpack_from("<H", raw, 18)[0]
    if e_machine != 183:
        raise SystemExit(f"{src}: expected AArch64 ELF (183), got {e_machine}")

    data = bytearray(raw)
    n_words = len(data) // 4

    def get(off: int) -> int:
        return struct.unpack_from("<I", data, off)[0]

    def put(off: int, word: int) -> None:
        struct.pack_into("<I", data, off, word)

    ubfx_count = lsl_count = mask_count = mmap_count = rewrite_count = faccessat2_count = 0

    for idx in range(n_words):
        off = idx * 4
        w = get(off)
        if (w & 0x7F800000) == 0x53000000:
            immr, imms = (w >> 16) & 0x3F, (w >> 10) & 0x3F
            if immr == 42 and imms == 44:
                put(off, (w & ~((0x3F << 16) | (0x3F << 10))) | (35 << 16) | (37 << 10))
                ubfx_count += 1
            elif immr == 22 and imms == 21:
                put(off, (w & ~((0x3F << 16) | (0x3F << 10))) | (29 << 16) | (28 << 10))
                lsl_count += 1
        elif w == 0xF2E00029:
            put(off, 0xD3596129)
            mmap_count += 1
        elif w in WORD_REWRITES:
            put(off, WORD_REWRITES[w])
            rewrite_count += 1

    for idx in range(n_words - 1):
        off = idx * 4
        if get(off) == 0x92D3800A and get(off + 4) == 0xF2E0000A:
            put(off, 0x9280000A)
            put(off + 4, 0xD35DFD4A)
            mask_count += 1

    for idx in range(n_words - 3):
        off = idx * 4
        if (
            get(off) == 0xAA1F03E5
            and get(off + 4) == 0xAA1F03E6
            and get(off + 8) == 0xD28036E0
            and (get(off + 12) & 0xFC000000) == 0x94000000
        ):
            put(off + 8, 0xD2800600)
            faccessat2_count += 1

    stats = {
        "ubfx": ubfx_count,
        "lsl": lsl_count,
        "mask": mask_count,
        "mmap": mmap_count,
        "word_rewrites": rewrite_count,
        "faccessat2": faccessat2_count,
    }
    if ubfx_count == 0 or lsl_count == 0:
        raise SystemExit(f"VA39 patch matched unexpectedly few instructions: {stats}")

    tmp = dst.with_suffix(dst.suffix + ".tmp")
    tmp.parent.mkdir(parents=True, exist_ok=True)
    tmp.write_bytes(data)
    tmp.chmod(0o755)
    shutil.move(str(tmp), str(dst))
    return stats


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("Usage: patch_agy_android.py <src_arm64_elf> <dst_patched_elf>")
    stats = patch_agy_arm64(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))
    print(
        "patched agy for Android ARM64 (VA39 + faccessat2): "
        + ", ".join(f"{k}={v}" for k, v in stats.items()),
        file=sys.stderr,
    )


if __name__ == "__main__":
    main()
