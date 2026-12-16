"""Stills and GIF loops for the Nexus page, picked from the capture desk's footage.

  python tools\\capture\\stills.py candidates [--slot hero]     cut candidates for every slot (or one) into out\\nexus\\
  python tools\\capture\\stills.py pick gif-archer 3            make candidate 3 the slot's final file
  python tools\\capture\\stills.py pick hero 5 --y 0.4          banners: where the crop sits (0 top .. 1 bottom)

Run it in the folder with the recordings (the capture desk's folder), or pass --dir. It reads the desk's log.json,
marks.json and edit_choices.json, and the slots from DirectPawnControl\\nexus\\page-v2\\media.json (--media).

For each slot it uses the take the desk has in the cut for the slot's shot (edit_choices.json, else the newest
kept take) inside its trims, so choosing and trimming a take on the desk chooses what the page gets.

  still / banner  frames spread over the take plus one just after each event CaptureGuide logged (big hits, skills,
                  switches, kills, the Delete-key marks). Full-size PNGs.
  gif             windows of the slot's length starting just before the busiest moments, as small MP4 previews.

out\\nexus\\pick.html shows every candidate with its number. "pick" writes the final file into
DirectPawnControl\\nexus\\page-v2\\media\\ (--to), sized for the page (stills JPEG, banners cropped and titled,
GIFs with a per-clip palette, shrunk until under the media.json limit), and records it in media.json as "file".
Upload it, put the address in the slot's "url", and tools\\nexus\\page.py build puts it on the page.

Nothing here touches a recording. Standard library only; ffmpeg and ffprobe on the PATH.
"""
import argparse, glob, html, json, os, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from spans import take_spans  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
MEDIA = os.path.join(ROOT, "DirectPawnControl", "nexus", "page-v2", "media.json")
EVENT_KINDS = ("hit", "skill", "switch", "kill", "climb", "revive", "coop", "mark", "cue")
FONTS = [r"C:\Windows\Fonts\segoeuib.ttf", r"C:\Windows\Fonts\arialbd.ttf",
         "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/System/Library/Fonts/Helvetica.ttc"]


def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stderr[-1500:] + "\n")
        raise SystemExit("ffmpeg failed: " + " ".join(cmd[:8]) + " ...")


def read(path, default=None):
    try:
        return json.load(open(path, encoding="utf-8"))
    except (OSError, ValueError):
        return default


def chosen_takes(d):
    """{shot id: (take index, parts)}: the desk's choice for each shot (as cut.py picks it), trims applied."""
    log, marks = read(os.path.join(d, "log.json"), {}), read(os.path.join(d, "marks.json"), [])
    choices = (read(os.path.join(d, "edit_choices.json"), {}) or {}).get("shots", {})
    spans = take_spans(log, marks)
    kept, found = {}, {}
    for i, t in enumerate(log.get("takes", [])):
        if t.get("verdict") == "keep":
            kept[t["shot"]] = i
            if spans[i]:
                found[t["shot"]] = i
    kept.update(found)
    for sid, c in choices.items():
        if not c.get("auto") and isinstance(c.get("take_index"), int) and 0 <= c["take_index"] < len(spans):
            kept[sid] = c["take_index"]
    out = {}
    for sid, i in kept.items():
        sp = spans[i]
        if not sp:
            continue
        c = choices.get(sid, {})
        tr = (c.get("trims") or {}).get(str(i)) or {} if isinstance(c.get("trims"), dict) else {}
        tin, tout = float(tr.get("in") or 0), float(tr.get("out") or 0)
        parts = [list(p) for p in sp]
        parts[0][1] += max(0.0, tin)
        parts[-1][2] -= max(0.0, tout)
        if all(p[2] - p[1] > 0.1 for p in parts):
            out[sid] = (i, parts, log["takes"][i], tin)
    return out


def at(parts, t):
    """(file, seconds in that file) for t seconds into the (trimmed) take."""
    for f, t0, t1 in parts:
        if t <= t1 - t0:
            return f, t0 + t
        t -= t1 - t0
    f, t0, t1 = parts[-1]
    return f, t1 - 0.05


def length(parts):
    return sum(p[2] - p[1] for p in parts)


def moments(take, tin, dur):
    """Event times in trimmed-take seconds, busiest first (events within 2 s of each other add up)."""
    ev = [e for e in take.get("events", []) if e.get("k") in EVENT_KINDS]
    ts = [float(e["t"]) - tin for e in ev if 0 <= float(e["t"]) - tin <= dur]
    score = sorted(((sum(1 for u in ts if 0 <= u - t <= 2.0) + (2 if any(e.get("k") == "mark" and abs(float(e["t"]) - tin - t) < .05 for e in ev) else 0), t)
                    for t in ts), reverse=True)
    picked = []
    for _, t in score:
        if all(abs(t - p) > 1.5 for p in picked):
            picked.append(t)
    return picked, ev


