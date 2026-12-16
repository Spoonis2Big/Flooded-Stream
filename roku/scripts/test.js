// Runs tests/ParserTests.brs in the brs interpreter with the shared code from components/lib, and fails
// unless it reports "ALL PASSED". (Screens and network code need a real Roku; see README.md.)
const { spawnSync } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const root = path.join(__dirname, "..");
const lib = ["Util.brs", "TitleCleaner.brs", "Categories.brs", "Duplicates.brs", "Tmdb.brs", "M3uParser.brs", "Xtream.brs", "Epg.brs", "Vod.brs", "Theme.brs", "Catalog.brs"].map((f) => path.join(root, "components", "lib", f));
const brs = path.join(root, "node_modules", "@rokucommunity", "brs", "bin", "cli.js");

// The title-cleaner cases shared with the Windows and Android tests, as a BrightScript function.
const cases = fs.readFileSync(path.join(root, "..", "samples", "title-cleaner-cases.tsv"), "utf8")
    .split("\n").map((l) => l.replace(/\r$/, "")).filter((l) => l && !l.startsWith("#"))
    .map((l) => "[" + l.split("\t").map((f) => '"' + f.replace(/"/g, '""') + '"').join(", ") + "]");
const casesFile = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "fs-roku-")), "TitleCleanerCases.brs");
fs.writeFileSync(casesFile, "function titleCleanerCases() as Object\n    return [\n        " + cases.join(",\n        ") + "\n    ]\nend function\n");

// The category cases shared with the iPhone and Android tests: categoryCases() -> [[rule, input, expected], ...].
const categoryCases = fs.readFileSync(path.join(root, "..", "samples", "category-cases.tsv"), "utf8")
    .split("\n").map((l) => l.replace(/\r$/, "")).filter((l) => l && !l.startsWith("#"))
    .map((l) => { const f = l.split("\t"); while (f.length < 3) f.push(""); return "[" + f.map((x) => '"' + x.replace(/"/g, '""') + '"').join(", ") + "]"; });
fs.appendFileSync(casesFile, "\nfunction categoryCases() as Object\n    return [\n        " + categoryCases.join(",\n        ") + "\n    ]\nend function\n");

// The TMDB responses in samples/tmdb, also read by the Windows and Android tests: tmdbSample("movie.json").
const samples = fs.readdirSync(path.join(root, "..", "samples", "tmdb")).filter((f) => f.endsWith(".json"))
    .map((f) => {
        const json = JSON.stringify(JSON.parse(fs.readFileSync(path.join(root, "..", "samples", "tmdb", f), "utf8")));
        return `    if name = "${f}" then return ParseJson("${json.replace(/"/g, '""')}")`;
    });
fs.appendFileSync(casesFile, "\nfunction tmdbSample(name as String) as Dynamic\n" + samples.join("\n") + "\n    return invalid\nend function\n");

const result = spawnSync(process.execPath, [brs, path.join(root, "tests", "ParserTests.brs"), ...lib, casesFile], { encoding: "utf8" });
process.stdout.write(result.stdout || "");
process.stderr.write(result.stderr || "");
process.exit(result.status === 0 && /ALL PASSED/.test(result.stdout || "") ? 0 : 1);
