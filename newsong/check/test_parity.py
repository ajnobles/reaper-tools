"""
test_parity.py - check that newsong.py and cli.ts still do the same thing.

    py newsong\\check\\test_parity.py           made-up templates
    py newsong\\check\\test_parity.py --real    also your own templates (from config.json; read only)

Runs both commands on the same input in a temporary folder, then compares the projects byte
for byte, the notes they print, and which inputs they refuse. Reaper is never opened.
"""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent  # the newsong folder, one up

# Includes a path with regex-special text, a byte that isn't valid UTF-8, a Unicode line
# separator and blank lines, which are easy to get wrong in one language but not the other.
FULL = b"""<REAPER_PROJECT 0.1
  RENDER_FILE "C:\\Old Song\\$& $1 \xff.wav"

  RENDER_PATTERN old
  TEMPO 120 4 4 0
  <METRONOME 6 2
    VOL 0.25 0.125
    MULT 2
  >

  MARKER 1 4 "Intro \xe2\x80\xa8 x" 0
  MARKER 2 7.33333333333333 "" 0
  <SOURCE CLICK
    BPM 120
    BPI 4 4
  >
>
"""
TEMPLATES = {
    "Full": FULL,
    "FullCRLF": FULL.replace(b"\n", b"\r\n"),
    "TempoPoints": FULL.replace(b"  <SOURCE", b"  <TEMPOENVEX\n    PT 0 120 0\n  >\n  <SOURCE"),
    "NoRender": b"  TEMPO 97.5 3 4\n",
    "NoTempo": b"<REAPER_PROJECT 0.1\n>\n",
    "Excluded": FULL,
}
# 72.03125 and 100.0625 are exact rounding ties, where Python and JavaScript differ
EDITS = [[], ["--tempo", "72", "--timesig", "6/8"], ["--tempo", "72.03125"],
         ["--tempo", "100.0625"], ["--tempo", "133.33333333"], ["--tempo", "20"],
         ["--tempo", "900"], ["--timesig", "7/8"], ["--timesig", "3/1"], ["--timesig", "5/16"]]
# Song names that every OS allows, then ones some OS refuses. A name can be 251 characters
# (255 with ".RPP"), and "é" counts as 2 on macOS and Linux; ["x" * 120] is too long for a
# full Windows path in the test's temporary folder.
NAMES = [["Song.Name"], ["Café ünïcode"], [".hidden"], ["con x"]]
REFUSED = [["a/b"], ["a:b"], ["a|b"], ["a\\b"], ['a"b'], ["tab\there"], [" x"], ["x "],
           ["x."], ["."], [".."], ["con.txt"], ["AUX"], ["lpt9"], ["x" * 120], ["x" * 252], ["é" * 126],
           [""], [], ["two", "names"],
           ["x", "--tempo", "19"], ["x", "--tempo", "901"], ["x", "--tempo", "nan"],
           ["x", "--timesig", "6"], ["x", "--timesig", "0/4"],
           ["x", "--template", "Missing"], ["x", "--template", "excluded"],
           ["--check", "--template", "Missing"], ["--check", "--template", "excluded"],
           ["--check", "--tempo", "19"]]
# --check reads the settings and creates nothing
CHECKS = [["--check"], ["--check", "--template", "NoRender"], ["--check", "ignored name"]]


def real_templates():
    cfg = json.loads((HERE / "config.json").read_text(encoding="utf-8"))
    return {f"Real {p.stem}": p.read_bytes() for p in Path(cfg["templates_dir"]).iterdir()
            if p.suffix.lower() == ".rpp"}


def run(command, songs, args):
    """Run one version; return (succeeded, notes, {file: bytes}) and clear up its output."""
    r = subprocess.run([*command, "--no-open", *args], capture_output=True,
                       encoding="utf-8", errors="replace")
    if "Traceback" in r.stderr or "\n    at " in r.stderr:
        sys.exit(f"Crashed on {args}:\n{r.stderr}")
    notes = [n.lower() for n in r.stdout.splitlines() if n.startswith(("Note:", "Ready:"))]
    files = {str(p.relative_to(songs)): p.read_bytes() for p in songs.rglob("*") if p.is_file()}
    shutil.rmtree(songs)
    songs.mkdir()
    return r.returncode == 0, notes, files


def main():
    node = shutil.which("node")
    if not node:
        sys.exit("Node.js isn't installed (or open a new terminal so it's found).")
    templates = {**TEMPLATES, **(real_templates() if "--real" in sys.argv[1:] else {})}

    cases = [(["Song é", "--template", t, *edit], t != "NoTempo")
             for t in templates if t != "Excluded" for edit in EDITS]
    cases += [(args, True) for args in NAMES]
    cases += [(args, True) for args in CHECKS]
    cases += [(args, False) for args in REFUSED]
    failures = 0

    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        (tmp / "templates").mkdir()
        for name, data in templates.items():
            (tmp / "templates" / f"{name}.RPP").write_bytes(data)

        # Copies, so each version reads a test config.json instead of the real one
        versions = {}
        for name, command in (("python", [sys.executable, "-B", "newsong.py"]),
                              ("ts", [node, "cli.ts"])):
            root = tmp / name
            shutil.copytree(HERE / name, root / name)
            (root / "songs").mkdir()
            (root / "config.json").write_text(json.dumps({
                "projects_root": str(root / "songs"), "templates_dir": str(tmp / "templates"),
                "default_template": "Full", "exclude_templates": ["Excluded"],
            }), encoding="utf-8")
            versions[name] = ([*command[:-1], str(root / name / command[-1])], root / "songs")

        for args, should_work in cases:
            py, ts = (run(*versions[v], args) for v in ("python", "ts"))
            problems = [what for what, a, b in zip(("accepted/refused", "notes", "project"), py, ts)
                        if a != b]
            if py[0] != should_work:
                problems.append(f"newsong.py should have {'worked' if should_work else 'refused'}")
            if "--check" in args and (py[2] or ts[2]):
                problems.append("--check created files")
            if problems:
                failures += 1
                print(f"DIFFERENT {args}: {', '.join(problems)}")

    if failures:
        sys.exit(f"{failures} of {len(cases)} cases differ.")
    print(f"All {len(cases)} cases match.")


if __name__ == "__main__":
    main()
