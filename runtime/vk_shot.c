// Shots of presented frames for scripted runs: GALAXY_SHOT_FRAMES lists presented frames ("120,600,1800") and
// GALAXY_SHOT_DIR the folder they are written to (default the working directory), each as shot-<frame>.png. The
// picture is the game's own swapchain image, cropped to the layer crop the Switch display would show, so a shot is
// what the player sees without the window (a headless run has no window swapchain to copy from). Off unless the
// list is set: a frame not in it costs one compare.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

#include "cfg.h"
#include "gfx.h"
#include "host.h"
#include "platform/platform.h"

#define SHOT_MAX_FRAMES 16            // a test plan, not a recording
#define SHOT_EXTENT_MAX (16384u * 16384u * 4u)

static struct {
    uint32_t frames[SHOT_MAX_FRAMES];
    int n;                            // -1 until the list is read
    VkBuffer buf;                     // staging buffer, kept between shots
    VkDeviceMemory mem;
    VkExtent2D extent;
    int busy;                         // a copy was recorded and its picture is not written yet
} S = {.n = -1};

static void parse_frames(void) {
    S.n = 0;
    const char *list = cfg_get("GALAXY_SHOT_FRAMES");
    if (!list) return;
    for (const char *p = list; *p && S.n < SHOT_MAX_FRAMES;) {
        if (*p == ' ') { p++; continue; }
        char *end = NULL;
        unsigned long v = strtoul(p, &end, 10);
        if (end == p) break;                       // junk: the list ends there, as parse errors fail closed
        if (v) S.frames[S.n++] = (uint32_t)v;
        if (!*end) break;
        if (*end != ',') break;
        p = end + 1;
    }
    rt_log("vk shot: %d frame(s) requested", S.n);
}

int vk_shot_wanted(uint64_t frame) {
    if (S.n < 0) parse_frames();
    for (int i = 0; i < S.n; i++)
        if (S.frames[i] == frame) return 1;
    return 0;
}

void vk_shot_release(VkDevice dev) {
    if (S.buf) vkDestroyBuffer(dev, S.buf, NULL);
    if (S.mem) vkFreeMemory(dev, S.mem, NULL);
    S.buf = VK_NULL_HANDLE, S.mem = VK_NULL_HANDLE;
    S.extent.width = S.extent.height = 0;
}

static int ensure_buffer(VkDevice dev, VkPhysicalDevice pd, VkExtent2D extent) {
    if (S.buf && S.extent.width == extent.width && S.extent.height == extent.height) return 1;
    VkDeviceSize need = (VkDeviceSize)extent.width * extent.height * 4;
    if (!need || need > SHOT_EXTENT_MAX) return 0;
    vk_shot_release(dev);
    VkBufferCreateInfo ci = {.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = need,
                             .usage = VK_BUFFER_USAGE_TRANSFER_DST_BIT, .sharingMode = VK_SHARING_MODE_EXCLUSIVE};
    if (vkCreateBuffer(dev, &ci, NULL, &S.buf) != VK_SUCCESS) return 0;
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(dev, S.buf, &req);
    VkPhysicalDeviceMemoryProperties props;
    vkGetPhysicalDeviceMemoryProperties(pd, &props);
    uint32_t type = UINT32_MAX;
    for (uint32_t i = 0; i < props.memoryTypeCount && type == UINT32_MAX; i++)
        if ((req.memoryTypeBits >> i & 1) && (props.memoryTypes[i].propertyFlags & (VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                                                                    VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)) ==
                                                   (VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT |
                                                    VK_MEMORY_PROPERTY_HOST_COHERENT_BIT))
            type = i;
    if (type == UINT32_MAX) { vk_shot_release(dev); return 0; }
    VkMemoryAllocateInfo ai = {.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = req.size,
                               .memoryTypeIndex = type};
    if (vkAllocateMemory(dev, &ai, NULL, &S.mem) != VK_SUCCESS) { vk_shot_release(dev); return 0; }
    vkBindBufferMemory(dev, S.buf, S.mem, 0);
    S.extent = extent;
    return 1;
}

static void shot_barrier(VkCommandBuffer cb, VkImage img, VkImageLayout from, VkImageLayout to, VkAccessFlags src_access,
                         VkAccessFlags dst_access, VkPipelineStageFlags src, VkPipelineStageFlags dst) {
    VkImageMemoryBarrier b = {.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER, .srcAccessMask = src_access,
                              .dstAccessMask = dst_access, .oldLayout = from, .newLayout = to,
                              .srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
                              .dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED, .image = img,
                              .subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}};
    vkCmdPipelineBarrier(cb, src, dst, 0, 0, NULL, 0, NULL, 1, &b);
}

