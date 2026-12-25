/* Functional GPU round-trip test for a PanVK build: no shaders needed.
 *
 * Creates a 64x64 R8G8B8A8 image, clears it to a known colour on the GPU, copies it back to a
 * host-visible buffer and verifies every pixel. This exercises memory allocation, the command
 * stream, CS submission, synchronisation and the colour write path -- everything vkCreateDevice
 * doing nothing would not prove.
 */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <dlfcn.h>
#include <vulkan/vulkan.h>

typedef PFN_vkVoidFunction (*GIPA)(VkInstance, const char *);
static GIPA gipa;
static const char *res(VkResult r)
{
   switch (r) {
   case VK_SUCCESS: return "VK_SUCCESS";
   case VK_ERROR_OUT_OF_HOST_MEMORY: return "VK_ERROR_OUT_OF_HOST_MEMORY";
   case VK_ERROR_OUT_OF_DEVICE_MEMORY: return "VK_ERROR_OUT_OF_DEVICE_MEMORY";
   case VK_ERROR_INITIALIZATION_FAILED: return "VK_ERROR_INITIALIZATION_FAILED";
   case VK_ERROR_DEVICE_LOST: return "VK_ERROR_DEVICE_LOST";
   default: return "VK_ERROR_<other>";
   }
}
#define GET(type, name) type name = (type)gipa(inst, #name)

int main(int argc, char **argv)
{
   const char *path = argc > 1 ? argv[1] : "/data/local/tmp/panvk/alt/libvulkan_panfrost.so";
   const unsigned W = 64, H = 64;

   void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
   if (!h) { printf("dlopen: %s\n", dlerror()); return 2; }
   gipa = (GIPA)dlsym(h, "vk_icdGetInstanceProcAddr");
   if (!gipa) gipa = (GIPA)dlsym(h, "vkGetInstanceProcAddr");
   if (!gipa) { printf("no entry point\n"); return 2; }

   PFN_vkCreateInstance pCreateInstance = (PFN_vkCreateInstance)gipa(NULL, "vkCreateInstance");
   VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
                             .pApplicationName = "vkclear", .apiVersion = VK_API_VERSION_1_3 };
   VkInstanceCreateInfo ici = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
                                .pApplicationInfo = &app };
   VkInstance inst = VK_NULL_HANDLE;
   VkResult r = pCreateInstance(&ici, NULL, &inst);
   printf("vkCreateInstance -> %s\n", res(r));
   if (r) return 1;

   GET(PFN_vkEnumeratePhysicalDevices, vkEnumeratePhysicalDevices);
   GET(PFN_vkCreateDevice, vkCreateDevice);
   GET(PFN_vkGetDeviceProcAddr, vkGetDeviceProcAddr);

   uint32_t n = 0;
   vkEnumeratePhysicalDevices(inst, &n, NULL);
   if (!n) { printf("no devices\n"); return 1; }
   VkPhysicalDevice pd[4];
   if (n > 4) n = 4;
   vkEnumeratePhysicalDevices(inst, &n, pd);

   float prio = 1.0f;
   VkDeviceQueueCreateInfo qci = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
                                   .queueFamilyIndex = 0, .queueCount = 1, .pQueuePriorities = &prio };
   VkDeviceCreateInfo dci = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
                              .queueCreateInfoCount = 1, .pQueueCreateInfos = &qci };
   VkDevice dev = VK_NULL_HANDLE;
   r = vkCreateDevice(pd[0], &dci, NULL, &dev);
   printf("vkCreateDevice -> %s\n", res(r));
   if (r) return 1;

