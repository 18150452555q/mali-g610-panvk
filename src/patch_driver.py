"""Apply the r32p1 UAPI-1.5 tiler-heap fix to a prebuilt libvulkan_panfrost.so.

The kbase CSF tiler heap init request in Mesa 27.0.0-devel (git-f43437501d) is the 24-byte
union kbase_ioctl_cs_tiler_heap_init (UAPI 1.6+, with buf_desc_va).  The r32p1 DDK on this
device speaks UAPI 1.5, whose union is 16 bytes, and kbase dispatches ioctls on the size
encoded in the command -- so 0xC0188030 answers ENOTTY while 0xC0108030 works.

In the compiled code the command is the pair
    0x105E894  mov  w1, #0x8030
    0x105E89C  movk w1, #0xc018, lsl #16     ; w1 = 0xC0188030
and the request itself is already fully zeroed beyond the 16-byte prefix
    strh wzr, [sp, #0x16] ; str xzr, [sp, #0x18]
so rewriting only the movk immediate to 0xC010 is exactly the source-level patch: the
16-byte prefix and both output fields (which start at offset 0 in the union) are unchanged.

Verified on the device: the 16-byte request returns a heap VA; 24/32/40/8 are ENOTTY.
"""
import sys, shutil, struct, hashlib

SRC = r"F:\系统\Redmi Note 11T Pro+ GPU\build\apk\libvulkan_panfrost.apk.so"
DST = r"F:\系统\Redmi Note 11T Pro+ GPU\build\patched\libvulkan_panfrost.so"

MOVK_OFF = 0x105A89C          # file offset of `movk w1, #0xc018, lsl #16` (VA 0x105E89C)
OLD = 0x72B80301              # movk w1, #0xc018, lsl #16  (0x72A00000 | 0xC018<<5 | 1)
NEW = 0x72B80201              # movk w1, #0xc010, lsl #16  (0x72A00000 | 0xC010<<5 | 1)

buf = bytearray(open(SRC, "rb").read())
print("input  : %s (%d bytes, sha256 %s)" % (SRC, len(buf), hashlib.sha256(buf).hexdigest()[:16]))
cur = struct.unpack_from("<I", buf, MOVK_OFF)[0]
print("at 0x%X: 0x%08X  (expected 0x%08X)" % (MOVK_OFF, cur, OLD))
if cur != OLD:
    sys.exit("unexpected instruction at the patch site -- refusing to patch")

# sanity: the preceding instruction must be `mov w1, #0x8030`
prev = struct.unpack_from("<I", buf, MOVK_OFF - 8)[0]
if prev != 0x52900601:
    sys.exit("preceding instruction is 0x%08X, not `mov w1, #0x8030` -- refusing" % prev)
print("prev at 0x%X: 0x%08X  = mov w1, #0x8030 (ok)" % (MOVK_OFF - 8, prev))

struct.pack_into("<I", buf, MOVK_OFF, NEW)
shutil.os.makedirs(shutil.os.path.dirname(DST), exist_ok=True)
open(DST, "wb").write(buf)
print("output : %s (%d bytes, sha256 %s)" % (DST, len(buf), hashlib.sha256(buf).hexdigest()[:16]))
print("patched 0x%08X -> 0x%08X" % (OLD, NEW))