// Record the copy of img (in layout from) into the staging buffer and put the image back in that layout, so the
// present path after it is unchanged. 1 when the copy was recorded.
int vk_shot_record(VkCommandBuffer cb, VkImage img, VkImageLayout from, VkDevice dev, VkPhysicalDevice pd,
                   VkExtent2D extent) {
    if (!ensure_buffer(dev, pd, extent)) {
        rt_log("vk shot: no staging buffer for %ux%u; the picture is skipped", extent.width, extent.height);
        return 0;
    }
    shot_barrier(cb, img, from, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                 VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_TRANSFER_WRITE_BIT, VK_ACCESS_TRANSFER_READ_BIT,
                 VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_TRANSFER_BIT);
    VkBufferImageCopy r = {.bufferOffset = 0,
                           .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1},
                           .imageOffset = {0, 0, 0},
                           .imageExtent = {extent.width, extent.height, 1}};
    vkCmdCopyImageToBuffer(cb, img, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, S.buf, 1, &r);
    shot_barrier(cb, img, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, from, VK_ACCESS_TRANSFER_READ_BIT,
                 VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT | VK_ACCESS_TRANSFER_WRITE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                 VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT | VK_PIPELINE_STAGE_TRANSFER_BIT);
    S.busy = 1;
    return 1;
}

// One pixel of the game's swapchain format as RGBA. Unsupported formats give 0 and the shot is skipped with a line.
static int to_rgba(VkFormat format, const uint8_t *src, uint8_t *dst, uint32_t count) {
    switch (format) {
        case VK_FORMAT_R8G8B8A8_UNORM: case VK_FORMAT_R8G8B8A8_SRGB:
            memcpy(dst, src, (size_t)count * 4);
            return 1;
        case VK_FORMAT_B8G8R8A8_UNORM: case VK_FORMAT_B8G8R8A8_SRGB:
            for (uint32_t i = 0; i < count; i++)
                dst[4 * i] = src[4 * i + 2], dst[4 * i + 1] = src[4 * i + 1], dst[4 * i + 2] = src[4 * i], dst[4 * i + 3] = 255;
            return 1;
        case VK_FORMAT_A2B10G10R10_UNORM_PACK32:
            for (uint32_t i = 0; i < count; i++) {
                uint32_t v = (uint32_t)src[4 * i] | (uint32_t)src[4 * i + 1] << 8 | (uint32_t)src[4 * i + 2] << 16 |
                             (uint32_t)src[4 * i + 3] << 24;
                dst[4 * i] = (uint8_t)((v >> 2) & 0xff), dst[4 * i + 1] = (uint8_t)((v >> 12) & 0xff);
                dst[4 * i + 2] = (uint8_t)((v >> 22) & 0xff), dst[4 * i + 3] = 255;
            }
            return 1;
        default:
            return 0;
    }
}

// Wait for the recorded copy, crop it to the layer crop, and write shot-<frame>.png. The queue is idle for the
// frame of the shot only: a few frames a run.
void vk_shot_write(VkDevice dev, VkQueue queue, VkFormat format, VkExtent2D extent, const int crop[4], uint64_t frame) {
    if (!S.busy || !S.buf) return;
    S.busy = 0;
    if (vkQueueWaitIdle(queue) != VK_SUCCESS) {
        rt_log("vk shot: the queue did not idle; shot %llu skipped", (unsigned long long)frame);
        return;
    }
    int x = crop[0], y = crop[1], w = crop[2], h = crop[3];
    if (x < 0 || y < 0 || w <= 0 || h <= 0 || (uint32_t)(x + w) > extent.width || (uint32_t)(y + h) > extent.height) {
        x = 0, y = 0, w = (int)extent.width, h = (int)extent.height;
    }
    void *map = NULL;
    if (vkMapMemory(dev, S.mem, 0, VK_WHOLE_SIZE, 0, &map) != VK_SUCCESS || !map) {
        rt_log("vk shot: cannot map the staging buffer; shot %llu skipped", (unsigned long long)frame);
        return;
    }
    uint8_t *rgba = malloc((size_t)w * h * 4);
    if (!rgba) {
        vkUnmapMemory(dev, S.mem);
        return;
    }
    const uint8_t *src = (const uint8_t *)map;
    for (int row = 0; row < h; row++)
        if (!to_rgba(format, src + ((size_t)(y + row) * extent.width + x) * 4, rgba + (size_t)row * w * 4, (uint32_t)w)) {
            static int told;
            if (!told++) rt_log("vk shot: swapchain format %d is not handled; shots are skipped", (int)format);
            free(rgba);
            vkUnmapMemory(dev, S.mem);
            return;
        }
    vkUnmapMemory(dev, S.mem);
    const char *dir = cfg_get("GALAXY_SHOT_DIR");
    char path[512];
    snprintf(path, sizeof path, "%s/shot-%llu.png", dir && *dir ? dir : ".", (unsigned long long)frame);
    rt_write_png(path, rgba, (uint32_t)w, (uint32_t)h);
    rt_log("vk shot: %s (%dx%d)", path, w, h);
    free(rgba);
}
