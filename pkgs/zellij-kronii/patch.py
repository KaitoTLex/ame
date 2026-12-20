#!/usr/bin/env python3
"""Rebrand zellij's embedded welcome screen from Zellij to Kronii.

The session-manager plugin is embedded in the zellij binary as a wasm blob.
Its welcome banner and the small-screen fallback are plain strings in that
blob, so a same-length byte replacement is enough; no wasm rebuild needed.
"""
import sys
from pathlib import Path

OLD_BANNER = (
    "\n"
    "██╗  ██╗██╗    ███████╗██████╗  ██████╗ ███╗   ███╗    ███████╗███████╗██╗     ██╗     ██╗     ██╗██╗\n"
    "██║  ██║██║    ██╔════╝██╔══██╗██╔═══██╗████╗ ████║    ╚══███╔╝██╔════╝██║     ██║     ██║     ██║██║\n"
    "███████║██║    █████╗  ██████╔╝██║   ██║██╔████╔██║      ███╔╝ █████╗  ██║     ██║     ██║     ██║██║\n"
    "██╔══██║██║    ██╔══╝  ██╔══██╗██║   ██║██║╚██╔╝██║     ███╔╝  ██╔══╝  ██║     ██║     ██║██   ██║╚═╝\n"
    "██║  ██║██║    ██║     ██║  ██║╚██████╔╝██║ ╚═╝ ██║    ███████╗███████╗███████╗███████╗██║╚█████╔╝██╗\n"
    "╚═╝  ╚═╝╚═╝    ╚═╝     ╚═╝  ╚═╝ ╚═════╝ ╚═╝     ╚═╝    ╚══════╝╚══════╝╚══════╝╚══════╝╚═╝ ╚════╝ ╚═╝\n"
).encode()

# Same banner, but "KRONII!". The K/R/O/N glyphs are wider than Z/E/L/J, so
# the word gaps are tightened and the final "!" is narrowed to keep the
# replacement exactly the same byte length as OLD_BANNER.
NEW_BANNER = (
    "\n"
    "██╗  ██╗██╗ ███████╗██████╗  ██████╗ ███╗   ███╗ ██╗  ██╗██████╗  ██████╗ ███╗   ██╗██╗██╗██║  \n"
    "██║  ██║██║ ██╔════╝██╔══██╗██╔═══██╗████╗ ████║ ██║ ██╔╝██╔══██╗██╔═══██╗████╗  ██║██║██║██║  \n"
    "███████║██║ █████╗  ██████╔╝██║   ██║██╔████╔██║ █████╔╝ ██████╔╝██║   ██║██╔██╗ ██║██║██║██║\n"
    "██╔══██║██║ ██╔══╝  ██╔══██╗██║   ██║██║╚██╔╝██║ ██╔═██╗ ██╔══██╗██║   ██║██║╚██╗██║██║██║╚╝\n"
    "██║  ██║██║ ██║     ██║  ██║╚██████╔╝██║ ╚═╝ ██║ ██║  ██╗██║  ██║╚██████╔╝██║ ╚████║██║██║██║\n"
    "╚═╝  ╚═╝╚═╝ ╚═╝     ╚═╝  ╚═╝ ╚═════╝ ╚═╝     ╚═╝ ╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝ ╚═╝  ╚═══╝╚═╝╚═╝╚╝\n"
).encode()


def replace(data: bytes, old: bytes, new: bytes, label: str) -> bytes:
    if len(old) != len(new):
        raise SystemExit(f"{label}: length mismatch {len(old)} != {len(new)}")
    count = data.count(old)
    if count == 0:
        raise SystemExit(f"{label}: pattern not found (zellij version changed?)")
    print(f"{label}: replacing {count} occurrence(s)", file=sys.stderr)
    return data.replace(old, new)


def replace_if_present(data: bytes, old: bytes, new: bytes, label: str) -> bytes:
    # zellij 0.46 dropped the ASCII banner from its welcome screen.
    if data.count(old) == 0:
        print(f"{label}: not present, skipping", file=sys.stderr)
        return data
    return replace(data, old, new, label)


def main() -> None:
    path = Path(sys.argv[1])
    data = path.read_bytes()
    data = replace_if_present(data, OLD_BANNER, NEW_BANNER, "welcome banner")
    data = replace(data, b"Hi from Zellij!", b"Hi from Kronii!", "short welcome")
    data = replace(
        data,
        b"Hi there, welcome to Zellij",
        b"Hi there, welcome to Kronii",
        "startup tip",
    )
    path.write_bytes(data)


if __name__ == "__main__":
    main()
