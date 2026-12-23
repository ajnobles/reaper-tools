/**
 * cli.ts - start a new Reaper recording session from a template (same job as newsong.py).
 *
 *     node newsong/ts/cli.ts "Song Name"
 *     node newsong/ts/cli.ts "Song Name" --tempo 72 --timesig 6/8
 *     node newsong/ts/cli.ts "Song Name" --template AcousticDemo --no-open
 *     node newsong/ts/cli.ts --check   only check config.json and its paths (check.ps1 /
 *                                      check.sh also check that Python or Node.js is installed)
 *
 * Handles config.json (one folder up, shared with newsong.py), files and launching Reaper.
 * The project edits are in newsong.ts, which stays free of Node imports so the GUI can use
 * it too.
 */
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { parseArgs } from "node:util";
import {
  checkPathLength,
  checkSongName,
  checkTempo,
  findTemplate,
  newSongText,
  NewSongError,
  parseTimesig,
  templateNames,
} from "./newsong.ts";

const CONFIG = join(import.meta.dirname, "..", "config.json");
const USAGE =
  'Usage: node newsong/ts/cli.ts "Song Name" [--template NAME] [--tempo BPM] [--timesig 6/8] [--no-open]\n' +
  "       node newsong/ts/cli.ts --check [--template NAME] [--no-open]";

function readArgs() {
  try {
    const { values, positionals } = parseArgs({
      allowPositionals: true,
      options: {
        template: { type: "string" },
        tempo: { type: "string" },
        timesig: { type: "string" },
        "no-open": { type: "boolean", default: false },
        check: { type: "boolean", default: false },
        help: { type: "boolean", short: "h", default: false },
      },
    });
    if (!values.help && !values.check && positionals.length !== 1) {
      throw new Error("Give one song name (in quotes if it has spaces).");
    }
    return { ...values, song: positionals[0] };
  } catch (e) {
    throw new NewSongError(`${(e as Error).message}\n${USAGE}`);
  }
}

function isDir(path: string): boolean {
  return existsSync(path) && statSync(path).isDirectory();
}

function isFile(path: string): boolean {
  return existsSync(path) && statSync(path).isFile();
}

function main(): void {
  const args = readArgs();
  if (args.help) {
    console.log(USAGE);
    return;
  }
  if (!existsSync(CONFIG)) {
    throw new NewSongError(
      `Missing ${CONFIG}. Copy config.example.json to config.json and fill in your paths.`,
    );
  }
  let cfg;
  try {
    cfg = JSON.parse(readFileSync(CONFIG, "utf8"));
  } catch (e) {
    throw new NewSongError(`${CONFIG} isn't valid JSON: ${(e as Error).message}`);
  }

  // Validate everything before touching any files
  const song = args.song;
  if (!args.check) checkSongName(song);
  const tempo = args.tempo === undefined ? undefined : Number(args.tempo);
  if (tempo !== undefined) checkTempo(tempo);
  if (args.timesig) parseTimesig(args.timesig);

  const templatesDir = cfg.templates_dir;
  if (!templatesDir) {
    throw new NewSongError(`No templates folder set. Add "templates_dir" to ${CONFIG}`);
  }
  if (!isDir(templatesDir)) {
    throw new NewSongError(
      `Templates folder not found: ${templatesDir}. Fix "templates_dir" in ${CONFIG}`,
    );
  }
  const projectsRoot = cfg.projects_root;
  if (!projectsRoot) {
    throw new NewSongError(`No projects folder set. Add "projects_root" to ${CONFIG}`);
  }
  if (!isDir(projectsRoot)) {
    throw new NewSongError(
      `Projects folder not found: ${projectsRoot}. ` +
        `Fix "projects_root" in ${CONFIG} (or connect the drive)`,
    );
  }
  const reaperExe = cfg.reaper_exe;
  const open = !args["no-open"];
  if (open && !reaperExe) {
    throw new NewSongError(`No Reaper path set. Add "reaper_exe" to ${CONFIG}, or use --no-open`);
  }
  if (open && !isFile(reaperExe)) {
    throw new NewSongError(
      `Reaper not found: ${reaperExe}. Fix "reaper_exe" in ${CONFIG}, or use --no-open`,
    );
  }

  const pickTemplate = () =>
    findTemplate(
      readdirSync(templatesDir),
      args.template ?? cfg.default_template ?? "Demo",
      templateNames(cfg.exclude_templates),
    );
  if (args.check) {
    console.log(`Ready: config.json is fine, and new songs will start from ${pickTemplate()}.`);
    return;
  }

  const folder = join(projectsRoot, song);
  const rpp = join(folder, `${song}.RPP`);
  checkPathLength(join(folder, "Render", `${song}.wav`)); // the longest path the song gets
  if (existsSync(rpp)) throw new NewSongError(`Already exists: ${rpp}`);

  const template = pickTemplate();
  // latin1 is one character per byte, so bytes we don't edit are written back unchanged
  const { text, notes } = newSongText(readFileSync(join(templatesDir, template), "latin1"), {
    tempo,
    timesig: args.timesig,
  });
  for (const note of notes) console.log(`Note: ${note}`);

  mkdirSync(folder, { recursive: true });
  writeFileSync(rpp, text, { encoding: "latin1", flag: "wx" }); // wx: never overwrite
  console.log(`Created ${rpp} from ${template}`);

  if (open) {
    // Detached, so Reaper keeps running after this script ends
    const reaper = spawn(reaperExe, [rpp], { detached: true, stdio: "ignore" });
    reaper.on("error", (e) => {
      console.error(`Couldn't open Reaper: ${e.message}`);
      process.exitCode = 1;
    });
    reaper.unref();
  }
}

try {
  main();
} catch (e) {
  if (!(e instanceof NewSongError)) throw e;
  console.error(e.message);
  process.exitCode = 1;
}
