#!/usr/bin/env python3
"""Build override EDIDs for nanashi's eDP panel (CMN N145JCA-ELK, 1920x1200
60 Hz) from the stock dump, p14s-stock.bin.

Every output keeps the stock header, vendor/product ID, colour data, product
name and the stock 60 Hz DTD, so compositor output matching and drm EDID
quirks still see the same panel. Only the timings and the Range Limits
descriptor change.

The stock DisplayID 2.0 extension (Innolux's 40-60 Hz Dynamic Video Timing
range plus AMD's FreeSync VSDB) is dropped. The kernel's drm_edid.c doesn't
parse the Dynamic Video Timing block, only amdgpu reads the AMD VSDB, and
i915 takes its VRR range from the base block's Range Limits descriptor
(drm_get_monitor_range). The block as shipped also fails edid-decode
conformity (no Display Parameters block, no Type VII timing).

  final --hz R   preferred DTD = the new mode, 2nd DTD = stock 60 Hz.
                 128 bytes.
  test --hz ...  preferred DTD = stock 60 Hz, then every candidate: the
                 first as DTD 2, the rest as DisplayID 1.3 Type I timings
                 (five per extension block; a CTA-861 block would drag in
                 TV-only conformity rules). i915 makes every 1920x1200 mode an
                 alternate fixed mode (intel_panel_add_edid_alt_fixed_modes),
                 so one boot can switch between all of them at runtime, and
                 the boot itself stays at the stock 60 Hz.

Candidates are HZ[:rb|:stock][:vfp=N]. rb (default): stock active and sync
widths, RB2 horizontal blank (front porch 8, back porch 40), vertical front
porch 3, stock vertical back porch. stock: the stock porches. vfp=N
overrides the vertical front porch. The pixel clock is then whatever gives
HZ, rounded up to EDID's 10 kHz step.

Refused: a pixel clock above --max-pclk (2 lanes x HBR at 24 bpp is 180 MHz;
past it i915 silently drops to 6 bpc + dithering), and two modes with equal
timings but different clocks, which i915 pairs for seamless DRRS since the
VBT asks for it (it would downclock at idle and skew every measurement).
"""

import argparse
import math
import sys

DESC = (0x36, 0x48, 0x5A, 0x6C)  # the four 18-byte descriptors in block 0


def parse_dtd(d):
    hb = d[3] | (d[4] & 0x0F) << 8
    vb = d[6] | (d[7] & 0x0F) << 8
    t = dict(
        pclk=(d[0] | d[1] << 8) * 10,  # kHz
        ha=d[2] | (d[4] & 0xF0) << 4,
        hfp=d[8] | (d[11] & 0xC0) << 2,
        hs=d[9] | (d[11] & 0x30) << 4,
        va=d[5] | (d[7] & 0xF0) << 4,
        vfp=d[10] >> 4 | (d[11] & 0x0C) << 2,
        vs=(d[10] & 0x0F) | (d[11] & 0x03) << 4,
        hmm=d[12] | (d[14] & 0xF0) << 4,
        vmm=d[13] | (d[14] & 0x0F) << 8,
        hborder=d[15],
        vborder=d[16],
        flags=d[17],
    )
    t["hbp"] = hb - t["hfp"] - t["hs"]
    t["vbp"] = vb - t["vfp"] - t["vs"]
    return t


def build_dtd(t):
    hb = t["hfp"] + t["hs"] + t["hbp"]
    vb = t["vfp"] + t["vs"] + t["vbp"]
    p = t["pclk"] // 10
    assert t["pclk"] % 10 == 0 and 0 < p <= 0xFFFF, t["pclk"]
    assert max(t["ha"], hb, t["va"], vb) < 4096
    assert t["hfp"] < 1024 and t["hs"] < 1024 and t["vfp"] < 64 and t["vs"] < 64
    d = bytearray(18)
    d[0], d[1] = p & 0xFF, p >> 8
    d[2], d[3], d[4] = t["ha"] & 0xFF, hb & 0xFF, (t["ha"] >> 8) << 4 | hb >> 8
    d[5], d[6], d[7] = t["va"] & 0xFF, vb & 0xFF, (t["va"] >> 8) << 4 | vb >> 8
    d[8], d[9] = t["hfp"] & 0xFF, t["hs"] & 0xFF
    d[10] = (t["vfp"] & 0x0F) << 4 | (t["vs"] & 0x0F)
    d[11] = (t["hfp"] >> 8) << 6 | (t["hs"] >> 8) << 4 | (t["vfp"] >> 4) << 2 | t["vs"] >> 4
    d[12], d[13] = t["hmm"] & 0xFF, t["vmm"] & 0xFF
    d[14] = (t["hmm"] >> 8) << 4 | t["vmm"] >> 8
    d[15], d[16], d[17] = t["hborder"], t["vborder"], t["flags"]
    return bytes(d)


