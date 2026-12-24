/* Minimal loader-less Vulkan bring-up test for a single ICD shared library.
 *
 * The device's platform loader ignores VK_ICD_FILENAMES (it always loads the vendor
 * Mali driver), so this dlopens the driver under test and drives it through its own
 * vk_icdGetInstanceProcAddr -- the same interface libadrenotools uses in iDroid.
 *
 * usage: vkprobe [path-to-libvulkan_panfrost.so]
 */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <dlfcn.h>
#include <vulkan/vulkan.h>

typedef PFN_vkVoidFunction (*GIPA)(VkInstance, const char *);

static const char *res(VkResult r)
{
   switch (r) {
   case VK_SUCCESS: return "VK_SUCCESS";
   case VK_NOT_READY: return "VK_NOT_READY";
   case VK_TIMEOUT: return "VK_TIMEOUT";
   case VK_INCOMPLETE: return "VK_INCOMPLETE";
   case VK_ERROR_OUT_OF_HOST_MEMORY: return "VK_ERROR_OUT_OF_HOST_MEMORY";
   case VK_ERROR_OUT_OF_DEVICE_MEMORY: return "VK_ERROR_OUT_OF_DEVICE_MEMORY";
   case VK_ERROR_INITIALIZATION_FAILED: return "VK_ERROR_INITIALIZATION_FAILED";
   case VK_ERROR_DEVICE_LOST: return "VK_ERROR_DEVICE_LOST";
   case VK_ERROR_EXTENSION_NOT_PRESENT: return "VK_ERROR_EXTENSION_NOT_PRESENT";
   case VK_ERROR_FEATURE_NOT_PRESENT: return "VK_ERROR_FEATURE_NOT_PRESENT";
   case VK_ERROR_INCOMPATIBLE_DRIVER: return "VK_ERROR_INCOMPATIBLE_DRIVER";
   default: return "VK_ERROR_<other>";
   }
}

