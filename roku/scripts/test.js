// Runs tests/ParserTests.brs in the brs interpreter with the shared code from components/lib, and fails
// unless it reports "ALL PASSED". (Screens and network code need a real Roku; see README.md.)
const { spawnSync } = require("child_process");
const path = require("path");

const root = path.join(__dirname, "..");
const lib = ["Util.brs", "M3uParser.brs", "Xtream.brs", "Epg.brs", "Vod.brs", "Theme.brs"].map((f) => path.join(root, "components", "lib", f));
const brs = path.join(root, "node_modules", "@rokucommunity", "brs", "bin", "cli.js");

const result = spawnSync(process.execPath, [brs, path.join(root, "tests", "ParserTests.brs"), ...lib], { encoding: "utf8" });
process.stdout.write(result.stdout || "");
process.stderr.write(result.stderr || "");
process.exit(result.status === 0 && /ALL PASSED/.test(result.stdout || "") ? 0 : 1);
