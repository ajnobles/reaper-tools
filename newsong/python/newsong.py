"""
newsong.py - start a new Reaper recording session from a template.

    py newsong.py "Song Name"
    py newsong.py "Song Name" --tempo 72 --timesig 6/8
    py newsong.py "Song Name" --template AcousticDemo --no-open

Creates <projects_root>\\<Song Name>\\<Song Name>.RPP from the template, sets tempo and
time signature, points the render at <Song Name>\\Render\\<Song Name>.wav, and opens it.
Settings live in newsong\\config.json, one folder up, shared with the TypeScript version.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

CONFIG = Path(__file__).resolve().parent.parent / "config.json"


def load_config():
    if not CONFIG.exists():
        sys.exit(f"Missing {CONFIG}")
    return json.loads(CONFIG.read_text(encoding="utf-8"))


def template_names(value):
    """exclude_templates as a list of names, tolerating "A" or "A, B" instead of ["A", "B"]."""
    if isinstance(value, str):
        value = value.split(",")
    if not isinstance(value, list):
        return []
    return [str(v).strip() for v in value if str(v).strip()]


WINDOWS_RESERVED = {"CON", "PRN", "AUX", "NUL",
                    *(f"COM{i}" for i in range(1, 10)), *(f"LPT{i}" for i in range(1, 10))}


def check_song_name(name):
    if not name.strip():
        sys.exit("Song name can't be empty.")
    if re.search(r'[<>:"/\\|?*\x00-\x1f]', name):
        sys.exit('Song name can\'t contain < > : " / \\ | ? * or tabs/control characters')
    if name != name.strip() or name.endswith("."):
        sys.exit("Song name can't start or end with a space, or end with a dot.")
    if name.split(".")[0].upper() in WINDOWS_RESERVED:
        sys.exit(f"{name!r} is a reserved name on Windows; pick another song name.")


def find_template(templates_dir, name, exclude=()):
    excluded = {e.lower() for e in exclude}
    if name.lower() in excluded:
        sys.exit(f"Template {name!r} isn't for new songs (exclude_templates in config.json).")
    have = [p for p in Path(templates_dir).iterdir()
            if p.suffix.lower() == ".rpp" and p.stem.lower() not in excluded]
    for p in have:
        if p.stem.lower() == name.lower():
            return p
    sys.exit(f"No template named {name!r}. Available: {', '.join(sorted(p.stem for p in have))}")


def set_tempo(text, bpm, num, den):
    """Change the project tempo/time signature and keep markers on the same bar and beat."""
    m = re.search(r"^(\s*)TEMPO (\S+) (\d+) (\d+)(.*)$", text, re.M)
    if not m:
        sys.exit("Template has no TEMPO line.")
    old_bpm, old_num, old_den = float(m[2]), int(m[3]), int(m[4])
    bpm = bpm or old_bpm
    num, den = num or old_num, den or old_den

    if re.search(r"<TEMPOENVEX[^>]*?\n\s*PT ", text):
        print("Note: the template has tempo-map points; only the base tempo was changed.")

    def fmt(x):
        return f"{x:g}"

    text = text[:m.start()] + f"{m[1]}TEMPO {fmt(bpm)} {num} {den}{m[5]}" + text[m.end():]

    # Quarter-note length of one bar, old and new (Reaper tempo is in quarter notes)
    old_bar = old_num * 4 / old_den * 60 / old_bpm
    new_bar = num * 4 / den * 60 / bpm

    def move_marker(mm):
        bars = float(mm[2]) / old_bar
        return f"{mm[1]}{bars * new_bar:.14g}{mm[3]}"

    if new_bar != old_bar:
        text = re.sub(r"^(\s*MARKER \d+ )([\d.]+)( .*)$", move_marker, text, flags=re.M)

    # Keep the template's click source in step too
    text = re.sub(r"^(\s*BPM )\S+", lambda x: f"{x[1]}{fmt(bpm)}", text, flags=re.M)
    text = re.sub(r"^(\s*BPI )\d+ \d+", lambda x: f"{x[1]}{num} {den}", text, flags=re.M)

    # The click ticks MULT times per beat (the metronome's setting, which the click item
    # follows). Keep the same tick note value, e.g. Demo's 8ths in 4/4 stay 8ths in 6/8.
    def set_mult(mm):
        mult = int(mm[3]) * old_den / den
        if mult != int(mult) or mult < 1:
            print(f"Note: click subdivision left at x{mm[3]}; set it in Reaper's metronome settings.")
            return mm[0]
        return f"{mm[1]}{mm[2]}{int(mult)}"

    if den != old_den:
        text = re.sub(r"^(\s*<METRONOME\b[^>]*?^\s*)(MULT )(\d+)", set_mult, text, count=1,
                      flags=re.M)
    return text


def set_render(text):
    """Render to <song folder>\\Render\\<project name>.wav instead of the template's old song."""
    nl = "\r\n" if "\r\n" in text else "\n"
    text = re.sub(r"^\s*RENDER_PATTERN .*\r?\n", "", text, flags=re.M)
    text, n = re.subn(r"^(\s*)RENDER_FILE [^\r\n]*",
                      lambda m: f'{m[1]}RENDER_FILE "Render"{nl}{m[1]}RENDER_PATTERN $project',
                      text, count=1, flags=re.M)
    if not n:
        print("Note: template has no render settings; set them in Reaper's Render dialog.")
    return text


