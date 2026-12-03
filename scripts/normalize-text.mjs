// Text as a reader sees it, for the licence checks (#182): HTML character
// references are decoded once (as a browser or GitHub renders them), the result
// is NFKC-normalised (fullwidth and other compatibility forms become their
// plain letters and digits), zero-width and soft-hyphen characters are dropped,
// and every other whitespace character becomes a space. Line breaks are kept
// one for one, so line numbers still point at the source; a decoded line
// break becomes a space.
//
// Usage:
//   node scripts/normalize-text.mjs                  stdin to stdout
//   node scripts/normalize-text.mjs <list> <out-dir> the n-th path listed in
//     <list> (one per line, counting from 1) is written to <out-dir>/<n>; a
//     file with a NUL byte (binary) or that cannot be read is skipped.
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const NAMED = {
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'",
  nbsp: " ",
  ensp: " ",
  emsp: " ",
  thinsp: " ",
  shy: "",
  zwsp: "",
  zwnj: "",
  zwj: "",
  copy: "\u00a9",
  reg: "\u00ae",
  hyphen: "-",
  dash: "-",
  ndash: "-",
  mdash: "-",
  period: ".",
  colon: ":",
  num: "#",
  lpar: "(",
  rpar: ")",
  verbar: "|",
  vert: "|",
};

function decode(line) {
  return line.replace(/&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});/g, (whole, ref) => {
    if (ref[0] === "#") {
      const code = ref[1] === "x" || ref[1] === "X" ? parseInt(ref.slice(2), 16) : parseInt(ref.slice(1), 10);
      if (code > 0 && code <= 0x10ffff) return String.fromCodePoint(code);
      return whole;
    }
    const named = NAMED[ref.toLowerCase()];
    return named === undefined ? whole : named;
  });
}

export function normalize(text) {
  return text
    .split("\n")
    .map((line) =>
      decode(line)
        .normalize("NFKC")
        .replace(/[\u00ad\u180e\u200b-\u200f\u2060-\u2064\ufeff]/g, "")
        .replace(/[\s\u2028\u2029]/g, " "),
    )
    .join("\n");
}

const [listFile, outDir] = process.argv.slice(2);
if (listFile === undefined) {
  process.stdout.write(normalize(readFileSync(0, "utf8")));
} else {
  if (outDir === undefined) {
    process.stderr.write("usage: normalize-text.mjs [<list> <out-dir>]\n");
    process.exit(64);
  }
  let index = 0;
  for (const path of readFileSync(listFile, "utf8").split("\n")) {
    if (path === "") continue;
    index += 1;
    let bytes;
    try {
      bytes = readFileSync(path);
    } catch {
      continue;
    }
    if (bytes.includes(0)) continue;
    writeFileSync(join(outDir, String(index)), normalize(bytes.toString("utf8")));
  }
}