#define DGET(type, name) type name = (type)gipa(inst, #name); if (!name) { printf("missing %s\n", #name); return 1; }
   DGET(PFN_vkGetDeviceQueue, vkGetDeviceQueue);
   DGET(PFN_vkCreateImage, vkCreateImage);
   DGET(PFN_vkGetImageMemoryRequirements, vkGetImageMemoryRequirements);
   DGET(PFN_vkAllocateMemory, vkAllocateMemory);
   DGET(PFN_vkBindImageMemory, vkBindImageMemory);
   DGET(PFN_vkCreateBuffer, vkCreateBuffer);
   DGET(PFN_vkGetBufferMemoryRequirements, vkGetBufferMemoryRequirements);
   DGET(PFN_vkBindBufferMemory, vkBindBufferMemory);
   DGET(PFN_vkCreateCommandPool, vkCreateCommandPool);
   DGET(PFN_vkAllocateCommandBuffers, vkAllocateCommandBuffers);
   DGET(PFN_vkBeginCommandBuffer, vkBeginCommandBuffer);
   DGET(PFN_vkEndCommandBuffer, vkEndCommandBuffer);
   DGET(PFN_vkCmdPipelineBarrier, vkCmdPipelineBarrier);
   DGET(PFN_vkCmdClearColorImage, vkCmdClearColorImage);
   DGET(PFN_vkCmdCopyImageToBuffer, vkCmdCopyImageToBuffer);
   DGET(PFN_vkQueueSubmit, vkQueueSubmit);
   DGET(PFN_vkQueueWaitIdle, vkQueueWaitIdle);
   DGET(PFN_vkMapMemory, vkMapMemory);
   DGET(PFN_vkCreateFence, vkCreateFence);

   VkQueue q; vkGetDeviceQueue(dev, 0, 0, &q);
   printf("queue -> %p\n", (void *)q);

   VkImage img;
   VkImageCreateInfo ici2 = { .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
                              .imageType = VK_IMAGE_TYPE_2D,
                              .format = VK_FORMAT_R8G8B8A8_UNORM,
                              .extent = { W, H, 1 }, .mipLevels = 1, .arrayLayers = 1,
                              .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
                              .usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
                              .sharingMode = VK_SHARING_MODE_EXCLUSIVE,
                              .initialLayout = VK_IMAGE_LAYOUT_UNDEFINED };
   r = vkCreateImage(dev, &ici2, NULL, &img);
   printf("vkCreateImage -> %s\n", res(r));
   if (r) return 1;

   VkMemoryRequirements mr; vkGetImageMemoryRequirements(dev, img, &mr);
   VkPhysicalDeviceMemoryProperties mp;
   { GET(PFN_vkGetPhysicalDeviceMemoryProperties, vkGetPhysicalDeviceMemoryProperties);
     vkGetPhysicalDeviceMemoryProperties(pd[0], &mp); }
   uint32_t idx = 0;
   for (uint32_t i = 0; i < mp.memoryTypeCount; i++) {
      if ((mr.memoryTypeBits & (1u << i)) &&
          (mp.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)) { idx = i; break; }
      if (mr.memoryTypeBits & (1u << i)) idx = i;
   }
   VkMemoryAllocateInfo mai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                                .allocationSize = mr.size, .memoryTypeIndex = idx };
   VkDeviceMemory imgmem;
   r = vkAllocateMemory(dev, &mai, NULL, &imgmem);
   printf("vkAllocateMemory(image %llu B, type %u) -> %s\n", (unsigned long long)mr.size, idx, res(r));
   if (r) return 1;
   vkBindImageMemory(dev, img, imgmem, 0);

   VkBuffer buf;
   VkBufferCreateInfo bci = { .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
                              .size = (VkDeviceSize)W * H * 4,
                              .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                              .sharingMode = VK_SHARING_MODE_EXCLUSIVE };
   r = vkCreateBuffer(dev, &bci, NULL, &buf);
   printf("vkCreateBuffer -> %s\n", res(r));
   if (r) return 1;
   VkMemoryRequirements bm; vkGetBufferMemoryRequirements(dev, buf, &bm);
   uint32_t bidx = 0;
   for (uint32_t i = 0; i < mp.memoryTypeCount; i++)
      if ((bm.memoryTypeBits & (1u << i)) &&
          (mp.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT)) { bidx = i; break; }
   VkMemoryAllocateInfo bmai = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO,
                                 .allocationSize = bm.size, .memoryTypeIndex = bidx };
   VkDeviceMemory bufm;
   r = vkAllocateMemory(dev, &bmai, NULL, &bufm);
   printf("vkAllocateMemory(buffer, host visible type %u) -> %s\n", bidx, res(r));
   if (r) return 1;
   vkBindBufferMemory(dev, buf, bufm, 0);

   VkCommandPool cp;
   VkCommandPoolCreateInfo cpci = { .sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO,
                                    .queueFamilyIndex = 0 };
   vkCreateCommandPool(dev, &cpci, NULL, &cp);
   VkCommandBuffer cb;
   VkCommandBufferAllocateInfo cbai = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
                                        .commandPool = cp, .level = VK_COMMAND_BUFFER_LEVEL_PRIMARY,
                                        .commandBufferCount = 1 };
   vkAllocateCommandBuffers(dev, &cbai, &cb);

   VkCommandBufferBeginInfo cbbi = { .sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO };
   vkBeginCommandBuffer(cb, &cbbi);

   VkImageMemoryBarrier b1 = { .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                               .srcAccessMask = 0, .dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
                               .oldLayout = VK_IMAGE_LAYOUT_UNDEFINED,
                               .newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                               .image = img,
                               .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 } };
   vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                        0, 0, NULL, 0, NULL, 1, &b1);

   VkClearColorValue col = { .float32 = { 0.25f, 0.5f, 0.75f, 1.0f } };
   VkImageSubresourceRange range = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 };
   vkCmdClearColorImage(cb, img, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &col, 1, &range);

   VkImageMemoryBarrier b2 = { .sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
                               .srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT,
                               .dstAccessMask = VK_ACCESS_TRANSFER_READ_BIT,
                               .oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                               .newLayout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                               .image = img,
                               .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 } };
   vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                        0, 0, NULL, 0, NULL, 1, &b2);

   VkBufferImageCopy region = { .bufferOffset = 0, .bufferRowLength = 0, .bufferImageHeight = 0,
                                .imageSubresource = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1 },
                                .imageOffset = { 0, 0, 0 }, .imageExtent = { W, H, 1 } };
   vkCmdCopyImageToBuffer(cb, img, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, buf, 1, &region);

   r = vkEndCommandBuffer(cb);
   printf("vkEndCommandBuffer -> %s\n", res(r));

   VkFenceCreateInfo fci = { .sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO };
   VkFence fence; vkCreateFence(dev, &fci, NULL, &fence);
   VkSubmitInfo si = { .sType = VK_STRUCTURE_TYPE_SUBMIT_INFO,
                       .commandBufferCount = 1, .pCommandBuffers = &cb };
   r = vkQueueSubmit(q, 1, &si, fence);
   printf("vkQueueSubmit -> %s\n", res(r));
   if (r) return 1;

   GET(PFN_vkWaitForFences, vkWaitForFences);
   r = vkWaitForFences(dev, 1, &fence, VK_TRUE, 10ull * 1000 * 1000 * 1000);
   printf("vkWaitForFences -> %s\n", res(r));
   if (r) return 1;

   void *mapped = NULL;
   r = vkMapMemory(dev, bufm, 0, VK_WHOLE_SIZE, 0, &mapped);
   printf("vkMapMemory -> %s\n", res(r));
   if (r) return 1;

   const unsigned char *px = mapped;
   unsigned bad = 0;
   for (unsigned i = 0; i < W * H; i++) {
      if (px[i * 4 + 0] != 64 || px[i * 4 + 1] != 128 || px[i * 4 + 2] != 191 || px[i * 4 + 3] != 255)
         bad++;
   }
   printf("\nfirst pixel readback: R=%u G=%u B=%u A=%u  (expected 64,128,191,255)\n",
          px[0], px[1], px[2], px[3]);
   printf("pixels matching the cleared colour: %u / %u\n", W * H - bad, W * H);
   printf("\n%s\n", bad == 0 ? "RESULT: GPU round-trip OK -- the driver renders." : "RESULT: readback mismatch");
   return bad == 0 ? 0 : 3;
}
