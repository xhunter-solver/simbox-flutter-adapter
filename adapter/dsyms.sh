#!/usr/bin/env bash
# Shared dSYM packaging helpers for the simbox-flutter-* commands.
# Sourced by bin/simbox-flutter-* scripts; not executed directly.
#
# This library only defines functions. Sourcing it has no side effects, is
# safe under `set -u`, and never exits the caller. Diagnostics go to stderr;
# stdout is reserved as documented per function.

# Runs the embedded python3 Mach-O / packaging implementation.
# Usage: _simbox_flutter_macho_query MODE [ARGS...]
# MODE is one of: uuids | archs | text_vmaddr | package
_simbox_flutter_macho_query() {
  local mode="${1:-}"

  case "$mode" in
    uuids|archs|text_vmaddr|package)
      ;;
    *)
      printf 'unknown Mach-O query mode: %s\n' "$mode" >&2
      return 1
      ;;
  esac

  if ! command -v python3 >/dev/null 2>&1; then
    printf 'python3 is required for dSYM packaging but is not available\n' >&2
    return 1
  fi

  python3 - "$@" <<'PY'
import hashlib
import json
import os
import plistlib
import struct
import sys
import tempfile
import zipfile

LC_SEGMENT = 0x1
LC_SEGMENT_64 = 0x19
LC_UUID = 0x1B

CPU_TYPE_I386 = 0x00000007
CPU_TYPE_X86_64 = 0x01000007
CPU_TYPE_ARM = 0x0000000C
CPU_TYPE_ARM64 = 0x0100000C
CPU_SUBTYPE_ARM64E = 2


class MachOError(ValueError):
    pass


def arch_name(cputype, subtype):
    if cputype == CPU_TYPE_ARM64:
        if (subtype & 0x00FFFFFF) == CPU_SUBTYPE_ARM64E:
            return "arm64e"
        return "arm64"
    if cputype == CPU_TYPE_X86_64:
        return "x86_64"
    if cputype == CPU_TYPE_I386:
        return "i386"
    if cputype == CPU_TYPE_ARM:
        return "arm"
    return "cpu%d" % (cputype,)


def parse_thin_header(data, offset):
    if offset < 0 or offset + 4 > len(data):
        raise MachOError("truncated Mach-O header")
    magic = data[offset:offset + 4]
    if magic == b"\xce\xfa\xed\xfe":
        endian = "<"
        is64 = False
    elif magic == b"\xfe\xed\xfa\xce":
        endian = ">"
        is64 = False
    elif magic == b"\xcf\xfa\xed\xfe":
        endian = "<"
        is64 = True
    elif magic == b"\xfe\xed\xfa\xcf":
        endian = ">"
        is64 = True
    else:
        raise MachOError("invalid Mach-O magic")
    header_size = 32 if is64 else 28
    if offset + header_size > len(data):
        raise MachOError("truncated Mach-O header")
    fields = struct.unpack_from(endian + "IIIIIII", data, offset)
    return {
        "offset": offset,
        "endian": endian,
        "is64": is64,
        "header_size": header_size,
        "cputype": fields[1],
        "subtype": fields[2],
        "ncmds": fields[4],
        "sizeofcmds": fields[5],
        "size": len(data) - offset,
    }


