/**
 * newsong.ts - the logic of newsong.py as plain functions, for the GUI app.
 *
 * Nothing here touches files or launches Reaper; the caller does that. Keep it in sync with
 * newsong.py: the same input must give byte-identical project text.
 *
 * Read and write .RPP files as latin1 (one character per byte) so every byte, including
 * line endings and any invalid UTF-8, survives unchanged.
 *
 * Regex note: JavaScript's ^, $ and . treat \r as a line break and Python's don't, which
 * would corrupt CRLF files. So the patterns below spell out Python's meaning:
 *   (?<![^\n])  start of line      (?![^\n])  end of line      [^\n]  any character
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

const WINDOWS_RESERVED = /^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$/i;

export function checkSongName(name: string): void {
  if (!name.trim()) throw new NewSongError("Song name can't be empty.");
  if (/[<>:"/\\|?*\x00-\x1f]/.test(name)) {
    throw new NewSongError(
      'Song name can\'t contain < > : " / \\ | ? * or tabs/control characters',
    );
  }
  if (name !== name.trim() || name.endsWith(".")) {
    throw new NewSongError("Song name can't start or end with a space, or end with a dot.");
  }
  if (WINDOWS_RESERVED.test(name.split(".")[0])) {
    throw new NewSongError(`'${name}' is a reserved name on Windows; pick another song name.`);
  }
}

export function checkTempo(tempo: number): void {
  // Written this way round so NaN is rejected too
  if (!(tempo >= 20 && tempo <= 900)) {
    throw new NewSongError("Tempo must be between 20 and 900.");
  }
}

export function parseTimesig(timesig: string): [num: number, den: number] {
  const m = /^\s*(\d+)\s*\/\s*(\d+)\s*$/.exec(timesig);
  if (!m) throw new NewSongError("Time signature should look like 4/4 or 6/8");
  const num = Number(m[1]);
  const den = Number(m[2]);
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
    (f) => /.\.rpp$/i.test(f) && !excluded.has(stem(f).toLowerCase()),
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
  if (/^50*$/.test(exactDigits.slice(digits)) && Number(exactDigits[digits - 1]) % 2 === 0) {
    const kept = exactDigits.slice(0, digits);
    mantissa = `${kept[0]}.${kept.slice(1)}`;
    exponent = exactExponent;
  }

  const trimZeros = (s: string) => (s.includes(".") ? s.replace(/\.?0*$/, "") : s);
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

/** Change the project tempo/time signature and keep markers on the same bar and beat. */
export function setTempo(text: string, tempo?: number, num?: number, den?: number): Edited {
  const notes: string[] = [];
  const m = /(?<![^\n])(\s*)TEMPO (\S+) (\d+) (\d+)([^\n]*)/.exec(text);
  if (!m) throw new NewSongError("Template has no TEMPO line.");
  const oldBpm = Number(m[2]);
  const oldNum = Number(m[3]);
  const oldDen = Number(m[4]);
  if (!(oldBpm > 0 && oldNum > 0 && oldDen > 0)) {
    throw new NewSongError("Template's TEMPO line isn't valid.");
  }
  const newBpm = tempo || oldBpm;
  const newNum = num || oldNum;
  const newDen = den || oldDen;

  if (/<TEMPOENVEX[^>]*?\n\s*PT /.test(text)) {
    notes.push("The template has tempo-map points; only the base tempo was changed.");
  }

  const bpmText = formatG(newBpm);
  text =
    text.slice(0, m.index) +
    `${m[1]}TEMPO ${bpmText} ${newNum} ${newDen}${m[5]}` +
    text.slice(m.index + m[0].length);

  // Length of one bar in seconds, old and new (Reaper tempo is in quarter notes).
  // Same order of operations as newsong.py, so the rounding matches.
  const oldBar = (((oldNum * 4) / oldDen) * 60) / oldBpm;
  const newBar = (((newNum * 4) / newDen) * 60) / newBpm;
  if (newBar !== oldBar) {
    text = text.replace(
      /(?<![^\n])(\s*MARKER \d+ )([\d.]+)( [^\n]*)/g,
      (_line, before: string, position: string, after: string) =>
        `${before}${formatG((Number(position) / oldBar) * newBar, 14)}${after}`,
    );
  }

  // Keep the template's click source in step too
  text = text.replace(
    /(?<![^\n])(\s*BPM )\S+/g,
    (_line, before: string) => `${before}${bpmText}`,
  );
  text = text.replace(
    /(?<![^\n])(\s*BPI )\d+ \d+/g,
    (_line, before: string) => `${before}${newNum} ${newDen}`,
  );

  // The click ticks MULT times per beat (the metronome's setting, which the click item
  // follows). Keep the same tick note value, e.g. Demo's 8ths in 4/4 stay 8ths in 6/8.
  if (newDen !== oldDen) {
    text = text.replace(
      /(?<![^\n])(\s*<METRONOME\b[^>]*?(?<![^\n])\s*MULT )(\d+)/,
      (whole, before: string, oldMult: string) => {
        const mult = (Number(oldMult) * oldDen) / newDen;
        if (!Number.isInteger(mult) || mult < 1) {
          notes.push(
            `Click subdivision left at x${oldMult}; set it in Reaper's metronome settings.`,
          );
          return whole;
        }
        return `${before}${mult}`;
      },
    );
  }
  return { text, notes };
}

/** Render to <song folder>/Render/<project name>.wav instead of the template's old song. */
export function setRender(text: string): Edited {
  const nl = text.includes("\r\n") ? "\r\n" : "\n";
  text = text.replace(/(?<![^\n])\s*RENDER_PATTERN [^\n]*\n/g, "");
  let found = false;
  text = text.replace(
    /(?<![^\n])(\s*)RENDER_FILE [^\r\n]*/,
    (_line, indent: string) => {
      found = true;
      return `${indent}RENDER_FILE "Render"${nl}${indent}RENDER_PATTERN $project`;
    },
  );
  const notes = found
    ? []
    : ["Template has no render settings; set them in Reaper's Render dialog."];
  return { text, notes };
}

/** Turn a template's text into a new song's project text. */
export function newSongText(template: string, options: SongOptions = {}): Edited {
  if (options.tempo !== undefined) checkTempo(options.tempo);
  const [num, den] = options.timesig ? parseTimesig(options.timesig) : [];
  const tempo = setTempo(template, options.tempo, num, den);
  const render = setRender(tempo.text);
  return { text: render.text, notes: [...tempo.notes, ...render.notes] };
}