def main():
    cfg = load_config()
    ap = argparse.ArgumentParser(description="Start a new Reaper recording session")
    ap.add_argument("song", help="song name, used for the folder and project")
    ap.add_argument("--template", default=cfg.get("default_template", "Demo"))
    ap.add_argument("--tempo", type=float, help="BPM (default: the template's)")
    ap.add_argument("--timesig", help="e.g. 4/4 or 6/8 (default: the template's)")
    ap.add_argument("--no-open", action="store_true", help="don't open Reaper")
    a = ap.parse_args()

    # Validate everything before touching any files
    check_song_name(a.song)
    if a.tempo is not None and not 20 <= a.tempo <= 900:  # also rejects nan
        sys.exit("--tempo must be between 20 and 900.")
    num = den = None
    if a.timesig:
        m = re.fullmatch(r"\s*(\d+)\s*/\s*(\d+)\s*", a.timesig)
        if not m:
            sys.exit("--timesig should look like 4/4 or 6/8")
        num, den = int(m[1]), int(m[2])
        if num == 0 or den == 0:
            sys.exit("--timesig can't have 0 on either side, e.g. 4/4 or 6/8")
    templates_dir = cfg.get("templates_dir")
    if not templates_dir:
        sys.exit(f'No templates folder set. Add "templates_dir" to {CONFIG}')
    if not Path(templates_dir).is_dir():
        sys.exit(f"Templates folder not found: {templates_dir}. "
                 f'Fix "templates_dir" in {CONFIG}')
    projects_root = cfg.get("projects_root")
    if not projects_root:
        sys.exit(f'No projects folder set. Add "projects_root" to {CONFIG}')
    if not Path(projects_root).is_dir():
        sys.exit(f"Projects folder not found: {projects_root}. "
                 f'Fix "projects_root" in {CONFIG} (or connect the drive)')
    reaper_exe = cfg.get("reaper_exe")
    if not a.no_open:
        if not reaper_exe:
            sys.exit(f'No Reaper path set. Add "reaper_exe" to {CONFIG}, or use --no-open')
        if not Path(reaper_exe).is_file():
            sys.exit(f"Reaper not found: {reaper_exe}. "
                     f'Fix "reaper_exe" in {CONFIG}, or use --no-open')

    folder = Path(projects_root) / a.song
    rpp = folder / f"{a.song}.RPP"
    if rpp.exists():
        sys.exit(f"Already exists: {rpp}")

    template = find_template(templates_dir, a.template, template_names(cfg.get("exclude_templates")))
    with open(template, encoding="utf-8", errors="surrogateescape", newline="") as f:
        text = f.read()
    text = set_render(set_tempo(text, a.tempo, num, den))

    folder.mkdir(parents=True, exist_ok=True)
    with open(rpp, "w", encoding="utf-8", errors="surrogateescape", newline="") as f:
        f.write(text)
    print(f"Created {rpp} from {template.name}")

    if not a.no_open:
        subprocess.Popen([reaper_exe, str(rpp)])


if __name__ == "__main__":
    main()
