/**
 * newsong.ts - the logic of newsong.py as plain functions, for the GUI app.
 *
 * Nothing here touches files or launches Reaper; the caller does that. Keep it in sync with
 * newsong.py: the same input must give byte-identical project text.
 *
 * Read and write .RPP files as latin1 (one character per byte) so every byte, including
 * line endings and any invalid UTF-8, survives unchanged.
 */

/** A problem to show the user (where newsong.py would exit with a message). */
export class NewSongError extends Error {}

export interface Edited {
  text: string;
  /** Things the user should know (where newsong.py would print "Note: ..."). */
  notes: string[];
}

export interface SongOptions {
  /** BPM; omit to keep the template's. */
  tempo?: number;
  /** e.g. "6/8"; omit to keep the template's. */
  timesig?: string;
}

export type Platform = "windows" | "mac" | "linux";

/**
 * A song folder may be opened from, or synced to, a computer running another OS, so names
 * are checked against all three unless told otherwise.
 */
export const PLATFORMS: Platform[] = ["windows", "mac", "linux"];
const PLATFORM_LABELS = { windows: "Windows", mac: "macOS", linux: "Linux" };

/**
 * Characters each OS refuses in a file or folder name. Control characters (tabs, newlines)
 * are refused everywhere and checked separately. macOS allows ":" but Finder shows it as "/".
 */
const FORBIDDEN_CHARS = { windows: '<>:"/\\|?*', mac: ":/", linux: "/" };

/** Device names Windows reserves, with or without an extension: CON, con.txt, ... */
const WINDOWS_RESERVED = new Set([
  "CON", "PRN", "AUX", "NUL",
  ..."123456789".split("").flatMap((i) => [`COM${i}`, `LPT${i}`]),
]);

/** Longest file name: 255 UTF-16 characters on Windows, 255 bytes of UTF-8 on macOS and Linux. */
const MAX_NAME_LENGTH = 255;

function nameLength(name: string, platform: Platform): number {
  if (platform === "windows") return name.length; // JavaScript strings are UTF-16
  return new TextEncoder().encode(name).length;
}

/** Throw unless name works as a folder and file name on every OS listed. */
export function checkSongName(name: string, platforms: Platform[] = PLATFORMS): void {
  if (!name.trim()) throw new NewSongError("Song name can't be empty.");
  if ([...name].some((c) => c.charCodeAt(0) < 32)) {
    throw new NewSongError("Song name can't contain tabs or other control characters.");
  }
  if (name !== name.trim()) {
    throw new NewSongError("Song name can't start or end with a space.");
  }
  if (name === "." || name === "..") throw new NewSongError("Song name can't be . or ..");
  for (const platform of platforms) {
    const label = PLATFORM_LABELS[platform];
    const bad = [...new Set(name)].filter((c) => FORBIDDEN_CHARS[platform].includes(c));
    if (bad.length) {
      throw new NewSongError(`Song name can't contain ${bad.join(" ")} on ${label}.`);
    }
    if (platform === "windows") {
      if (name.endsWith(".")) throw new NewSongError("Song name can't end with a dot on Windows.");
      if (WINDOWS_RESERVED.has(name.split(".")[0].toUpperCase())) {
        throw new NewSongError(`'${name}' is a reserved name on Windows; pick another song name.`);
      }
    }
    if (nameLength(`${name}.RPP`, platform) > MAX_NAME_LENGTH) {
      throw new NewSongError(`Song name is too long for ${label}.`);
    }
  }
}

/** Longest full path Windows programs can count on (260 including a hidden end marker). */
const MAX_PATH_LENGTH = 259;

/** Throw if a file path is too long for Windows. */
export function checkPathLength(path: string): void {
  if (nameLength(path, "windows") > MAX_PATH_LENGTH) {
    throw new NewSongError(
      `Song name is too long for this projects folder: ${path} would be over ` +
        `${MAX_PATH_LENGTH} characters, which Windows doesn't allow.`,
    );
  }
}

export function checkTempo(tempo: number): void {
  // Written this way round so NaN is rejected too
  if (!(tempo >= 20 && tempo <= 900)) {
    throw new NewSongError("Tempo must be between 20 and 900.");
  }
}

/** "6/8" -> [6, 8] */
export function parseTimesig(timesig: string): [num: number, den: number] {
  const parts = timesig.split("/");
  if (parts.length !== 2 || !parts.every((p) => isInt(p.trim()))) {
    throw new NewSongError("Time signature should look like 4/4 or 6/8");
  }
  const num = Number(parts[0]);
  const den = Number(parts[1]);
  if (num === 0 || den === 0) {
    throw new NewSongError("Time signature can't have 0 on either side, e.g. 4/4 or 6/8");
  }
  return [num, den];
}

