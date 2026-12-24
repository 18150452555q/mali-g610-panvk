/* vkbench - measure what actually matters for "it stutters":
 *   fill   : GPU fill rate (clear a big colour image, no shaders needed)
 *   copy   : buffer-to-buffer bandwidth through the GPU
 *   submit : per-submission CPU cost (how much a frame costs in driver overhead)
 *
 * usage: vkbench <driver.so> [fill|copy|submit|all] [iterations]
 *
 * Times are taken around vkWaitForFences, so they include real GPU execution.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <dlfcn.h>
#include <vulkan/vulkan.h>

typedef PFN_vkVoidFunction (*GIPA)(VkInstance, const char *);
static GIPA gipa;

#define GET(type, name) type name = (type)gipa(inst, #name); if (!name) { printf("missing %s\n", #name); return 1; }

static double now_ms(void)
{
   struct timespec ts;
   clock_gettime(CLOCK_MONOTONIC, &ts);
   return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static const char *res(VkResult r)
{
   switch (r) {
   case VK_SUCCESS: return "VK_SUCCESS";
   case VK_ERROR_OUT_OF_DEVICE_MEMORY: return "VK_ERROR_OUT_OF_DEVICE_MEMORY";
   case VK_ERROR_DEVICE_LOST: return "VK_ERROR_DEVICE_LOST";
   case VK_TIMEOUT: return "VK_TIMEOUT";
   default: return "VK_ERROR_<other>";
   }
}

static VkInstance inst;
static VkDevice dev;
static VkPhysicalDeviceMemoryProperties mp;
static VkQueue q;

static uint32_t mem_type(uint32_t bits, VkMemoryPropertyFlags want)
{
   for (uint32_t i = 0; i < mp.memoryTypeCount; i++)
      if ((bits & (1u << i)) && (mp.memoryTypes[i].propertyFlags & want) == want)
         return i;
   for (uint32_t i = 0; i < mp.memoryTypeCount; i++)
      if (bits & (1u << i)) return i;
   return 0;
}

int main(int argc, char **argv)
{
   const char *drv = argc > 1 ? argv[1] : "/data/local/tmp/panvk/alt/libvulkan_panfrost.so";
   const char *mode = argc > 2 ? argv[2] : "all";
   int iters = argc > 3 ? atoi(argv[3]) : 0;

   void *h = dlopen(drv, RTLD_NOW | RTLD_LOCAL);
   if (!h) { printf("dlopen: %s\n", dlerror()); return 2; }
   gipa = (GIPA)dlsym(h, "vk_icdGetInstanceProcAddr");
   if (!gipa) gipa = (GIPA)dlsym(h, "vkGetInstanceProcAddr");

   PFN_vkCreateInstance pCreateInstance = (PFN_vkCreateInstance)gipa(NULL, "vkCreateInstance");
   VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
                             .pApplicationName = "vkbench", .apiVersion = VK_API_VERSION_1_3 };
   VkInstanceCreateInfo ici = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app };
   if (pCreateInstance(&ici, NULL, &inst)) { printf("no instance\n"); return 1; }

   GET(PFN_vkEnumeratePhysicalDevices, vkEnumeratePhysicalDevices);
   GET(PFN_vkGetPhysicalDeviceMemoryProperties, vkGetPhysicalDeviceMemoryProperties);
   GET(PFN_vkGetPhysicalDeviceProperties, vkGetPhysicalDeviceProperties);
   GET(PFN_vkCreateDevice, vkCreateDevice);

   uint32_t n = 0;
   vkEnumeratePhysicalDevices(inst, &n, NULL);
   if (!n) { printf("no device\n"); return 1; }
   VkPhysicalDevice pd[4];
   if (n > 4) n = 4;
   vkEnumeratePhysicalDevices(inst, &n, pd);

   VkPhysicalDeviceProperties pp;
   vkGetPhysicalDeviceProperties(pd[0], &pp);
   printf("### %s | %s | %u.%u.%u\n", pp.deviceName, "PanVK", VK_API_VERSION_MAJOR(pp.apiVersion),
          VK_API_VERSION_MINOR(pp.apiVersion), VK_API_VERSION_PATCH(pp.apiVersion));

   float prio = 1.0f;
   VkDeviceQueueCreateInfo qci = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
                                   .queueCount = 1, .pQueuePriorities = &prio };
   VkDeviceCreateInfo dci = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
                              .queueCreateInfoCount = 1, .pQueueCreateInfos = &qci };
   if (vkCreateDevice(pd[0], &dci, NULL, &dev)) { printf("vkCreateDevice failed\n"); return 1; }
   vkGetPhysicalDeviceMemoryProperties(pd[0], &mp);

   GET(PFN_vkGetDeviceQueue, vkGetDeviceQueue);
   GET(PFN_vkCreateImage, vkCreateImage);
   GET(PFN_vkGetImageMemoryRequirements, vkGetImageMemoryRequirements);
   GET(PFN_vkAllocateMemory, vkAllocateMemory);
   GET(PFN_vkBindImageMemory, vkBindImageMemory);
   GET(PFN_vkCreateBuffer, vkCreateBuffer);
   GET(PFN_vkGetBufferMemoryRequirements, vkGetBufferMemoryRequirements);
   GET(PFN_vkBindBufferMemory, vkBindBufferMemory);
   GET(PFN_vkCreateCommandPool, vkCreateCommandPool);
   GET(PFN_vkAllocateCommandBuffers, vkAllocateCommandBuffers);
   GET(PFN_vkResetCommandBuffer, vkResetCommandBuffer);
   GET(PFN_vkBeginCommandBuffer, vkBeginCommandBuffer);
   GET(PFN_vkEndCommandBuffer, vkEndCommandBuffer);
   GET(PFN_vkCmdPipelineBarrier, vkCmdPipelineBarrier);
   GET(PFN_vkCmdClearColorImage, vkCmdClearColorImage);
   GET(PFN_vkCmdCopyBuffer, vkCmdCopyBuffer);
   GET(PFN_vkCmdFillBuffer, vkCmdFillBuffer);
   GET(PFN_vkQueueSubmit, vkQueueSubmit);
   GET(PFN_vkCreateFence, vkCreateFence);
   GET(PFN_vkResetFences, vkResetFences);
   GET(PFN_vkWaitForFences, vkWaitForFences);
   GET(PFN_vkDeviceWaitIdle, vkDeviceWaitIdle);
   vkGetDeviceQueue(dev, 0, 0, &q);

   VkCommandPool cp;
   VkCommandPoolCreateInfo cpci = { .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
                                    .flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT };
   vkCreateCommandPool(dev, &cpci, NULL, &cp);
   VkCommandBuffer cb;
   VkCommandBufferAllocateInfo cbai = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
                                        .commandPool = cp, .commandBufferCount = 1 };
   vkAllocateCommandBuffers(dev, &cbai, &cb);
   VkFence fence;
   VkFenceCreateInfo fci = { .sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
   vkCreateFence(dev, &fci, NULL, &fence);

   int do_fill = !strcmp(mode, "all") || !strcmp(mode, "fill");
   int do_copy = !strcmp(mode, "all") || !strcmp(mode, "copy");
   int do_submit = !strcmp(mode, "all") || !strcmp(mode, "submit");

   /* ---------------- fill rate ---------------- */
   if (do_fill) {
      const uint32_t W = 2048, H = 2048;
      VkImage img;
      VkImageCreateInfo ici2 = { .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
                                 .imageType = VK_IMAGE_TYPE_2D, .format = VK_FORMAT_R8G8B8A8_UNORM,
                                 .extent = { W, H, 1 }, .mipLevels = 1, .arrayLayers = 1,
                                 .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
                                 .usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT,
                                 .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED };
      vkCreateImage(dev, &ici2, NULL, &img);
      VkMemoryRequirements mr; vkGetImageMemoryRequirements(dev, img, &mr);
      VkMemoryAllocateInfo mai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                                   .allocationSize = mr.size, .memoryTypeIndex = mem_type(mr.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT) };
      VkDeviceMemory im; vkAllocateMemory(dev, &mai, NULL, &im);
      vkBindImageMemory(dev, img, im, 0);

      VkCommandBufferBeginInfo bi = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
      VkImageMemoryBarrier b = { .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                                 .srcAccessMask = 0, .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
                                 .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED,
                                 .newLayout = VK_IMAGE_LAYOUT_GENERAL, .image = img,
                                 .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 } };
      vkBeginCommandBuffer(cb, &bi);
      vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                           0, 0, NULL, 0, NULL, 1, &b);
      vkEndCommandBuffer(cb);
      VkSubmitInfo si = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cb };
      vkQueueSubmit(q, 1, &si, fence);
      vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX);
      vkResetFences(dev, 1, &fence);

      /* batch: K clears per command buffer */
      int K = 32;
      int rounds = iters ? iters : 20;
      VkClearColorValue col = { .float32 = { 0.1f, 0.2f, 0.3f, 1.0f } };
      VkImageSubresourceRange range = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };

      vkResetCommandBuffer(cb, 0);
      vkBeginCommandBuffer(cb, &bi);
      for (int i = 0; i < K; i++)
         vkCmdClearColorImage(cb, img, VK_IMAGE_LAYOUT_GENERAL, &col, 1, &range);
      vkEndCommandBuffer(cb);
      vkQueueSubmit(q, 1, &si, fence);
      vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX);   /* warm-up */
      vkResetFences(dev, 1, &fence);

      double t0 = now_ms();
      for (int r = 0; r < rounds; r++) {
         vkResetCommandBuffer(cb, 0);
         vkBeginCommandBuffer(cb, &bi);
         for (int i = 0; i < K; i++)
            vkCmdClearColorImage(cb, img, VK_IMAGE_LAYOUT_GENERAL, &col, 1, &range);
         vkEndCommandBuffer(cb);
         vkQueueSubmit(q, 1, &si, fence);
         if (vkWaitForFences(dev, 1, &fence, VK_TRUE, 30ull * 1000 * 1000 * 1000)) {
            printf("fill: fence timeout\n"); break;
         }
         vkResetFences(dev, 1, &fence);
      }
      double ms = now_ms() - t0;
      double px = (double)W * H * K * rounds;
      printf("fill   : %u x %u, %d clears x %d rounds in %.1f ms\n", W, H, K, rounds, ms);
      printf("fill   : %.1f Mpix/s   %.2f Gpix/s   (%u clears total)\n",
             px / ms / 1e3, px / ms / 1e6, K * rounds);
   }

   /* ---------------- copy bandwidth ---------------- */
   if (do_copy) {
      const VkDeviceSize SZ = 64ull << 20;   /* 64 MiB, twice */
      VkBuffer b0, b1;
      VkBufferCreateInfo bci = { .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = SZ,
                                 .usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT };
      vkCreateBuffer(dev, &bci, NULL, &b0);
      vkCreateBuffer(dev, &bci, NULL, &b1);
      VkMemoryRequirements r0, r1;
      vkGetBufferMemoryRequirements(dev, b0, &r0);
      vkGetBufferMemoryRequirements(dev, b1, &r1);
      uint32_t mt = mem_type(r0.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT);
      VkMemoryAllocateInfo mai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = r0.size, .memoryTypeIndex = mt };
      VkDeviceMemory m0, m1;
      vkAllocateMemory(dev, &mai, NULL, &m0);
      mai.allocationSize = r1.size;
      vkAllocateMemory(dev, &mai, NULL, &m1);
      vkBindBufferMemory(dev, b0, m0, 0);
      vkBindBufferMemory(dev, b1, m1, 0);

      VkCommandBufferBeginInfo bi = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
      VkBufferCopy cp = { 0, 0, SZ };
      int K = 8;
      int rounds = iters ? iters : 10;

      vkResetCommandBuffer(cb, 0);
      vkBeginCommandBuffer(cb, &bi);
      for (int i = 0; i < K; i++) vkCmdCopyBuffer(cb, b0, b1, 1, &cp);
      vkEndCommandBuffer(cb);
      VkSubmitInfo si = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cb };
      vkQueueSubmit(q, 1, &si, fence);
      vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX);
      vkResetFences(dev, 1, &fence);

      double t0 = now_ms();
      for (int r = 0; r < rounds; r++) {
         vkResetCommandBuffer(cb, 0);
         vkBeginCommandBuffer(cb, &bi);
         for (int i = 0; i < K; i++) vkCmdCopyBuffer(cb, b0, b1, 1, &cp);
         vkEndCommandBuffer(cb);
         vkQueueSubmit(q, 1, &si, fence);
         if (vkWaitForFences(dev, 1, &fence, VK_TRUE, 30ull * 1000 * 1000 * 1000)) { printf("copy: timeout\n"); break; }
         vkResetFences(dev, 1, &fence);
      }
      double ms = now_ms() - t0;
      double bytes = (double)SZ * K * rounds;    /* read + write => x2 */
      printf("copy   : %.0f MiB x %d x %d in %.1f ms\n", (double)SZ / 1048576.0, K, rounds, ms);
      printf("copy   : %.2f GB/s (read+write: %.2f GB/s)\n", bytes / ms / 1e6, bytes * 2 / ms / 1e6);
   }

   /* ---------------- submission cost ---------------- */
   if (do_submit) {
      int rounds = iters ? iters : 200;
      VkCommandBufferBeginInfo bi = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
      VkSubmitInfo si = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &cb };

      vkResetCommandBuffer(cb, 0);
      vkBeginCommandBuffer(cb, &bi);
      vkEndCommandBuffer(cb);
      vkQueueSubmit(q, 1, &si, fence);
      vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX);
      vkResetFences(dev, 1, &fence);

      double t0 = now_ms();
      for (int r = 0; r < rounds; r++) {
         vkResetCommandBuffer(cb, 0);
         vkBeginCommandBuffer(cb, &bi);
         vkEndCommandBuffer(cb);
         vkQueueSubmit(q, 1, &si, fence);
         vkWaitForFences(dev, 1, &fence, VK_TRUE, UINT64_MAX);
         vkResetFences(dev, 1, &fence);
      }
      double ms = now_ms() - t0;
      printf("submit : %d empty frame submits + waits in %.1f ms -> %.3f ms/frame (%.0f fps ceiling)\n",
             rounds, ms, ms / rounds, 1000.0 / (ms / rounds));
   }

   vkDeviceWaitIdle(dev);
   printf("### done\n");
   return 0;
}
