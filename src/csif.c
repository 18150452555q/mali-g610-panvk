/* Read the CSF global interface from the r32p1 kernel: group count, stream count and the
 * CS_FEATURES word that PanVK turns into cs_reg_count / scoreboard_slot_count.
 *
 * If CS_FEATURES is zero (or the array element layout is not {u32 features, u32 pad}), the
 * synthetic csif_info collapses nr_registers to 1 and cs_builder then emits a MOVE64 to a
 * register index that does not exist -- which the firmware reports as
 * CS_FATAL_EXCEPTION_TYPE_CS_INVALID_INSTRUCTION (0x49).
 */
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <sys/mman.h>

#define T 0x80
#define CMD(style, nr, sz) ((unsigned long)((style) | ((unsigned long)(sz) << 16) | ((unsigned long)T << 8) | (nr)))
#define IOW  0x40000000UL
#define IOWR 0xC0000000UL

struct vc_s  { uint16_t major, minor; };
struct sf_s  { uint32_t create_flags; };
struct jit_s { uint64_t va_pages; uint8_t max_allocations, trim_level, group_id, padding[5]; uint64_t phys_pages; };

struct glb_in  { uint32_t max_group_num, max_total_stream_num; uint64_t groups_ptr, streams_ptr; };
struct glb_out { uint32_t glb_version, features, group_num, prfcnt_size, total_stream_num, instr_features; };
union glb_u { struct glb_in in; struct glb_out out; };

int main(void)
{
   int fd = open("/dev/mali0", O_RDWR);
   if (fd < 0) { printf("open: %s\n", strerror(errno)); return 1; }

   struct vc_s vc = { 1, 21 };
   if (ioctl(fd, CMD(IOWR, 52, sizeof(vc)), &vc)) { printf("version_check: %s\n", strerror(errno)); return 1; }
   printf("UAPI %u.%u\n", vc.major, vc.minor);

   struct sf_s sf = { 0 };
   if (ioctl(fd, CMD(IOW, 1, sizeof(sf)), &sf)) printf("set_flags: %s\n", strerror(errno));

   struct jit_s jit; memset(&jit, 0, sizeof(jit));
   jit.va_pages = 1ull << 20; jit.max_allocations = 255; jit.phys_pages = 1ull << 20;
   if (ioctl(fd, CMD(IOW, 14, sizeof(jit)), &jit)) printf("jit_init: %s\n", strerror(errno));

   uint32_t groups[16 * 4];
   uint32_t streams[128 * 4];
   memset(groups, 0xAA, sizeof(groups));
   memset(streams, 0xAA, sizeof(streams));

   union glb_u req;
   printf("sizeof(union glb_u) = %zu\n", sizeof(req));
   memset(&req, 0, sizeof(req));
   req.in.max_group_num = 16;
   req.in.max_total_stream_num = 128;
   req.in.groups_ptr = (uint64_t)(uintptr_t)groups;
   req.in.streams_ptr = (uint64_t)(uintptr_t)streams;

   if (ioctl(fd, CMD(IOWR, 51, sizeof(req)), &req)) {
      printf("CS_GET_GLB_IFACE failed: %s (errno %d)\n", strerror(errno), errno);
      return 1;
   }

   printf("\nCS_GET_GLB_IFACE:\n");
   printf("  glb_version      = 0x%08x\n", req.out.glb_version);
   printf("  features         = 0x%08x\n", req.out.features);
   printf("  group_num        = %u\n", req.out.group_num);
   printf("  prfcnt_size      = 0x%08x\n", req.out.prfcnt_size);
   printf("  total_stream_num = %u\n", req.out.total_stream_num);
   printf("  instr_features   = 0x%08x\n", req.out.instr_features);

   printf("\n  groups[0..3] raw (4 x u32 each):\n");
   for (int g = 0; g < 4; g++)
      printf("    g%d: %08x %08x %08x %08x\n", g, groups[g * 4 + 0], groups[g * 4 + 1],
             groups[g * 4 + 2], groups[g * 4 + 3]);

   printf("\n  streams[0..3] raw (4 x u32 each):\n");
   for (int s = 0; s < 4; s++)
      printf("    s%d: %08x %08x %08x %08x\n", s, streams[s * 4 + 0], streams[s * 4 + 1],
             streams[s * 4 + 2], streams[s * 4 + 3]);

   /* What PanVK's synthetic csif_info makes of it (kbase_csf_dev_init). */
   uint32_t cs_features = streams[0];
   printf("\n  -> as PanVK decodes it:\n");
   printf("     cs_reg_count          = %u   ((features & 0xff) + 1)\n", (cs_features & 0xff) + 1);
   printf("     scoreboard_slot_count = %u   ((features >> 8) & 0xff)\n", (cs_features >> 8) & 0xff);
   printf("     csg_slot_count        = %u\n", req.out.group_num);
   printf("     cs_slot_count         = %u   (groups[0].stream_num)\n", groups[1]);
   close(fd);
   return 0;
}