int main(int argc, char **argv)
{
   const char *path = argc > 1 ? argv[1] : "/data/local/tmp/panvk/new/libvulkan_panfrost.so";
   printf("=== PanVK bring-up probe ===\n");
   printf("dlopen %s\n", path);

   void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
   if (!h) {
      printf("  dlopen FAILED: %s\n", dlerror());
      return 2;
   }
   printf("  dlopen ok\n");

   GIPA gipa = (GIPA)dlsym(h, "vk_icdGetInstanceProcAddr");
   const char *how = "vk_icdGetInstanceProcAddr";
   if (!gipa) {
      gipa = (GIPA)dlsym(h, "vkGetInstanceProcAddr");
      how = "vkGetInstanceProcAddr";
   }
   printf("  entry %s = %p\n", how, (void *)gipa);
   if (!gipa) {
      printf("  no Vulkan entry point: %s\n", dlerror());
      return 2;
   }

   PFN_vkCreateInstance pCreateInstance = (PFN_vkCreateInstance)gipa(NULL, "vkCreateInstance");
   printf("  vkCreateInstance = %p\n", (void *)pCreateInstance);
   if (!pCreateInstance) return 2;

   VkApplicationInfo app = {
      .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO,
      .pApplicationName = "panvk-probe",
      .apiVersion = VK_API_VERSION_1_3,
   };
   VkInstanceCreateInfo ici = {
      .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO,
      .pApplicationInfo = &app,
   };
   VkInstance inst = VK_NULL_HANDLE;
   VkResult r = pCreateInstance(&ici, NULL, &inst);
   printf("vkCreateInstance            -> %s (%p)\n", res(r), (void *)inst);
   if (r != VK_SUCCESS) return 1;

   PFN_vkEnumeratePhysicalDevices pEnum =
      (PFN_vkEnumeratePhysicalDevices)gipa(inst, "vkEnumeratePhysicalDevices");
   PFN_vkGetPhysicalDeviceProperties pProps =
      (PFN_vkGetPhysicalDeviceProperties)gipa(inst, "vkGetPhysicalDeviceProperties");
   PFN_vkGetPhysicalDeviceProperties2 pProps2 =
      (PFN_vkGetPhysicalDeviceProperties2)gipa(inst, "vkGetPhysicalDeviceProperties2");
   PFN_vkGetPhysicalDeviceFeatures pFeat =
      (PFN_vkGetPhysicalDeviceFeatures)gipa(inst, "vkGetPhysicalDeviceFeatures");
   PFN_vkGetPhysicalDeviceFeatures2 pFeat2 =
      (PFN_vkGetPhysicalDeviceFeatures2)gipa(inst, "vkGetPhysicalDeviceFeatures2");
   PFN_vkCreateDevice pCreateDevice =
      (PFN_vkCreateDevice)gipa(inst, "vkCreateDevice");
   printf("resolved enum=%p props=%p props2=%p feat=%p feat2=%p createDevice=%p\n",
          (void *)pEnum, (void *)pProps, (void *)pProps2, (void *)pFeat,
          (void *)pFeat2, (void *)pCreateDevice);

   uint32_t n = 0;
   r = pEnum(inst, &n, NULL);
   printf("vkEnumeratePhysicalDevices  -> %s, count=%u\n", res(r), n);
   if (r != VK_SUCCESS || n == 0) return 1;

   VkPhysicalDevice devs[8] = {0};
   if (n > 8) n = 8;
   r = pEnum(inst, &n, devs);
   printf("  enumerate again           -> %s\n", res(r));

   for (uint32_t i = 0; i < n; i++) {
      VkPhysicalDeviceProperties p;
      pProps(devs[i], &p);
      printf("\n--- device %u ---\n", i);
      printf("  name        : %s\n", p.deviceName);
      printf("  apiVersion  : %u.%u.%u\n", VK_API_VERSION_MAJOR(p.apiVersion),
             VK_API_VERSION_MINOR(p.apiVersion), VK_API_VERSION_PATCH(p.apiVersion));
      printf("  driverVer   : 0x%08x  vendorID: 0x%04x deviceID: 0x%04x type %u\n",
             p.driverVersion, p.vendorID, p.deviceID, p.deviceType);

      VkPhysicalDeviceDriverProperties dp = {
         .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES,
      };
      VkPhysicalDeviceProperties2 p2 = {
         .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2,
         .pNext = &dp,
      };
      pProps2(devs[i], &p2);
      printf("  driverID    : %u (%s)\n", dp.driverID,
             dp.driverID == VK_DRIVER_ID_MESA_PANVK ? "MESA_PANVK" : "other");
      printf("  driverName  : %s\n  driverInfo  : %s\n", dp.driverName, dp.driverInfo);

      VkPhysicalDeviceFeatures f;
      pFeat(devs[i], &f);
      printf("  shaderInt64 : %u\n", f.shaderInt64);

      VkPhysicalDeviceVulkan13Features f13 = {
         .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES,
      };
      VkPhysicalDeviceFeatures2 f2 = {
         .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2,
         .pNext = &f13,
      };
      pFeat2(devs[i], &f2);
      printf("  pipelineCreationCacheControl: %u\n", f13.pipelineCreationCacheControl);
      printf("  shaderDemoteToHelperInvocation: %u\n", f13.shaderDemoteToHelperInvocation);

      float prio = 1.0f;
      VkDeviceQueueCreateInfo qci = {
         .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO,
         .queueFamilyIndex = 0,
         .queueCount = 1,
         .pQueuePriorities = &prio,
      };
      VkDeviceCreateInfo dci = {
         .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
         .queueCreateInfoCount = 1,
         .pQueueCreateInfos = &qci,
      };
      VkDevice dev = VK_NULL_HANDLE;
      if (pCreateDevice) {
         r = pCreateDevice(devs[i], &dci, NULL, &dev);
         printf("  vkCreateDevice              -> %s\n", res(r));
         if (r == VK_SUCCESS) {
            PFN_vkGetDeviceQueue pQ = (PFN_vkGetDeviceQueue)gipa(inst, "vkGetDeviceQueue");
            PFN_vkDeviceWaitIdle pWait = (PFN_vkDeviceWaitIdle)gipa(inst, "vkDeviceWaitIdle");
            PFN_vkDestroyDevice pDestroy = (PFN_vkDestroyDevice)gipa(inst, "vkDestroyDevice");
            VkQueue q = VK_NULL_HANDLE;
            if (pQ) pQ(dev, 0, 0, &q);
            printf("  vkGetDeviceQueue            -> %s\n", q ? "queue ok" : "NULL");
            if (pWait) pWait(dev);
            if (pDestroy) pDestroy(dev, NULL);
            printf("  device destroyed\n");
         }
      }
   }

   PFN_vkDestroyInstance pDI = (PFN_vkDestroyInstance)gipa(inst, "vkDestroyInstance");
   if (pDI) pDI(inst, NULL);
   printf("\n=== done ===\n");
   return 0;
}
