#!/usr/bin/env python3
"""Inject the SpeechRecognizerPlugin dex + manifest entries into a
Godot template-export APK (no Gradle build).

Godot 4.3 refuses Android plugins unless the Gradle build is enabled,
and the Gradle daemon cannot run in every sandbox. The plugin is a
tiny AAR (shareFile via FileProvider + SpeechRecognizer), so instead:
  1. d8 the plugin classes.jar into an extra classesN.dex,
  2. add <provider>, plugin <meta-data> and <queries> for WhatsApp
     to the binary AndroidManifest.xml (AXML string-pool append +
     cloned element chunks, existing indices untouched),
  3. zipalign + apksigner with the Godot debug keystore.

Usage: inject_plugin_apk.py <apk> <classes.jar> <debug.keystore>
Environment: JAVA_HOME, ANDROID_HOME (build-tools/34.0.0).
"""
import os
import struct
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ANDROID_NS = "http://schemas.android.com/apk/res/android"
NEW_STRINGS = [
    "provider",
    "meta-data",
    "queries",
    "package",
    "com.example.wifiboardgame.speech.DiagnosticFileProvider",
    "com.example.wifiboardgame.diagnosticfileprovider",
    "org.godotengine.plugin.v2.SpeechRecognizerPlugin",
    "com.example.wifiboardgame.speech.SpeechRecognizerPlugin",
    "com.whatsapp",
]


def parse_string_pool(data: bytes, offset: int):
    typ, header_size, size = struct.unpack_from("<HHI", data, offset)
    assert typ == 0x0001, hex(typ)
    count, style_count, flags, strings_start, styles_start = struct.unpack_from(
        "<IIIII", data, offset + 8)
    offsets = [struct.unpack_from("<I", data, offset + header_size + 4 * i)[0]
               for i in range(count)]
    utf8 = bool(flags & 0x100)
    strings = []
    for off in offsets:
        pos = offset + strings_start + off
        if utf8:
            # u8len (possibly 2 bytes), then byte length, then bytes.
            def read_len(p):
                first = data[p]
                if first & 0x80:
                    return ((first & 0x7F) << 8) | data[p + 1], p + 2
                return first, p + 1
            _, pos = read_len(pos)
            byte_len, pos = read_len(pos)
            strings.append(data[pos:pos + byte_len].decode("utf-8"))
        else:
            length = struct.unpack_from("<H", data, pos)[0]
            pos += 2
            if length & 0x8000:
                length = ((length & 0x7FFF) << 16) | struct.unpack_from("<H", data, pos)[0]
                pos += 2
            strings.append(data[pos:pos + 2 * length].decode("utf-16-le"))
    return {
        "size": size, "count": count, "style_count": style_count,
        "flags": flags, "utf8": utf8, "strings": strings,
        "styles": data[offset + styles_start:offset + size] if styles_start else b"",
    }


def build_string_pool(pool, strings):
    utf8 = pool["utf8"]
    encoded = []
    for text in strings:
        if utf8:
            raw = text.encode("utf-8")
            def enc_len(n):
                return bytes([n]) if n < 0x80 else bytes([0x80 | (n >> 8), n & 0xFF])
            encoded.append(enc_len(len(text)) + enc_len(len(raw)) + raw + b"\x00")
        else:
            raw = text.encode("utf-16-le")
            length = len(text)
            if length < 0x8000:
                encoded.append(struct.pack("<H", length) + raw + b"\x00\x00")
            else:
                encoded.append(struct.pack(
                    "<HH", 0x8000 | (length >> 16), length & 0xFFFF) + raw + b"\x00\x00")
    header_size = 28
    offsets = []
    blob = b""
    for item in encoded:
        offsets.append(len(blob))
        blob += item
    strings_start = header_size + 4 * len(strings)
    styles = pool["styles"]
    styles_start = strings_start + len(blob) if styles else 0
    size = strings_start + len(blob) + len(styles)
    size = (size + 3) & ~3
    out = struct.pack("<HHIIIII", 0x0001, header_size, size, len(strings),
                      pool["style_count"], pool["flags"], strings_start)
    out += struct.pack("<I", styles_start)
    out += b"".join(struct.pack("<I", o) for o in offsets)
    out += blob + styles
    return out + b"\x00" * (size - len(out))


