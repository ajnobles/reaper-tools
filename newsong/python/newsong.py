"""
newsong.py - start a new Reaper recording session from a template.

    py newsong.py "Song Name"
    py newsong.py "Song Name" --tempo 72 --timesig 6/8
    py newsong.py "Song Name" --template AcousticDemo --no-open
    py newsong.py --check        only check config.json and its paths (check.ps1 / check.sh
                                 also check that Python or Node.js is installed)

Creates <projects_root>\\<Song Name>\\<Song Name>.RPP from the template, sets tempo and
time signature, points the render at <Song Name>\\Render\\<Song Name>.wav, and opens it.
Settings live in newsong\\config.json, one folder up, shared with the TypeScript version.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

CONFIG = Path(__file__).resolve().parent.parent / "config.json"


def load_config():
    if not CONFIG.exists():
        sys.exit(f"Missing {CONFIG}. Copy config.example.json to config.json and fill in "
                 "your paths.")
    try:
        return json.loads(CONFIG.read_text(encoding="utf-8"))
    except ValueError as e:
        sys.exit(f"{CONFIG} isn't valid JSON: {e}")


def template_names(value):
    """exclude_templates as a list of names, tolerating "A" or "A, B" instead of ["A", "B"]."""
    if isinstance(value, str):
        value = value.split(",")
    if not isinstance(value, list):
        return []
    return [str(v).strip() for v in value if str(v).strip()]


# A song folder may be opened from, or synced to, a computer running another OS, so
# names are checked against all three unless told otherwise.
PLATFORMS = ("windows", "mac", "linux")
PLATFORM_LABELS = {"windows": "Windows", "mac": "macOS", "linux": "Linux"}

# Characters each OS refuses in a file or folder name. Control characters (tabs, newlines)
# are refused everywhere and checked separately. macOS allows ":" but Finder shows it as "/".
FORBIDDEN_CHARS = {"windows": '<>:"/\\|?*', "mac": ":/", "linux": "/"}

# Device names Windows reserves, with or without an extension: CON, con.txt, ...
WINDOWS_RESERVED = {"CON", "PRN", "AUX", "NUL",
                    *(f"COM{i}" for i in range(1, 10)), *(f"LPT{i}" for i in range(1, 10))}

# Longest file name: 255 UTF-16 characters on Windows, 255 bytes of UTF-8 on macOS and Linux
MAX_NAME_LENGTH = 255


def name_length(name, platform):
    if platform == "windows":
        return len(name.encode("utf-16-le", "surrogatepass")) // 2
    return len(name.encode("utf-8", "surrogatepass"))


def check_song_name(name, platforms=PLATFORMS):
    """Exit with a message unless name works as a folder and file name on every OS listed."""
    if not name.strip():
        sys.exit("Song name can't be empty.")
    if any(ord(c) < 32 for c in name):
        sys.exit("Song name can't contain tabs or other control characters.")
    if name != name.strip():
        sys.exit("Song name can't start or end with a space.")
    if name in (".", ".."):
        sys.exit("Song name can't be . or ..")
    for platform in platforms:
        label = PLATFORM_LABELS[platform]
        bad = [c for c in dict.fromkeys(name) if c in FORBIDDEN_CHARS[platform]]
        if bad:
            sys.exit(f"Song name can't contain {' '.join(bad)} on {label}.")
        if platform == "windows":
            if name.endswith("."):
                sys.exit("Song name can't end with a dot on Windows.")
            if name.split(".")[0].upper() in WINDOWS_RESERVED:
                sys.exit(f"{name!r} is a reserved name on Windows; pick another song name.")
        if name_length(f"{name}.RPP", platform) > MAX_NAME_LENGTH:
            sys.exit(f"Song name is too long for {label}.")


# Longest full path Windows programs can count on (260 including a hidden end marker)
MAX_PATH_LENGTH = 259


def check_path_length(path):
    """Exit with a message if a file path is too long for Windows."""
    if name_length(str(path), "windows") > MAX_PATH_LENGTH:
        sys.exit(f"Song name is too long for this projects folder: {path} would be over "
                 f"{MAX_PATH_LENGTH} characters, which Windows doesn't allow.")


def parse_timesig(timesig):
    """'6/8' -> (6, 8)."""
    parts = timesig.split("/")
    if len(parts) != 2 or not all(is_int(p.strip()) for p in parts):
        sys.exit("--timesig should look like 4/4 or 6/8")
    num, den = int(parts[0]), int(parts[1])
    if num == 0 or den == 0:
        sys.exit("--timesig can't have 0 on either side, e.g. 4/4 or 6/8")
    return num, den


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


# .RPP files are plain text: one setting per line, as space-separated words, e.g.
#     TEMPO 120 4 4
#     MARKER 1 4 "Intro" 0
# Blocks open with a line like "<METRONOME 6 2" and close with a line of just ">".

def split_lines(text):
    """Split .RPP text into lines of words, keeping what's needed to put it back exactly.

    Each line becomes [indent, words, ending]: '  BPM 120\\r' -> ['  ', ['BPM', '120'], '\\r'].
    Splitting on \\n only, and keeping any \\r, leaves LF and CRLF files as they were.
    """
    lines = []
    for line in text.split("\n"):
        ending = "\r" if line.endswith("\r") else ""
        body = line[:len(line) - len(ending)]
        rest = body.lstrip(" \t")
        lines.append([body[:len(body) - len(rest)], rest.split(" "), ending])
    return lines


def join_lines(lines):
    return "\n".join(indent + " ".join(words) + ending for indent, words, ending in lines)


def is_int(word):
    """'120' -> True; '', '-1' and '1.5' -> False."""
    return word.isascii() and word.isdigit()


def is_number(word):
    """'120', '72.5' or '.5' -> True; '1.2.3', '-1' and '1e3' -> False."""
    return is_int(word.replace(".", "", 1))


def set_tempo(text, bpm, num, den):
    """Change the project tempo/time signature and keep markers on the same bar and beat."""
    lines = split_lines(text)
    tempo = next((words for _, words, _ in lines
                  if len(words) >= 4 and words[0] == "TEMPO" and is_number(words[1])
                  and is_int(words[2]) and is_int(words[3])), None)
    if tempo is None:
        sys.exit("Template has no TEMPO line.")
    old_bpm, old_num, old_den = float(tempo[1]), int(tempo[2]), int(tempo[3])
    if not (old_bpm > 0 and old_num > 0 and old_den > 0):
        sys.exit("Template's TEMPO line isn't valid.")
    bpm = bpm or old_bpm
    num, den = num or old_num, den or old_den
    tempo[1:4] = [f"{bpm:g}", str(num), str(den)]

    # Length of one bar in seconds, old and new (Reaper tempo is in quarter notes)
    old_bar = old_num * 4 / old_den * 60 / old_bpm
    new_bar = num * 4 / den * 60 / bpm

    tempo_points = False
    notes = []
    block = None  # the <TEMPOENVEX or <METRONOME block we're in, if any
    mult_done = False
    for _, words, _ in lines:
        first = words[0]
        if first in ("<TEMPOENVEX", "<METRONOME"):
            block = first
        elif first == ">":
            block = None
        elif first == "PT" and block == "<TEMPOENVEX":
            tempo_points = True
        elif first == "MARKER" and len(words) >= 4 and is_int(words[1]) and is_number(words[2]):
            # MARKER <id> <seconds> ...: keep it on the same bar
            if new_bar != old_bar:
                words[2] = f"{float(words[2]) / old_bar * new_bar:.14g}"
        elif first == "BPM" and len(words) >= 2 and words[1]:
            words[1] = f"{bpm:g}"  # the click source's tempo
        elif first == "BPI" and len(words) >= 3 and is_int(words[1]) and is_int(words[2]):
            words[1:3] = [str(num), str(den)]  # and its time signature
        elif (first == "MULT" and block == "<METRONOME" and not mult_done
              and len(words) >= 2 and is_int(words[1])):
            # The click ticks MULT times per beat (the metronome's setting, which the click
            # item follows). Keep the same tick note value, e.g. Demo's 8ths in 4/4 stay 8ths
            # in 6/8.
            mult_done = True
            if den != old_den:
                mult = int(words[1]) * old_den / den
                if mult == int(mult) and mult >= 1:
                    words[1] = str(int(mult))
                else:
                    notes.append(f"Note: click subdivision left at x{words[1]}; "
                                 "set it in Reaper's metronome settings.")
    if tempo_points:
        print("Note: the template has tempo-map points; only the base tempo was changed.")
    for note in notes:
        print(note)
    return join_lines(lines)


def set_render(text):
    """Render to <song folder>\\Render\\<project name>.wav instead of the template's old song."""
    cr = "\r" if "\r\n" in text else ""  # added lines get the file's line ending
    lines = []
    found = False
    for indent, words, ending in split_lines(text):
        if words[0] == "RENDER_PATTERN" and len(words) >= 2:
            continue  # replaced below
        if words[0] == "RENDER_FILE" and len(words) >= 2 and not found:
            found = True
            lines.append([indent, ["RENDER_FILE", '"Render"'], cr])
            lines.append([indent, ["RENDER_PATTERN", "$project"], ending])
        else:
            lines.append([indent, words, ending])
    if not found:
        print("Note: template has no render settings; set them in Reaper's Render dialog.")
    return join_lines(lines)