def parse_slices(data):
    if len(data) < 4:
        raise MachOError("file is too short")
    magic = data[:4]
    fat_big = (b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf")
    fat_little = (b"\xbe\xba\xfe\xca", b"\xbf\xba\xfe\xca")
    if magic in fat_big or magic in fat_little:
        endian = ">" if magic in fat_big else "<"
        is64fat = magic in (b"\xca\xfe\xba\xbf", b"\xbf\xba\xfe\xca")
        if len(data) < 8:
            raise MachOError("truncated fat Mach-O header")
        nfat_arch = struct.unpack_from(endian + "I", data, 4)[0]
        slices = []
        pos = 8
        for _ in range(nfat_arch):
            if is64fat:
                if pos + 32 > len(data):
                    raise MachOError("truncated fat Mach-O header")
                fat_cputype, fat_subtype, fat_offset, fat_size = struct.unpack_from(
                    endian + "IIQQ", data, pos
                )
                pos += 32
            else:
                if pos + 20 > len(data):
                    raise MachOError("truncated fat Mach-O header")
                fat_cputype, fat_subtype, fat_offset, fat_size = struct.unpack_from(
                    endian + "IIIII", data, pos
                )[:4]
                pos += 20
            thin = parse_thin_header(data, fat_offset)
            thin["cputype"] = fat_cputype
            thin["subtype"] = fat_subtype
            thin["size"] = fat_size
            slices.append(thin)
        if not slices:
            raise MachOError("fat Mach-O has no slices")
        return slices
    return [parse_thin_header(data, 0)]


def load_commands(data, sl):
    pos = sl["offset"] + sl["header_size"]
    commands = []
    for _ in range(sl["ncmds"]):
        if pos + 8 > len(data):
            raise MachOError("truncated load commands")
        cmd, cmdsize = struct.unpack_from(sl["endian"] + "II", data, pos)
        if cmdsize < 8:
            raise MachOError("invalid load command size")
        commands.append((cmd, pos, cmdsize))
        pos += cmdsize
    return commands


def format_uuid(raw):
    hexed = raw.hex()
    return "%s-%s-%s-%s-%s" % (
        hexed[0:8],
        hexed[8:12],
        hexed[12:16],
        hexed[16:20],
        hexed[20:32],
    )


def slice_uuids(data, sl):
    uuids = []
    for cmd, pos, _cmdsize in load_commands(data, sl):
        if cmd == LC_UUID:
            if pos + 24 > len(data):
                raise MachOError("truncated LC_UUID load command")
            uuids.append(format_uuid(data[pos + 8:pos + 24]))
    return uuids


def all_uuids(data, slices):
    uuids = []
    for sl in slices:
        uuids.extend(slice_uuids(data, sl))
    return uuids


def all_archs(slices):
    return [arch_name(sl["cputype"], sl["subtype"]) for sl in slices]


def text_vmaddr(data, slices):
    if not slices:
        raise MachOError("no Mach-O slices")
    selected = None
    for sl in slices:
        if sl["cputype"] == CPU_TYPE_ARM64:
            selected = sl
            break
    if selected is None:
        selected = slices[0]
    for cmd, pos, _cmdsize in load_commands(data, selected):
        if selected["is64"] and cmd == LC_SEGMENT_64:
            if pos + 24 > len(data):
                raise MachOError("truncated LC_SEGMENT_64 load command")
            segname = data[pos + 8:pos + 24].split(b"\x00", 1)[0].decode(
                "utf-8", "replace"
            )
            if segname == "__TEXT":
                return struct.unpack_from(selected["endian"] + "Q", data, pos + 24)[0]
        elif not selected["is64"] and cmd == LC_SEGMENT:
            if pos + 24 > len(data):
                raise MachOError("truncated LC_SEGMENT load command")
            segname = data[pos + 8:pos + 24].split(b"\x00", 1)[0].decode(
                "utf-8", "replace"
            )
            if segname == "__TEXT":
                return struct.unpack_from(selected["endian"] + "I", data, pos + 24)[0]
    raise MachOError("no __TEXT segment found")


def run_query(mode, path):
    if not path:
        print("Mach-O binary path is required", file=sys.stderr)
        return 1
    try:
        with open(path, "rb") as handle:
            data = handle.read()
    except FileNotFoundError:
        print("Mach-O binary does not exist: %s" % path, file=sys.stderr)
        return 1
    except OSError as exc:
        print("cannot read Mach-O binary: %s: %s" % (path, exc), file=sys.stderr)
        return 1
    try:
        slices = parse_slices(data)
    except Exception as exc:
        print("not a Mach-O file: %s: %s" % (path, exc), file=sys.stderr)
        return 1
    try:
        if mode == "uuids":
            for uuid in all_uuids(data, slices):
                print(uuid)
        elif mode == "archs":
            for arch in all_archs(slices):
                print(arch)
        elif mode == "text_vmaddr":
            try:
                vmaddr = text_vmaddr(data, slices)
            except Exception as exc:
                print(
                    "no __TEXT segment found in Mach-O file: %s: %s" % (path, exc),
                    file=sys.stderr,
                )
                return 1
            print(hex(vmaddr))
        else:
            print("unknown Mach-O query mode: %s" % mode, file=sys.stderr)
            return 1
    except Exception as exc:
        print("cannot parse Mach-O file: %s: %s" % (path, exc), file=sys.stderr)
        return 1
    return 0


def read_ipa_info(ipa_path):
    info = {"bundle_id": "", "marketing_version": "", "build_number": ""}
    try:
        with zipfile.ZipFile(ipa_path) as archive:
            candidates = sorted(
                name
                for name in archive.namelist()
                if name.startswith("Payload/")
                and name.endswith(".app/Info.plist")
                and name.count("/") == 2
            )
            if not candidates:
                return info
            plist = plistlib.loads(archive.read(candidates[0]))
    except Exception:
        return info
    if not isinstance(plist, dict):
        return info

    def as_str(key):
        value = plist.get(key, "")
        if value is None:
            return ""
        if isinstance(value, str):
            return value
        return str(value)

    info["bundle_id"] = as_str("CFBundleIdentifier")
    info["marketing_version"] = as_str("CFBundleShortVersionString")
    info["build_number"] = as_str("CFBundleVersion")
    return info


def sha256_file(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def uuids_and_archs(path):
    try:
        with open(path, "rb") as handle:
            data = handle.read()
        slices = parse_slices(data)
        return all_uuids(data, slices), all_archs(slices)
    except Exception:
        return [], []


def find_bundles(dsyms_dir):
    bundles = []
    for root, dirs, _files in os.walk(dsyms_dir):
        for name in dirs:
            if name.endswith(".dSYM"):
                full = os.path.join(root, name)
                if os.path.isdir(full):
                    bundles.append(full)
        dirs[:] = [name for name in dirs if not name.endswith(".dSYM")]
    bundles.sort(key=lambda item: (os.path.basename(item), item))
    return bundles


def collect_files(dsyms_dir, bundles):
    entries = []
    for bundle in bundles:
        for root, dirs, files in os.walk(bundle):
            dirs.sort()
            for name in sorted(files):
                full = os.path.join(root, name)
                arcname = os.path.relpath(full, dsyms_dir).replace(os.sep, "/")
                entries.append((full, arcname))
    entries.sort(key=lambda item: item[1])
    return entries


def dwarf_files(bundle):
    dwarf_dir = os.path.join(bundle, "Contents", "Resources", "DWARF")
    if not os.path.isdir(dwarf_dir):
        return []
    result = []
    for name in sorted(os.listdir(dwarf_dir)):
        full = os.path.join(dwarf_dir, name)
        if os.path.isfile(full):
            result.append((name, full))
    return result


def run_package(ipa_path, dsyms_dir, output_arg):
    if not ipa_path:
        print("IPA path is required", file=sys.stderr)
        return 1
    if not dsyms_dir:
        dsyms_dir = os.path.join(os.path.dirname(ipa_path) or ".", "dSYMs")
    if not os.path.isdir(dsyms_dir):
        print(
            "WARNING: no .dSYM bundles found under %s" % dsyms_dir,
            file=sys.stderr,
        )
        return 1
    bundles = find_bundles(dsyms_dir)
    if not bundles:
        print(
            "WARNING: no .dSYM bundles found under %s" % dsyms_dir,
            file=sys.stderr,
        )
        return 1

    info = read_ipa_info(ipa_path)
    try:
        source_sha256 = sha256_file(ipa_path)
    except OSError as exc:
        print("cannot read IPA: %s: %s" % (ipa_path, exc), file=sys.stderr)
        return 1

    marketing_version = info["marketing_version"]
    build_number = info["build_number"]
    if marketing_version and build_number:
        version = "%s+%s" % (marketing_version, build_number)
    elif marketing_version:
        version = marketing_version
    elif build_number:
        version = build_number
    else:
        version = ""
    version = version.replace("/", "_").replace("\\", "_")

    ipa_filename = os.path.basename(ipa_path)
    if ipa_filename.lower().endswith(".ipa"):
        ipa_base = ipa_filename[:-4]
    else:
        ipa_base = ipa_filename
    if version:
        default_name = "%s-%s-dSYMs.zip" % (ipa_base, version)
    else:
        default_name = "%s-dSYMs.zip" % (ipa_base,)

    if output_arg:
        if output_arg.endswith("/") or os.path.isdir(output_arg):
            final_path = os.path.join(output_arg, default_name)
        else:
            final_path = output_arg
    else:
        ipa_dir = os.path.dirname(ipa_path)
        if ipa_dir:
            final_path = os.path.join(ipa_dir, default_name)
        else:
            final_path = default_name

    binaries = []
    for bundle in bundles:
        dsym_name = os.path.basename(os.path.normpath(bundle))
        for binary_name, full in dwarf_files(bundle):
            uuids, archs = uuids_and_archs(full)
            binaries.append(
                {
                    "dsym": dsym_name,
                    "binary": binary_name,
                    "uuids": uuids,
                    "archs": archs,
                }
            )
    binaries.sort(key=lambda item: (item["dsym"], item["binary"]))

    manifest = {
        "bundle_id": info["bundle_id"],
        "marketing_version": marketing_version,
        "build_number": build_number,
        "source_ipa": {
            "filename": ipa_filename,
            "sha256": source_sha256,
        },
        "binaries": binaries,
    }

    entries = collect_files(dsyms_dir, bundles)
    parent = os.path.dirname(final_path) or "."
    try:
        os.makedirs(parent, exist_ok=True)
    except OSError as exc:
        print(
            "cannot create dSYMs zip directory: %s: %s" % (parent, exc),
            file=sys.stderr,
        )
        return 1

    tmp_path = None
    try:
        fd, tmp_path = tempfile.mkstemp(
            prefix=".simbox-dsyms-", suffix=".tmp", dir=parent
        )
        os.close(fd)
        with zipfile.ZipFile(tmp_path, "w", zipfile.ZIP_DEFLATED) as archive:
            for full, arcname in entries:
                archive.write(full, arcname)
            archive.writestr(
                "manifest.json", json.dumps(manifest, indent=2) + "\n"
            )
        os.replace(tmp_path, final_path)
        tmp_path = None
    except Exception as exc:
        if tmp_path is not None:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass
        print(
            "failed to create dSYMs zip: %s: %s" % (final_path, exc),
            file=sys.stderr,
        )
        return 1

    print(final_path)
    return 0


def main(argv):
    if len(argv) < 2:
        print("Mach-O query mode is required", file=sys.stderr)
        return 1
    mode = argv[1]
    if mode in ("uuids", "archs", "text_vmaddr"):
        return run_query(mode, argv[2] if len(argv) > 2 else "")
    if mode == "package":
        ipa_path = argv[2] if len(argv) > 2 else ""
        dsyms_dir = argv[3] if len(argv) > 3 else ""
        output_arg = argv[4] if len(argv) > 4 else ""
        return run_package(ipa_path, dsyms_dir, output_arg)
    print("unknown Mach-O query mode: %s" % mode, file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
PY
}

# Prints the Mach-O LC_UUID values of BINARY, one per architecture slice
# (or one for a thin binary), lowercase hex with dashes (8-4-4-4-12).
# Returns 1 with a stderr message if the file is missing/unreadable or is
# not a Mach-O (thin 32/64 or fat/fat64, either endianness).
simbox_flutter_macho_uuids() {
  _simbox_flutter_macho_query uuids "${1:-}"
}

# Prints the architecture names of BINARY, one per slice, one per line.
# Returns 1 with a stderr message like simbox_flutter_macho_uuids.
simbox_flutter_macho_archs() {
  _simbox_flutter_macho_query archs "${1:-}"
}

# Prints the __TEXT segment vmaddr of the first arm64/arm64e slice of
# BINARY (or of the first slice when there is no arm64 slice), as
# lowercase hex without unnecessary leading zeros (e.g. 0x100000000).
# Returns 1 with a stderr message for a non-Mach-O binary.
simbox_flutter_macho_text_vmaddr() {
  _simbox_flutter_macho_query text_vmaddr "${1:-}"
}

# Packages every *.dSYM bundle under DSYMS_DIR (default:
# "$(dirname IPA_PATH)/dSYMs") into a zip and prints only the zip path.
#
# OUTPUT_ZIP defaults to "<IPA base>-<version>-dSYMs.zip" beside the IPA,
# where <version> is "<CFBundleShortVersionString>+<CFBundleVersion>"
# (the "+build" part is omitted when CFBundleVersion is missing/empty).
# If OUTPUT_ZIP is an existing directory or ends with "/", the
# default-named zip is placed inside it. Parent directories are created.
#
# The zip contains every file of every .dSYM bundle (paths relative to
# DSYMS_DIR) plus a manifest.json at the zip root. The zip is written
# atomically (temp file in the destination directory, then rename).
# Returns 1 (without creating a zip) when no .dSYM bundles are found.
simbox_flutter_package_dsyms() {
  local ipa_path="${1:-}"
  local dsyms_dir="${2:-}"
  local output_zip="${3:-}"
  local bundles=''

  if [ -z "$ipa_path" ]; then
    printf 'IPA path is required\n' >&2
    return 1
  fi
  if [ ! -f "$ipa_path" ] || [ ! -r "$ipa_path" ]; then
    printf 'cannot read IPA: %s: not a readable file\n' "$ipa_path" >&2
    return 1
  fi
  if ! command -v python3 >/dev/null 2>&1; then
    printf 'python3 is required for dSYM packaging but is not available\n' >&2
    return 1
  fi

  if [ -z "$dsyms_dir" ]; then
    dsyms_dir="$(dirname "$ipa_path")/dSYMs"
  fi

  if [ ! -d "$dsyms_dir" ]; then
    printf 'WARNING: no .dSYM bundles found under %s\n' "$dsyms_dir" >&2
    return 1
  fi
  if ! bundles="$(find "$dsyms_dir" -name '*.dSYM' -type d -print 2>/dev/null)"; then
    printf 'WARNING: no .dSYM bundles found under %s\n' "$dsyms_dir" >&2
    return 1
  fi
  if [ -z "$bundles" ]; then
    printf 'WARNING: no .dSYM bundles found under %s\n' "$dsyms_dir" >&2
    return 1
  fi

  _simbox_flutter_macho_query package "$ipa_path" "$dsyms_dir" "$output_zip"
}
