/* Probe the Mali kbase CSF UAPI on the target device: which size does
 * CS_TILER_HEAP_INIT accept?  Runs the same setup sequence the PanVK kbase
 * backend performs (version check -> set flags -> tracking page -> JIT init ->
 * exec init), then tries the tiler heap init at 24, 16 and 32 bytes.
 *
 * Kernel ioctl dispatch is by the encoded argument size, so a size the kernel
 * does not know returns ENOTTY (-25); a size it knows but dislikes the
 * parameters of returns EINVAL/ENOMEM.  That makes the test decisive.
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

struct vc_s   { uint16_t major, minor; };
struct sf_s   { uint32_t create_flags; };
struct jit_s  { uint64_t va_pages; uint8_t max_allocations, trim_level, group_id, padding[5]; uint64_t phys_pages; };
struct exec_s { uint64_t va_pages; };
struct props_s{ uint64_t buffer; uint32_t size; uint32_t flags; };
struct th_s   { uint32_t chunk_size, initial_chunks, max_chunks; uint16_t target_in_flight; uint8_t group_id, pad; uint64_t buf_desc_va; };

static int do_ioctl(int fd, unsigned long cmd, void *arg, const char *name)
{
   errno = 0;
   int r = ioctl(fd, cmd, arg);
   printf("  %-26s cmd=0x%08lx ret=%2d errno=%2d %-14s\n", name, cmd, r, errno, strerror(errno));
   return r;
}

int main(void)
{
   printf("sizeof(struct th_s) = %zu\n", sizeof(struct th_s));
   int fd = open("/dev/mali0", O_RDWR);
   if (fd < 0) { printf("open /dev/mali0: %s\n", strerror(errno)); return 1; }

   struct vc_s vc = { 1, 21 };
   do_ioctl(fd, CMD(IOWR, 52, sizeof(vc)), &vc, "CSF_VERSION_CHECK {1,21}");
   printf("  -> context reports %u.%u\n", vc.major, vc.minor);

   struct sf_s sf = { 0 };
   do_ioctl(fd, CMD(IOW, 1, sizeof(sf)), &sf, "SET_FLAGS");

   void *tp = mmap(NULL, 4096, PROT_NONE, MAP_SHARED, fd, 3ull << 12);
   printf("  %-26s %p %s\n", "mmap tracking page", tp, tp == MAP_FAILED ? strerror(errno) : "ok");

   static const uint64_t jit_sizes[] = { 1ull << 20, 1ull << 18, 1ull << 16 };
   for (unsigned i = 0; i < 3; i++) {
      struct jit_s jit;
      memset(&jit, 0, sizeof(jit));
      jit.va_pages = jit_sizes[i];
      jit.max_allocations = 255;
      jit.phys_pages = jit_sizes[i];
      char nm[48];
      snprintf(nm, sizeof(nm), "MEM_JIT_INIT %llu pages", (unsigned long long)jit.va_pages);
      if (do_ioctl(fd, CMD(IOW, 14, sizeof(jit)), &jit, nm) == 0)
         break;
   }

   struct exec_s ex = { 1ull << 20 };
   do_ioctl(fd, CMD(IOW, 38, sizeof(ex)), &ex, "MEM_EXEC_INIT");

   struct props_s p;
   memset(&p, 0, sizeof(p));
   if (do_ioctl(fd, CMD(IOWR, 3, sizeof(p)), &p, "GET_GPUPROPS size query") == 0)
      printf("  -> property stream is %u bytes\n", p.size);

   printf("\n-- tiler heap init, by encoded request size --\n");
   static const unsigned sizes[] = { 24, 16, 32, 40, 8 };
   for (unsigned i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
      struct th_s th;
      memset(&th, 0, sizeof(th));
      th.chunk_size = 0x10000;
      th.initial_chunks = 1;
      th.max_chunks = 8;
      th.target_in_flight = 4;
      char nm[48];
      snprintf(nm, sizeof(nm), "TILER_HEAP_INIT %u bytes", sizes[i]);
      int r = do_ioctl(fd, CMD(IOWR, 48, sizes[i]), &th, nm);
      if (r == 0)
         printf("  -> heap_va=0x%llx first_chunk=0x%llx\n",
                (unsigned long long)*(uint64_t *)&th, (unsigned long long)*(uint64_t *)((char *)&th + 8));
      else if (errno == 25)
         printf("     (ENOTTY: kernel does not know a %u-byte request)\n", sizes[i]);
   }

   printf("\n-- queue group create, by encoded request size --\n");
   static const unsigned gsizes[] = { 112, 40, 32 };
   for (unsigned i = 0; i < 3; i++) {
      unsigned char g[128];
      memset(g, 0, sizeof(g));
      char nm[48];
      snprintf(nm, sizeof(nm), "CS_QUEUE_GROUP_CREATE %u", gsizes[i]);
      int r = do_ioctl(fd, CMD(IOWR, gsizes[i] == 32 ? 42 : 58, gsizes[i]), g, nm);
      if (r && errno == 25) printf("     (ENOTTY: size not known here)\n");
   }

   close(fd);
   return 0;
}