def candidates(a, media):
    takes = chosen_takes(a.dir)
    root = os.path.join(a.dir, "out", "nexus")
    os.makedirs(root, exist_ok=True)
    rows = []
    for s in media["slots"]:
        if a.slot and s["id"] != a.slot:
            continue
        if s.get("kind") not in ("still", "banner", "gif"):
            continue
        sd = os.path.join(root, s["id"])
        if s["shot"] not in takes:
            rows.append((s, None, f"no take for shot {s['shot']} yet (shoot it, or keep a take on the desk)"))
            continue
        i, parts, take, tin = takes[s["shot"]]
        shutil.rmtree(sd, ignore_errors=True)
        os.makedirs(sd)
        dur = length(parts)
        busy, ev = moments(take, tin, dur)
        cands = []
        if s["kind"] in ("still", "banner"):
            even = [dur * (k + 0.5) / a.spread for k in range(a.spread)]
            times = sorted(set(round(t, 2) for t in [b + 0.25 for b in busy][: a.events] + even if t < dur))
            for n, t in enumerate(times, 1):
                f, ft = at(parts, t)
                dst = os.path.join(sd, f"{n:02d}.png")
                run(["ffmpeg", "-y", "-v", "error", "-ss", f"{ft:.3f}", "-i", f, "-frames:v", "1", dst])
                cands.append({"n": n, "t": round(t, 2), "file": os.path.relpath(dst, root)})
        else:
            secs = float(s.get("secs", 4))
            starts = [max(0.0, b - 0.8) for b in busy][: a.events]
            starts += [k * (dur - secs) / max(1, a.windows - 1) for k in range(a.windows)] if dur > secs else [0.0]
            uniq = []
            for t in starts:
                if t + secs <= dur + 0.01 and all(abs(t - u) > 1.0 for u in uniq):
                    uniq.append(round(t, 2))
            for n, t in enumerate(uniq, 1):
                f, ft = at(parts, t)
                dst = os.path.join(sd, f"{n:02d}.mp4")
                run(["ffmpeg", "-y", "-v", "error", "-ss", f"{ft:.3f}", "-i", f, "-t", f"{secs:.2f}", "-an",
                     "-vf", "scale=-2:360", "-c:v", "libx264", "-preset", "veryfast", "-crf", "26", "-pix_fmt", "yuv420p", dst])
                cands.append({"n": n, "t": t, "secs": secs, "file": os.path.relpath(dst, root)})
        json.dump({"slot": s["id"], "shot": s["shot"], "take_index": i, "parts": parts, "candidates": cands,
                   "events": ev}, open(os.path.join(sd, "candidates.json"), "w"), indent=1)
        rows.append((s, cands, f"take {take.get('take')} of {s['shot']}, {dur:.1f} s, {len(cands)} candidates"))
        print(f"{s['id']:15} {rows[-1][2]}")
    write_pick_page(root, media, rows)
    print("open:", os.path.join(root, "pick.html"))


def write_pick_page(root, media, rows):
    parts = []
    for s, cands, note in rows:
        cur = f" · picked: {html.escape(s['file'])}" if s.get("file") else ""
        parts.append(f"<section><h2>{html.escape(s['id'])} <small>{html.escape(s['kind'])} · {html.escape(note)}{cur}</small></h2>"
                     f"<p>{html.escape(s.get('want', ''))}</p><div class=g>")
        for c in cands or []:
            src = html.escape(c["file"].replace(os.sep, "/"))
            media_el = (f'<video src="{src}" muted loop autoplay playsinline></video>' if src.endswith(".mp4")
                        else f'<a href="{src}"><img src="{src}" loading="lazy"></a>')
            parts.append(f'<figure>{media_el}<figcaption><b>{c["n"]}</b> at {c["t"]} s · '
                         f'<code>stills.py pick {html.escape(s["id"])} {c["n"]}</code></figcaption></figure>')
        parts.append("</div></section>")
    css = ("body{background:#111;color:#ddd;font:14px Segoe UI,Arial,sans-serif;margin:20px}h2{color:#d98f40;font-size:17px}"
           "small{color:#999;font-weight:normal}.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(320px,1fr));gap:10px}"
           "figure{margin:0;background:#1b1b1f;padding:6px}img,video{width:100%;display:block}code{color:#9cf}")
    open(os.path.join(root, "pick.html"), "w", encoding="utf-8").write(
        f"<!DOCTYPE html><meta charset=utf-8><title>Pick Nexus media</title><style>{css}</style>"
        f"<h1>Nexus page media: candidates</h1><p>Pick one per slot with the command under it.</p>{''.join(parts)}")


def font_arg(out_dir):
    src = next((f for f in FONTS if os.path.isfile(f)), None)
    if not src:
        return None
    dst = os.path.join(out_dir, "_font" + os.path.splitext(src)[1])
    shutil.copyfile(src, dst)
    rel = os.path.relpath(dst).replace("\\", "/")
    return rel.replace(":", "\\:")