def main():
    cfg = load_config()
    ap = argparse.ArgumentParser(description="Start a new Reaper recording session")
    ap.add_argument("song", nargs="?", help="song name, used for the folder and project")
    ap.add_argument("--template", default=cfg.get("default_template", "Demo"))
    ap.add_argument("--tempo", type=float, help="BPM (default: the template's)")
    ap.add_argument("--timesig", help="e.g. 4/4 or 6/8 (default: the template's)")
    ap.add_argument("--no-open", action="store_true", help="don't open Reaper")
    ap.add_argument("--check", action="store_true",
                    help="only check config.json and its paths; creates nothing")
    a = ap.parse_args()

    # Validate everything before touching any files
    if not a.check:
        if a.song is None:
            ap.error("give one song name (in quotes if it has spaces)")
        check_song_name(a.song)
    if a.tempo is not None and not 20 <= a.tempo <= 900:  # also rejects nan
        sys.exit("--tempo must be between 20 and 900.")
    num, den = parse_timesig(a.timesig) if a.timesig else (None, None)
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

    exclude = template_names(cfg.get("exclude_templates"))
    if a.check:
        template = find_template(templates_dir, a.template, exclude)
        print(f"Ready: config.json is fine, and new songs will start from {template.name}.")
        return

    folder = Path(projects_root) / a.song
    rpp = folder / f"{a.song}.RPP"
    check_path_length(folder / "Render" / f"{a.song}.wav")  # the longest path the song gets
    if rpp.exists():
        sys.exit(f"Already exists: {rpp}")

    template = find_template(templates_dir, a.template, exclude)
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