/** exclude_templates as a list of names, tolerating "A" or "A, B" instead of ["A", "B"]. */
export function templateNames(value: unknown): string[] {
  const list = typeof value === "string" ? value.split(",") : value;
  if (!Array.isArray(list)) return [];
  return list.map((v) => String(v).trim()).filter((v) => v !== "");
}

/** Pick the template's file name out of the file names in the templates folder. */
export function findTemplate(
  fileNames: string[],
  name: string,
  exclude: string[] = [],
): string {
  const excluded = new Set(exclude.map((e) => e.toLowerCase()));
  const wanted = name.toLowerCase();
  if (excluded.has(wanted)) {
    throw new NewSongError(`Template '${name}' isn't for new songs (exclude_templates).`);
  }
  const stem = (file: string) => file.slice(0, -".rpp".length);
  const have = fileNames.filter(
    (f) =>
      f.length > ".rpp".length &&
      f.toLowerCase().endsWith(".rpp") &&
      !excluded.has(stem(f).toLowerCase()),
  );
  const found = have.find((f) => stem(f).toLowerCase() === wanted);
  if (found === undefined) {
    const available = have.map(stem).sort().join(", ");
    throw new NewSongError(`No template named '${name}'. Available: ${available}`);
  }
  return found;
}

/** Format like Python's f"{x:.{digits}g}", which is what newsong.py writes. */
export function formatG(x: number, digits = 6): string {
  let [mantissa, exponent] = x.toExponential(digits - 1).split("e");

  // On an exact tie JavaScript rounds up and Python rounds to even
  const [exact, exactExponent] = x.toExponential(100).split("e");
  const exactDigits = exact.replace(".", "");
  const rest = exactDigits.slice(digits); // the digits being rounded away
  const isTie = rest[0] === "5" && [...rest.slice(1)].every((d) => d === "0");
  if (isTie && Number(exactDigits[digits - 1]) % 2 === 0) {
    const kept = exactDigits.slice(0, digits);
    mantissa = `${kept[0]}.${kept.slice(1)}`;
    exponent = exactExponent;
  }

  // "1.500" -> "1.5", "2.000" -> "2"
  const trimZeros = (s: string) => {
    if (!s.includes(".")) return s;
    while (s.endsWith("0")) s = s.slice(0, -1);
    return s.endsWith(".") ? s.slice(0, -1) : s;
  };
  const exp = Number(exponent);
  if (exp < -4 || exp >= digits) {
    const sign = exp < 0 ? "-" : "+";
    return `${trimZeros(mantissa)}e${sign}${String(Math.abs(exp)).padStart(2, "0")}`;
  }
  // Place the decimal point by hand; the digits are already rounded
  const all = mantissa.replace(".", "");
  if (exp < 0) return trimZeros(`0.${"0".repeat(-exp - 1)}${all}`);
  return trimZeros(`${all.slice(0, exp + 1)}.${all.slice(exp + 1)}`);
}

/*
 * .RPP files are plain text: one setting per line, as space-separated words, e.g.
 *     TEMPO 120 4 4
 *     MARKER 1 4 "Intro" 0
 * Blocks open with a line like "<METRONOME 6 2" and close with a line of just ">".
 */

interface Line {
  indent: string;
  words: string[];
  ending: string;
}

/**
 * Split .RPP text into lines of words, keeping what's needed to put it back exactly:
 * "  BPM 120\r" -> { indent: "  ", words: ["BPM", "120"], ending: "\r" }.
 * Splitting on \n only, and keeping any \r, leaves LF and CRLF files as they were.
 */
function splitLines(text: string): Line[] {
  return text.split("\n").map((line) => {
    const ending = line.endsWith("\r") ? "\r" : "";
    const body = line.slice(0, line.length - ending.length);
    let i = 0;
    while (body[i] === " " || body[i] === "\t") i++;
    return { indent: body.slice(0, i), words: body.slice(i).split(" "), ending };
  });
}

function joinLines(lines: Line[]): string {
  return lines.map((l) => l.indent + l.words.join(" ") + l.ending).join("\n");
}

/** "120" -> true; "", "-1" and "1.5" -> false */
function isInt(word: string): boolean {
  return word !== "" && [...word].every((c) => c >= "0" && c <= "9");
}

/** "120", "72.5" or ".5" -> true; "1.2.3", "-1" and "1e3" -> false */
function isNumber(word: string): boolean {
  return isInt(word.replace(".", "")); // replaces the first dot only
}

