#!/usr/bin/env python3
"""
scan_required_reasons.py - E3 helper for mobsec_final.

Compares the required-reason APIs a built iOS app actually references
against what its PrivacyInfo.xcprivacy declares.

Usage:
    python3 tools/scan_required_reasons.py path/to/mobsec_final.app
    python3 tools/scan_required_reasons.py path/to/App.app --manifest other.xcprivacy

Exit code: 0 = no gaps, 1 = at least one category used but not declared
(or declared with an invalid reason code), 2 = bad input.

Method: extracts printable strings from every Mach-O file in the bundle
(main executable, Xcode's *.debug.dylib, frameworks) and looks for exact
matches of API selector/symbol names. This is a static heuristic, similar
in spirit to Apple's upload check; it can miss dynamically built selectors
and can flag APIs referenced by code that never runs.
"""
import argparse
import plistlib
import re
import sys
from pathlib import Path

# Category -> API names (selectors, symbols, C functions) that trigger it.
SIGNATURES = {
    "NSPrivacyAccessedAPICategoryFileTimestamp": [
        "creationDate", "modificationDate", "fileModificationDate",
        "NSFileCreationDate", "NSFileModificationDate",
        "NSURLCreationDateKey", "NSURLContentModificationDateKey",
        "stat", "fstat", "fstatat", "lstat",
        "getattrlist", "getattrlistbulk", "fgetattrlist", "getattrlistat",
    ],
    "NSPrivacyAccessedAPICategorySystemBootTime": [
        "systemUptime", "mach_absolute_time",
    ],
    "NSPrivacyAccessedAPICategoryDiskSpace": [
        "NSURLVolumeAvailableCapacityKey",
        "NSURLVolumeAvailableCapacityForImportantUsageKey",
        "NSURLVolumeAvailableCapacityForOpportunisticUsageKey",
        "NSURLVolumeTotalCapacityKey",
        "NSFileSystemFreeSize", "NSFileSystemSize",
        "statfs", "statvfs", "fstatfs", "fstatvfs",
    ],
    "NSPrivacyAccessedAPICategoryActiveKeyboards": [
        "activeInputModes",
    ],
    "NSPrivacyAccessedAPICategoryUserDefaults": [
        "NSUserDefaults", "standardUserDefaults",
    ],
}

# Approved reason codes per category (verify against Apple's current list).
APPROVED = {
    "NSPrivacyAccessedAPICategoryFileTimestamp": {"DDA9.1", "C617.1", "3B52.1", "0A2A.1"},
    "NSPrivacyAccessedAPICategorySystemBootTime": {"35F9.1", "8FFB.1", "3D61.1"},
    "NSPrivacyAccessedAPICategoryDiskSpace": {"85F4.1", "E174.1", "7D9E.1", "B728.1"},
    "NSPrivacyAccessedAPICategoryActiveKeyboards": {"3EC4.1", "54BD.1"},
    "NSPrivacyAccessedAPICategoryUserDefaults": {"CA92.1", "1C8F.1", "C56D.1", "AC6B.1"},
}

MACHO_MAGICS = {
    b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe",   # 64/32-bit little-endian
    b"\xfe\xed\xfa\xcf", b"\xfe\xed\xfa\xce",   # big-endian
    b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca",   # universal (fat)
}
STRING_RE = re.compile(rb"[\x20-\x7e]{4,}")


def macho_files(bundle: Path):
    for path in sorted(bundle.rglob("*")):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as f:
                if f.read(4) in MACHO_MAGICS:
                    yield path


def strings_in(path: Path) -> set[str]:
    found = set()
    for match in STRING_RE.finditer(path.read_bytes()):
        s = match.group().decode("ascii")
        found.add(s)
        found.add(s.lstrip("_"))          # C/ObjC symbols carry a leading underscore
        if s.startswith("_OBJC_CLASS_$_"):
            found.add(s[len("_OBJC_CLASS_$_"):])
    return found


def load_manifest(path: Path) -> dict[str, list[str]]:
    with path.open("rb") as f:
        data = plistlib.load(f)
    declared = {}
    for entry in data.get("NSPrivacyAccessedAPITypes", []):
        declared[entry.get("NSPrivacyAccessedAPIType", "?")] = list(
            entry.get("NSPrivacyAccessedAPITypeReasons", []))
    return declared


def short(category: str) -> str:
    return category.replace("NSPrivacyAccessedAPICategory", "")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("app", type=Path, help="path to the built .app bundle")
    parser.add_argument("--manifest", type=Path,
                        help="manifest to check (default: PrivacyInfo.xcprivacy inside the .app)")
    args = parser.parse_args()

    bundle = args.app.expanduser().resolve()
    if not bundle.is_dir():
        print(f"Not a .app folder: {bundle}")
        return 2
    manifest = (args.manifest or bundle / "PrivacyInfo.xcprivacy").expanduser()
    if not manifest.is_file():
        print(f"No manifest found at {manifest}  -> every API used below counts as undeclared.")
        declared = {}
    else:
        declared = load_manifest(manifest)

    binaries = list(macho_files(bundle))
    if not binaries:
        print("No Mach-O binaries found in the bundle.")
        return 2

    evidence: dict[str, set[str]] = {c: set() for c in SIGNATURES}
    for binary in binaries:
        found = strings_in(binary)
        for category, names in SIGNATURES.items():
            for name in names:
                if name in found:
                    evidence[category].add(f"{name} ({binary.relative_to(bundle)})")

    print(f"App:      {bundle}")
    print(f"Manifest: {manifest}")
    print(f"Binaries scanned: {', '.join(str(b.relative_to(bundle)) for b in binaries)}\n")

    gaps = 0
    rows = []
    for category in SIGNATURES:
        used = bool(evidence[category])
        reasons = declared.get(category)
        if used and reasons is None:
            status = "GAP: used, not declared"
            gaps += 1
        elif reasons is not None:
            bad = [r for r in reasons if r not in APPROVED[category]]
            if not reasons or bad:
                status = f"GAP: invalid/missing reason {bad or '[]'}"
                gaps += 1
            elif used:
                status = "OK"
            else:
                status = "declared, not found in binary"
        else:
            status = "not used"
        rows.append((short(category), "yes" if used else "no",
                     ", ".join(reasons) if reasons else "-", status))

    widths = [max(len(r[i]) for r in rows + [("Category", "Used", "Declared", "Status")])
              for i in range(4)]
    header = ("Category", "Used", "Declared", "Status")
    print("  ".join(h.ljust(w) for h, w in zip(header, widths)))
    print("  ".join("-" * w for w in widths))
    for row in rows:
        print("  ".join(v.ljust(w) for v, w in zip(row, widths)))

    print("\nEvidence:")
    for category, items in evidence.items():
        if items:
            print(f"  {short(category)}: {', '.join(sorted(items))}")

    print(f"\nResult: {gaps} gap(s) found." if gaps else "\nResult: no gaps found.")
    return 1 if gaps else 0


if __name__ == "__main__":
    sys.exit(main())
