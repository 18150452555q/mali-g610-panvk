# patches/ — 源码补丁与原始构建脚本

## `0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch`

针对 [`JimVulkan/mali-panvk`](https://github.com/JimVulkan/mali-panvk) 的提交
`f43437501d8cd8c0733327adaf87d818d86ce64b`（Mesa `27.0.0-devel`）。三处改动：

1. 新增 `KBASE_IOCTL_CS_TILER_HEAP_INIT_16 = _IOC(_IOC_READ|_IOC_WRITE, 0x80, 48, 16)`。
2. `pan_kmod_kbase_csf_tiler_heap_create()`：先发 24 字节版本；若 `errno == ENOTTY`，
   重新填前 16 字节相同的字段再发 16 字节版本。r32p1 的前 16 输入字节与两个输出字段
   （`gpu_heap_va`、`first_chunk_va`）布局完全一致，同一缓冲区可复用。
3. 把 42/32 回退宏改名 `KBASE_IOCTL_CS_QUEUE_GROUP_CREATE_1_5`（保留 `_1_6` 别名），
   注释的 UAPI 范围改为 `1.5 to 1.8`。

应用：

```sh
git clone https://github.com/JimVulkan/mali-panvk.git
cd mali-panvk
git checkout f43437501d8cd8c0733327adaf87d818d86ce64b
git apply /path/to/0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch
```

> 重要：这个补丁**只解决第一个问题**。打完补丁后 `vkCreateDevice` 会进到子队列初始化，
> 然后被 CSF 1.1.0 固件以 `FATAL_CS_INVALID_INSTRUCTION` 拒绝。
> 详见 [`../docs/01-技术报告.md`](../docs/01-技术报告.md) 第 3 节。

## `pc_build_and_package.sh` / `pc_package_existing.sh`

来自原始交接材料的一键构建/打包脚本（要求 Linux 或 WSL + host LLVM + Android NDK r29+）。
未修改，保留以便在 Linux 机器上重建驱动。

```sh
bash pc_build_and_package.sh /path/to/android-ndk     # -> out/libvulkan_panfrost.so + dist zip
bash pc_package_existing.sh /path/to/lib.so /path/to/NOTICE.txt
```

注意 `pc_build_and_package.sh` 会在 clone 上 `git apply` 本目录的补丁，
所以它构建出来的仍然是"只修了问题一"的版本。