def totals(t):
    return (t["ha"] + t["hfp"] + t["hs"] + t["hbp"],
            t["va"] + t["vfp"] + t["vs"] + t["vbp"])


def refresh(t):
    ht, vt = totals(t)
    return t["pclk"] * 1000 / (ht * vt)


def line_khz(t):
    return t["pclk"] / totals(t)[0]


def make_mode(stock, spec, default_blank):
    """spec: HZ[:rb|:stock][:vfp=N]"""
    hz, *opts = spec.split(":")
    t = dict(stock)
    blank, vfp = default_blank, None
    for o in opts:
        if o in ("rb", "stock"):
            blank = o
        elif o.startswith("vfp="):
            vfp = int(o[4:])
        else:
            sys.exit(f"bad candidate spec {spec!r}")
    if blank == "rb":
        t.update(hfp=8, hbp=40, vfp=3)  # hs, vs, vbp stay stock
    if vfp is not None:
        t["vfp"] = vfp
    ht, vt = totals(t)
    t["pclk"] = math.ceil(ht * vt * float(hz) / 10_000) * 10
    t["blank"] = blank
    return t


def same_timings(a, b):
    """i915 is_alt_drrs_mode(): equal timings and flags, clock may differ."""
    keys = ("ha", "hfp", "hs", "hbp", "va", "vfp", "vs", "vbp", "flags")
    return all(a[k] == b[k] for k in keys)


