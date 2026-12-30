#!/usr/bin/env python3
"""改 idroid-anisetted 里写死的 GSA 机型字符串（等长替换，不动任何偏移）。

为什么需要等长替换：这段字符串是 Mach-O 里的常量，长度一变，后面所有偏移和
签名结构都会错位。所以新机型名用空格右补齐到与原串同长。

    <MacBookPro13,3> <Mac OS X;26.6;25F84> <com.apple.AuthKit/1 (com.apple.akd/1.0)>
     ^^^^^^^^^^^^^^^ 这一段是机型，按空白分词，尾部空格会被忽略

用法：
    # 看当前机型
    python3 iauth-patch-anisetted.py --dry-run

    # 换成 Apple Silicon 机型（10 位序列号格式与之匹配）
    python3 iauth-patch-anisetted.py --model MacBookPro18,1

    # 换成 Intel 机型并缩到 7 字符以内（如 Mac14,2 这种短名）
    python3 iauth-patch-anisetted.py --model Mac14,2

    # 还原
    python3 iauth-patch-anisetted.py --restore

设备侧准备（把这个文件 push 上去后）：
    adb shell su -c 'cp $JB/usr/libexec/idroid-anisetted /data/local/tmp/anisetted'
    adb pull /data/local/tmp/anisetted
    python3 iauth-patch-anisetted.py --binary anisetted --model MacBookPro18,1
    adb push anisetted.patched /data/local/tmp/
    adb shell su -c 'cp /data/local/tmp/anisetted.patched $JB/usr/libexec/idroid-anisetted'
"""

import argparse
import hashlib
import os
import re
import shutil
import sys

# 机型段后面紧跟 OS 段，用这个锚点定位
PATTERN = re.compile(rb"<([A-Za-z0-9,]+)> <Mac OS X;")

# 已知的官方原版/常见补丁版哈希，仅用于提示
KNOWN = {
    "8f351c587f505371": "官方原版（MacBookPro13,3）",
}


def sha16(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()[:16]


def main():
    ap = argparse.ArgumentParser(description="等长替换 idroid-anisetted 的机型字符串")
    ap.add_argument("--binary", default="anisetted", help="输入文件（默认 ./anisetted）")
    ap.add_argument("--model", help="新机型名，例如 MacBookPro18,1 / Mac14,2")
    ap.add_argument("--out", help="输出文件（默认 <binary>.patched）")
    ap.add_argument("--backup", help="备份原文件到该路径（默认 <binary>.orig）")
    ap.add_argument("--restore", action="store_true", help="从备份还原")
    ap.add_argument("--dry-run", action="store_true", help="只显示当前机型，不改")
    args = ap.parse_args()

    src = args.binary
    if not os.path.isfile(src):
        sys.exit("找不到文件: %s" % src)

    backup = args.backup or (src + ".orig")

    if args.restore:
        if not os.path.isfile(backup):
            sys.exit("没有备份可还原: %s" % backup)
        shutil.copy2(backup, src)
        print("已还原 %s  sha256=%s" % (src, sha16(src)))
        return

    data = open(src, "rb").read()
    hits = list(PATTERN.finditer(data))
    if len(hits) != 1:
        sys.exit("机型串命中 %d 次（应为 1），放弃修改" % len(hits))

    m = hits[0]
    old = m.group(1)
    old_token = m.group(0)

    print("当前机型: %s" % old.decode("ascii", "replace"))
    print("所在偏移: 0x%X" % m.start())
    print("文件大小: %d B   sha256=%s" % (len(data), hashlib.sha256(data).hexdigest()[:16]))
    note = KNOWN.get(hashlib.sha256(data).hexdigest()[:16])
    if note:
        print("识别为  : %s" % note)

    if args.dry_run or not args.model:
        print("\n（--dry-run：未修改）")
        return

    # 只替换 "<model>" 这一段；group(0) 还带着后面的 " <Mac OS X;"，不能整段用
    token_start = m.start()
    token_end = m.start() + len(old) + 2          # '<' + model + '>'

    new_model = args.model.encode("ascii")
    if len(new_model) > len(old):
        sys.exit("新机型 %r 比原串 %d 字节长（%d），无法等长替换"
                 % (args.model, len(old), len(new_model)))
    new_token = b"<" + new_model + b" " * (len(old) - len(new_model)) + b">"
    assert len(new_token) == (token_end - token_start), "替换段长度必须相等"

    patched = data[:token_start] + new_token + data[token_end:]
    assert len(patched) == len(data), "大小变了，必须等长"

    if not os.path.exists(backup):
        shutil.copy2(src, backup)

    out = args.out or (src + ".patched")
    open(out, "wb").write(patched)

    diff = sum(1 for a, b in zip(data, patched) if a != b)
    print("\n已写入 %s" % out)
    print("  新机型   : %s" % (new_model + b" " * (len(old) - len(new_model))).decode("ascii"))
    print("  差异字节 : %d（其余 %d B 未变）" % (diff, len(data) - diff))
    print("  大小     : %d B（未变）" % len(patched))
    print("  sha256   : %s" % hashlib.sha256(patched).hexdigest()[:16])
    print("  备份     : %s" % backup)
    print("\n提醒：改了机型却只改请求头是没用的 —— 必须让 anisetted 自己吐出新机型，"
          "\n      否则会出现「provision 用 A、请求用 B」的不一致，反而更容易被拒。")


if __name__ == "__main__":
    main()