def chunks(data: bytes):
    # File header: type 0x0003, headerSize 8, total size.
    pos = 8
    result = []
    while pos < len(data):
        typ, header_size, size = struct.unpack_from("<HHI", data, pos)
        if size <= 0:
            break
        result.append((typ, pos, size))
        pos += size
    return result


def element_name(data, pos, strings):
    name_idx = struct.unpack_from("<I", data, pos + 20)[0]
    return strings[name_idx] if name_idx < len(strings) else ""


def set_attr_string(chunk: bytearray, strings, attr_name, new_value_idx):
    # Start-element chunk: header 16, line, comment, ns, name,
    # attrStart, attrSize, attrCount, id/class/style.
    attr_start, attr_size, attr_count = struct.unpack_from("<HHH", chunk, 24)
    for i in range(attr_count):
        base = 16 + attr_start + i * attr_size
        name_idx = struct.unpack_from("<I", chunk, base + 4)[0]
        if strings[name_idx] == attr_name:
            struct.pack_into("<I", chunk, base + 8, new_value_idx)   # rawValue
            struct.pack_into("<I", chunk, base + 16, new_value_idx)  # typed data
            return True
    return False


def patch_manifest(data: bytes) -> bytes:
    pool = None
    pool_pos = None
    for typ, pos, size in chunks(data):
        if typ == 0x0001:
            pool = parse_string_pool(data, pos)
            pool_pos = pos
            break
    strings = list(pool["strings"])
    index = {}
    for text in NEW_STRINGS:
        if text in strings:
            index[text] = strings.index(text)
        else:
            index[text] = len(strings)
            strings.append(text)
    if "com.example.wifiboardgame.speech.DiagnosticFileProvider" in pool["strings"]:
        return data  # already injected

    elems = [(typ, pos, size) for typ, pos, size in chunks(data)
             if typ in (0x0102, 0x0103)]
    # Locate <application> start/end and a provider/meta-data template.
    depth = 0
    app_start = app_end = None
    provider_template = meta_template = None
    for typ, pos, size in elems:
        name = element_name(data, pos, pool["strings"])
        if typ == 0x0102:
            if name == "application" and app_start is None:
                app_start = (pos, size)
                app_depth = depth
            if name == "provider" and provider_template is None:
                provider_template = (pos, size)
            if name == "meta-data" and meta_template is None:
                meta_template = (pos, size)
            depth += 1
        else:
            depth -= 1
            if name == "application" and app_start is not None and depth == app_depth:
                app_end = (pos, size)
                break
    assert app_start and app_end and provider_template and meta_template

    def clone_start(template, replacements):
        pos, size = template
        chunk = bytearray(data[pos:pos + size])
        for attr, value in replacements.items():
            assert set_attr_string(chunk, pool["strings"], attr, index[value]), attr
        return bytes(chunk)

    def end_chunk(name):
        # Clone the application end chunk, swap the element name.
        pos, size = app_end
        chunk = bytearray(data[pos:pos + size])
        struct.pack_into("<I", chunk, 20, index[name])
        return bytes(chunk)

    def start_chunk(name, attrs):
        # Build from meta-data template, keep only the wanted attrs.
        pos, size = meta_template
        chunk = bytearray(data[pos:pos + size])
        struct.pack_into("<I", chunk, 20, index[name])
        attr_start, attr_size, attr_count = struct.unpack_from("<HHH", chunk, 24)
        kept = []
        for i in range(attr_count):
            base = 16 + attr_start + i * attr_size
            attr = bytearray(chunk[base:base + attr_size])
            attr_name = pool["strings"][struct.unpack_from("<I", attr, 4)[0]]
            if attr_name in attrs:
                struct.pack_into("<I", attr, 8, index[attrs[attr_name]])
                struct.pack_into("<I", attr, 16, index[attrs[attr_name]])
                kept.append(bytes(attr))
        struct.pack_into("<H", chunk, 28, len(kept))
        head = bytes(chunk[:16 + attr_start])
        result = head + b"".join(kept)
        result = bytearray(result)
        struct.pack_into("<I", result, 4, len(result))
        return bytes(result)

    queries = (
        start_chunk("queries", {})
        + start_chunk("package", {"name": "com.whatsapp"})
        + end_chunk("package")
        + end_chunk("queries")
    )
    provider = (
        clone_start(provider_template, {
            "name": "com.example.wifiboardgame.speech.DiagnosticFileProvider",
            "authorities": "com.example.wifiboardgame.diagnosticfileprovider",
        })
        + end_chunk("provider")
    )
    plugin_meta = (
        clone_start(meta_template, {
            "name": "org.godotengine.plugin.v2.SpeechRecognizerPlugin",
            "value": "com.example.wifiboardgame.speech.SpeechRecognizerPlugin",
        })
        + end_chunk("meta-data")
    )

    new_pool = build_string_pool(pool, strings)
    out = bytearray()
    out += data[:pool_pos]
    out += new_pool
    rest_start = pool_pos + pool["size"]
    # Insert <queries> right before <application>, provider+meta-data
    # right before </application>. Positions are in the original data.
    out += data[rest_start:app_start[0]]
    out += queries
    out += data[app_start[0]:app_end[0]]
    out += provider + plugin_meta
    out += data[app_end[0]:]
    struct.pack_into("<I", out, 4, len(out))
    return bytes(out)


