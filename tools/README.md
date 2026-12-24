# tools/ — 预编译探针（Android arm64）

由 `scripts/build-tools.sh` 从 `src/*.c` 编译而来，API 31，静态链接 libc++。
在设备上以 root 运行，用来**测量**而不是猜测。

```sh
adb push tools/{probe,csif,vkprobe,vkclear} /data/local/tmp/
adb shell "chmod 755 /data/local/tmp/{probe,csif,vkprobe,vkclear}"

adb shell su -c /data/local/tmp/probe            # kbase ioctl ABI（大小/方向）
adb shell su -c /data/local/tmp/csif             # CS 接口参数
adb shell su -c /data/local/tmp/vkprobe          # 用 iDroid 当前驱动创建设备
adb shell su -c /data/local/tmp/vkclear          # 真实 GPU 往返（像素校验）
adb shell su -c '/data/local/tmp/vkprobe /data/local/tmp/某个.so'
adb shell su -c '/data/local/tmp/vkbench /data/local/tmp/某个.so all'   # 填充/带宽/提交开销
```

`vkprobe` / `vkclear` 不带参数时默认找 iDroid 已安装的那份驱动。

重新编译：`scripts/build-tools.sh [NDK 路径]`。
