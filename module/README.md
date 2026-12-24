# KernelSU module sources

`panvk_g610/` is the module tree that gets zipped. It contains **only source**: the shell
scripts, `module.prop`, and the CLI (`bin/panvkctl`). Two kinds of files are generated into it
when packing and are therefore not in git:

| generated path | comes from |
|---|---|
| `driver/libvulkan_panfrost.so` | `dist/libvulkan_panfrost-mesa26.3.1-aarch64.so` (or `--driver`) |
| `bin/vkprobe`, `bin/vkclear` | `tools/` (build with `scripts/build-tools.sh`) |

Build the installable zip:

```sh
python3 module/build_module.py                     # -> dist/panvk_g610_kernelsu_module.zip
python3 module/build_module.py --driver /path/to/libvulkan_panfrost.so
```

## What each file does

| file | stage | role |
|---|---|---|
| `module.prop` | – | id/name/version/description shown in the KernelSU UI |
| `customize.sh` | install | prints what will happen, fixes exec bits; never fails the install |
| `service.sh` | **every boot** (`late_start`) | waits for `sys.boot_completed`, then `panvk_apply`: replace iDroid's driver if needed, set `gpu_driver_mode=PANVK`, refresh the rescue script |
| `uninstall.sh` | next boot after uninstall | `panvk_restore`: put iDroid's driver back, set `AUTO` |
| `lib.sh` | – | shared helpers (path resolution, atomic file replace with `chown/chmod/chcon`, pref edit, backup) |
| `bin/panvkctl` | manual | `status` / `apply` / `restore` / `test` / `log` |

## Design notes

* **Why replace a file inside the app dir?** iDroid's PanVK mode does not load from
  `/vendor/lib64`; libadrenotools loads `libvulkan_panfrost.so` from the app's
  `nativeLibraryDir` (`Gpu.driver()` → `--driver <nativeLibraryDir>`). The APK has
  `extractNativeLibs=true`, so that is a real file that root can replace.
* **Atomic replace**: write `.panvk.tmp` next to the target, `chown system:system`, `chmod 0755`,
  `chcon u:object_r:apk_data_file:s0` (same label as its siblings), then `mv -f` over the target.
  Writing in place would corrupt a running app's mapping.
* **Idempotent**: `cmp` against the module copy first; if equal, nothing is written. The boot log
  then says `driver already current`.
* **Self-healing**: the boot hook only compares content, so an iDroid update (which restores the
  stock `.so`) is repaired at the next boot.
* **Two escape hatches**: `$MODDIR/disable_apply` skips the hook, and the rescue script
  `$PANVK_PERSIST/restore.sh` is written outside the module dir so it survives deletion.
* **KernelSU specifics**: uninstall is deferred — `ksud module uninstall` only writes a `remove`
  marker, and `uninstall.sh` runs at the next boot. That is why the rescue script matters.