def wlr_mhz(t):
    """Refresh as wlroots computes it (calculate_refresh_rate), in mHz.
    sway/scroll `output ... mode WxH@R` needs this exact value: on a
    mismatch it silently picks the highest-refresh mode of that size."""
    ht, vt = totals(t)
    return (t["pclk"] * 1_000_000 // ht + vt // 2) // vt


def range_desc(modes, vmin):
    """EDID 1.4 Display Range Limits, 'range limits only', covering modes."""
    vmax = math.ceil(max(refresh(m) for m in modes) - 1e-9)
    hmin = math.floor(min(line_khz(m) for m in modes))
    hmax = math.ceil(max(line_khz(m) for m in modes))
    pmax = math.ceil(max(m["pclk"] for m in modes) / 10_000)  # 10 MHz units
    assert vmax < 256 and hmax < 256
    return bytes([0, 0, 0, 0xFD, 0, vmin, vmax, hmin, hmax, pmax, 0x01,
                  0x0A, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20])


def displayid_type1(t, preferred=False):
    """20-byte DisplayID 1.3 Type I detailed timing (drm_mode_displayid_detailed)."""
    hb = t["hfp"] + t["hs"] + t["hbp"]
    vb = t["vfp"] + t["vs"] + t["vbp"]
    p = t["pclk"] // 10 - 1  # 10 kHz units, minus 1
    hpos, vpos = t["flags"] & 0x02, t["flags"] & 0x04  # DTD digital-separate polarity bits
    aspect = 5 if t["ha"] * 10 == t["va"] * 16 else 8  # 16:10, else undefined
    f = [t["ha"] - 1, hb - 1, (t["hfp"] - 1) | (0x8000 if hpos else 0), t["hs"] - 1,
         t["va"] - 1, vb - 1, (t["vfp"] - 1) | (0x8000 if vpos else 0), t["vs"] - 1]
    out = bytes([p & 0xFF, p >> 8 & 0xFF, p >> 16, aspect | (0x80 if preferred else 0)])
    return out + b"".join(v.to_bytes(2, "little") for v in f)


def displayid_blocks(modes, preferred):
    """DisplayID 1.3 extension blocks with Type I timings, five per block.

    DisplayID wants one preferred timing. Marking a candidate would be
    dangerous: drm_mode_compare() sorts preferred modes by refresh, so fbcon
    and the compositor would boot into the overclock. The preferred timing
    is therefore a copy of the stock DTD; drm merges the duplicate."""
    entries = [displayid_type1(preferred, True)] + [displayid_type1(m) for m in modes]
    chunks = [entries[i:i + 5] for i in range(0, len(entries), 5)]
    # Display Parameters (tag 0x01), required with a display product type.
    # drm only parses the DisplayID 2.0 variant of this block, so it's inert.
    p = preferred
    params = bytes([0x01, 0x00, 12]) + b"".join(
        v.to_bytes(2, "little")
        for v in (p["hmm"] * 10, p["vmm"] * 10, p["ha"], p["va"]))  # 0.1 mm, pixels
    params += bytes([0x04,  # feature flags: fixed pixel format
                     120,   # gamma 2.20
                     round(p["ha"] / p["va"] * 100) - 100,  # aspect ratio 1.60
                     0x77])  # 8 bpc native and overall
    blocks = []
    for n, chunk in enumerate(chunks):
        payload = params if n == 0 else b""
        payload += bytes([0x03, 0x00, 20 * len(chunk)]) + b"".join(chunk)  # Type I block
        # section: version 1.3, payload length, product type (first section:
        # 0x02 display panel; later ones: 0x00 extension section), number of
        # sections after the first
        section = bytes([0x13, len(payload), 0x02 if n == 0 else 0x00,
                         len(chunks) - 1 if n == 0 else 0]) + payload
        section += bytes([-sum(section) % 256])
        b = bytearray(128)
        b[0] = 0x70
        b[1:1 + len(section)] = section
        b[127] = -sum(b[:127]) % 256
        blocks.append(bytes(b))
    return b"".join(blocks)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("kind", choices=["final", "test"])
    ap.add_argument("--stock", required=True, help="stock EDID dump")
    ap.add_argument("--out", required=True)
    ap.add_argument("--hz", required=True,
                    help="candidate HZ[:rb|:stock][:vfp=N], comma-separated for 'test'")
    ap.add_argument("--blank", choices=["rb", "stock"], default="rb")
    ap.add_argument("--vmin", type=int, default=40,
                    help="Range Limits min V rate (stock: 40, the VRR floor)")
    ap.add_argument("--max-pclk", type=int, default=180_000,
                    help="link limit in kHz; default: 2 lanes x HBR at 24 bpp")
    a = ap.parse_args()

    raw = open(a.stock, "rb").read()
    base = bytearray(raw[:128])
    assert base[:8] == bytes.fromhex("00ffffffffffff00"), "not an EDID"
    assert sum(base) % 256 == 0, "stock base block checksum"
    assert base[DESC[3] + 3] == 0xFC, "expected the product name in slot 4"
    stock_dtd = bytes(base[DESC[0]:DESC[0] + 18])
    stock = parse_dtd(stock_dtd)
    assert build_dtd(stock) == stock_dtd, "DTD codec round-trip failed"

    stock["blank"] = "stock"
    modes = [make_mode(stock, s, a.blank) for s in a.hz.split(",")]
    if a.kind == "final":
        assert len(modes) == 1, "final takes one --hz"
        order = [modes[0], stock]
    else:
        order = [stock] + modes
    assert len(order) <= 2 + 9, "at most 10 candidates (two DisplayID blocks)"
    for m in modes:
        if m["pclk"] > a.max_pclk:
            sys.exit(f"{refresh(m):.3f} Hz needs {m['pclk']} kHz > link {a.max_pclk} kHz "
                     "(i915 would silently drop to 6 bpc)")
    for i, m in enumerate(order):
        for n in order[i + 1:]:
            if same_timings(m, n):
                sys.exit(f"{refresh(m):.3f} and {refresh(n):.3f} Hz share timings: i915 "
                         "would pair them for seamless DRRS (VBT says seamless). "
                         "Give one a different vfp.")
    if len({wlr_mhz(m) for m in order}) != len(order):
        sys.exit("two modes have the same refresh in mHz; the compositor can't pick one")

    base[DESC[0]:DESC[0] + 18] = build_dtd(order[0])
    base[DESC[1]:DESC[1] + 18] = build_dtd(order[1])
    base[DESC[2]:DESC[2] + 18] = range_desc(order, a.vmin)
    # DESC[3], the product name, stays as shipped.
    ext = displayid_blocks(order[2:], preferred=order[0]) if len(order) > 2 else b""
    base[0x7E] = len(ext) // 128
    base[0x7F] = -sum(base[:127]) % 256
    out = bytes(base) + ext
    open(a.out, "wb").write(out)

    print(f"{a.out}: {len(out)} bytes (* = preferred)")
    print(f"{'':2}{'Hz':>9} {'mHz(wlr)':>8} {'HT':>5} {'VT':>5} {'pclk MHz':>9} {'link':>6} "
          f"{'line kHz':>8} {'vblank us':>9} {'vs stock':>8}  blank  H fp/sy/bp   V fp/sy/bp")
    for i, m in enumerate(order):
        ht, vt = totals(m)
        tag = "* " if i == 0 else "  "
        vbl = (vt - m["va"]) / line_khz(m) * 1000
        print(f"{tag}{refresh(m):9.4f} {wlr_mhz(m):8d} {ht:5d} {vt:5d} {m['pclk'] / 1000:9.2f} "
              f"{100 * m['pclk'] / a.max_pclk:5.1f}% {line_khz(m):8.3f} {vbl:9.0f} "
              f"{100 * (m['pclk'] / stock['pclk'] - 1):+7.1f}%  {m['blank']:5s}  "
              f"{m['hfp']:3d}/{m['hs']:2d}/{m['hbp']:3d}   {m['vfp']:3d}/{m['vs']:2d}/{m['vbp']:3d}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