def main():
    apk, classes_jar, keystore = (Path(a) for a in sys.argv[1:4])
    java_home = Path(os.environ["JAVA_HOME"])
    build_tools = Path(os.environ["ANDROID_HOME"]) / "build-tools" / "34.0.0"
    env = dict(os.environ, PATH=f"{java_home}/bin:" + os.environ["PATH"])
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        subprocess.run([str(build_tools / "d8"), "--release", "--min-api", "21",
                        "--lib", str(Path(os.environ["ANDROID_HOME"]) / "platforms" / "android-34" / "android.jar"),
                        "--output", str(tmp), str(classes_jar)],
                       check=True, env=env)
        dex = (tmp / "classes.dex").read_bytes()
        with zipfile.ZipFile(apk) as zin:
            names = zin.namelist()
            manifest = zin.read("AndroidManifest.xml")
            dex_count = sum(1 for n in names
                            if n.startswith("classes") and n.endswith(".dex"))
            entries = [(item, zin.read(item.filename)) for item in zin.infolist()
                       if not item.filename.startswith("META-INF/")
                       and item.filename != "AndroidManifest.xml"]
        patched = patch_manifest(manifest)
        unsigned = tmp / "unsigned.apk"
        with zipfile.ZipFile(unsigned, "w", zipfile.ZIP_DEFLATED) as zout:
            for item, blob in entries:
                zout.writestr(item, blob)
            zout.writestr(f"classes{dex_count + 1}.dex", dex)
            zout.writestr("AndroidManifest.xml", patched)
        aligned = tmp / "aligned.apk"
        subprocess.run([str(build_tools / "zipalign"), "-f", "4",
                        str(unsigned), str(aligned)], check=True, env=env)
        subprocess.run([str(build_tools / "apksigner"), "sign",
                        "--ks", str(keystore), "--ks-key-alias", "androiddebugkey",
                        "--ks-pass", "pass:android", "--key-pass", "pass:android",
                        "--out", str(apk), str(aligned)], check=True, env=env)
    print(f"injected plugin dex + provider into {apk}")


if __name__ == "__main__":
    main()