def pick(a, media):
    slot = next((s for s in media["slots"] if s["id"] == a.slot), None)
    if not slot:
        raise SystemExit(f"no slot {a.slot} in media.json")
    sd = os.path.join(a.dir, "out", "nexus", slot["id"])
    info = read(os.path.join(sd, "candidates.json"))
    if not info:
        raise SystemExit("no candidates for this slot yet: run 'stills.py candidates' first")
    c = next((c for c in info["candidates"] if c["n"] == a.n), None)
    if not c:
        raise SystemExit(f"no candidate {a.n}")
    lim = media.get("limits", {})
    width = int(lim.get("width", 1000))
    os.makedirs(a.to, exist_ok=True)
    f, ft = at(info["parts"], c["t"])
    if slot["kind"] == "still":
        dst = os.path.join(a.to, slot["id"] + ".jpg")
        q = 3
        while True:
            run(["ffmpeg", "-y", "-v", "error", "-ss", f"{ft:.3f}", "-i", f, "-frames:v", "1",
                 "-vf", f"scale={max(width, 1280)}:-2:flags=lanczos", "-q:v", str(q), dst])
            if os.path.getsize(dst) <= lim.get("still_max_kb", 900) * 1024 or q >= 12:
                break
            q += 2
    elif slot["kind"] == "banner":
        dst = os.path.join(a.to, slot["id"] + ".jpg")
        w, h = int(slot.get("w", 1600)), int(slot.get("h", 360))
        vf = (f"scale={w}:-2:flags=lanczos,crop={w}:{h}:0:(ih-{h})*{a.y:.3f},"
              f"drawbox=x=0:y=0:w=iw:h=ih:color=black@0.18:t=fill")
        if slot.get("title"):
            fnt = font_arg(a.to)
            txt = slot["title"].replace("\\", "\\\\").replace(":", "\\:").replace("'", "’")
            vf += (f",drawtext=fontfile={fnt}:text='{txt}':fontcolor=white:fontsize=h*0.24:"
                   f"shadowcolor=black@0.8:shadowx=3:shadowy=3:x=(w-text_w)/2:y=(h-text_h)/2") if fnt else ""
        run(["ffmpeg", "-y", "-v", "error", "-ss", f"{ft:.3f}", "-i", f, "-frames:v", "1", "-vf", vf, "-q:v", "3", dst])
        for junk in glob.glob(os.path.join(a.to, "_font.*")):
            os.remove(junk)
    else:
        dst = os.path.join(a.to, slot["id"] + ".gif")
        secs = float(c.get("secs", slot.get("secs", 4)))
        max_b = float(lim.get("gif_max_mb", 8)) * 1024 * 1024
        for w, fps, colors in ((width, 20, 192), (width, 15, 160), (800, 15, 128), (720, 12, 128), (640, 12, 96)):
            pal = (f"fps={fps},scale={w}:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors={colors}:stats_mode=diff[p];"
                   f"[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle")
            run(["ffmpeg", "-y", "-v", "error", "-ss", f"{ft:.3f}", "-t", f"{secs:.2f}", "-i", f, "-an",
                 "-filter_complex", pal, "-loop", "0", dst])
            if os.path.getsize(dst) <= max_b:
                break
        # an MP4 of the same loop too: smaller, for the public repo / a showcase site
        run(["ffmpeg", "-y", "-v", "error", "-ss", f"{ft:.3f}", "-t", f"{secs:.2f}", "-i", f, "-an",
             "-vf", f"scale={width}:-2", "-c:v", "libx264", "-crf", "23", "-pix_fmt", "yuv420p",
             os.path.join(a.to, slot["id"] + ".mp4")])
    slot["file"] = os.path.basename(dst)
    slot["picked"] = {"shot": info["shot"], "take_index": info["take_index"], "t": c["t"]}
    slot.pop("url", None)  # a new file needs uploading again
    json.dump(media, open(a.media, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    print(f"{slot['id']}: {dst} ({os.path.getsize(dst) // 1024} KB). Upload it and put its address in media.json 'url'.")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="what", required=True)
    c = sub.add_parser("candidates")
    c.add_argument("--slot")
    c.add_argument("--spread", type=int, default=10, help="stills: evenly spread frames per take")
    c.add_argument("--events", type=int, default=8, help="how many of the busiest moments to add")
    c.add_argument("--windows", type=int, default=4, help="GIFs: evenly spread windows per take")
    p = sub.add_parser("pick")
    p.add_argument("slot")
    p.add_argument("n", type=int)
    p.add_argument("--y", type=float, default=0.5, help="banners: crop position, 0 top .. 1 bottom")
    for x in (c, p):
        x.add_argument("--dir", default=".", help="the capture desk folder (recordings, log.json, marks.json)")
        x.add_argument("--media", default=MEDIA)
        x.add_argument("--to", help="where picked files go (default: media\\ beside media.json)")
    a = ap.parse_args()
    a.to = a.to or os.path.join(os.path.dirname(os.path.abspath(a.media)), "media")
    media = read(a.media)
    if not media:
        raise SystemExit(f"cannot read {a.media}")
    (candidates if a.what == "candidates" else pick)(a, media)


if __name__ == "__main__":
    sys.exit(main())