/** Change the project tempo/time signature and keep markers on the same bar and beat. */
export function setTempo(text: string, tempo?: number, num?: number, den?: number): Edited {
  const lines = splitLines(text);
  const tempoWords = lines
    .map((l) => l.words)
    .find(
      (w) =>
        w.length >= 4 && w[0] === "TEMPO" && isNumber(w[1]) && isInt(w[2]) && isInt(w[3]),
    );
  if (!tempoWords) throw new NewSongError("Template has no TEMPO line.");
  const oldBpm = Number(tempoWords[1]);
  const oldNum = Number(tempoWords[2]);
  const oldDen = Number(tempoWords[3]);
  if (!(oldBpm > 0 && oldNum > 0 && oldDen > 0)) {
    throw new NewSongError("Template's TEMPO line isn't valid.");
  }
  const newBpm = tempo || oldBpm;
  const newNum = num || oldNum;
  const newDen = den || oldDen;
  const bpmText = formatG(newBpm);
  tempoWords.splice(1, 3, bpmText, String(newNum), String(newDen));

  // Length of one bar in seconds, old and new (Reaper tempo is in quarter notes).
  // Same order of operations as newsong.py, so the rounding matches.
  const oldBar = (((oldNum * 4) / oldDen) * 60) / oldBpm;
  const newBar = (((newNum * 4) / newDen) * 60) / newBpm;

  let tempoPoints = false;
  const notes: string[] = [];
  let block: string | null = null; // the <TEMPOENVEX or <METRONOME block we're in, if any
  let multDone = false;
  for (const { words } of lines) {
    const first = words[0];
    if (first === "<TEMPOENVEX" || first === "<METRONOME") {
      block = first;
    } else if (first === ">") {
      block = null;
    } else if (first === "PT" && block === "<TEMPOENVEX") {
      tempoPoints = true;
    } else if (
      first === "MARKER" && words.length >= 4 && isInt(words[1]) && isNumber(words[2])
    ) {
      // MARKER <id> <seconds> ...: keep it on the same bar
      if (newBar !== oldBar) words[2] = formatG((Number(words[2]) / oldBar) * newBar, 14);
    } else if (first === "BPM" && words.length >= 2 && words[1]) {
      words[1] = bpmText; // the click source's tempo
    } else if (first === "BPI" && words.length >= 3 && isInt(words[1]) && isInt(words[2])) {
      words.splice(1, 2, String(newNum), String(newDen)); // and its time signature
    } else if (
      first === "MULT" && block === "<METRONOME" && !multDone &&
      words.length >= 2 && isInt(words[1])
    ) {
      // The click ticks MULT times per beat (the metronome's setting, which the click
      // item follows). Keep the same tick note value, e.g. Demo's 8ths in 4/4 stay 8ths
      // in 6/8.
      multDone = true;
      if (newDen !== oldDen) {
        const mult = (Number(words[1]) * oldDen) / newDen;
        if (Number.isInteger(mult) && mult >= 1) {
          words[1] = String(mult);
        } else {
          notes.push(
            `Click subdivision left at x${words[1]}; set it in Reaper's metronome settings.`,
          );
        }
      }
    }
  }
  if (tempoPoints) {
    notes.unshift("The template has tempo-map points; only the base tempo was changed.");
  }
  return { text: joinLines(lines), notes };
}

/** Render to <song folder>/Render/<project name>.wav instead of the template's old song. */
export function setRender(text: string): Edited {
  const cr = text.includes("\r\n") ? "\r" : ""; // added lines get the file's line ending
  const lines: Line[] = [];
  let found = false;
  for (const line of splitLines(text)) {
    const { indent, words, ending } = line;
    if (words[0] === "RENDER_PATTERN" && words.length >= 2) continue; // replaced below
    if (words[0] === "RENDER_FILE" && words.length >= 2 && !found) {
      found = true;
      lines.push({ indent, words: ["RENDER_FILE", '"Render"'], ending: cr });
      lines.push({ indent, words: ["RENDER_PATTERN", "$project"], ending });
    } else {
      lines.push(line);
    }
  }
  const notes = found
    ? []
    : ["Template has no render settings; set them in Reaper's Render dialog."];
  return { text: joinLines(lines), notes };
}

/** Turn a template's text into a new song's project text. */
export function newSongText(template: string, options: SongOptions = {}): Edited {
  if (options.tempo !== undefined) checkTempo(options.tempo);
  const [num, den] = options.timesig ? parseTimesig(options.timesig) : [];
  const tempo = setTempo(template, options.tempo, num, den);
  const render = setRender(tempo.text);
  return { text: render.text, notes: [...tempo.notes, ...render.notes] };
}
