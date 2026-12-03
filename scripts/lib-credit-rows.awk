# Parse the credit table of a CREDITS.md file, already normalised by
# scripts/normalize-text.mjs (entities decoded, NFKC, every space a space).
# Rows are read the way the game's Credits screen (CreditsScreen.parse_row)
# reads them: one leading and one optional trailing "|" stripped, split on "|".
# Used by scripts/checks/asset-credits and scripts/checks/original-work-licence
# so the two never disagree about what a row is.
#
# Any line holding a "|" is a table line, as GitHub would render it. A table
# line that does not start with "|" is an error (the game skips it, GitHub
# shows it). As in GitHub, the line just before a rule row ("| --- | ... |") is
# that table's header and is skipped; every other table line is a credit row,
# whatever its first cell says.
#
# Prints one line per credit row:
#   ROW|<line>|<origin>|<licence>|<paths>|<claim>
#     origin   "third-party" only when the Source cell links an http(s)
#              upstream and neither names the file's "Created by" creator,
#              this repository or "original", nor links anything of the
#              owner's account (OWNER: its GitHub repositories, raw content or
#              Pages site); every other row is "own" (fail closed). An external
#              link is taken on its word: text cannot tell a false label.
#     licence  the Licence cell, a Markdown link with non-empty text reduced to
#              its text (an empty-text link stays as written)
#     paths    the backticked paths in the Asset cell, space-separated
#     claim    "yes" when the Asset or Source cell names an open licence term
#   BAD|<line>|<reason>

BEGIN { OWNER = "aallbrig"; held = "" }

function trim(s) {
  gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
  return s
}

function squeeze(s) {
  gsub(/[[:space:]]+/, " ", s)
  return trim(s)
}

# An open licence term, in any spelling the repository has seen.
function open_term(s) {
  s = tolower(s)
  return s ~ /(^|[^a-z0-9])cc[- ]?(0|zero)([^a-z0-9]|$)/ || s ~ /(^|[^a-z0-9])cc[- ]?by([^a-z0-9]|$)/ ||
    s ~ /creative[- ]?commons/ || s ~ /public[- ]?domain/ || s ~ /right[s] reserved/
}

# Whether any Markdown link target in s is the owner's.
function owner_link(s, rest, target) {
  rest = tolower(s)
  while (match(rest, /\]\([^)]*\)/)) {
    target = substr(rest, RSTART + 2, RLENGTH - 3)
    if (index(target, tolower(OWNER)) > 0) return 1
    rest = substr(rest, RSTART + RLENGTH)
  }
  return 0
}

function flush() {
  if (held != "") print held
  held = ""
}

/^Created by / {
  creator = $0
  sub(/^Created by /, "", creator)
  sub(/\.[[:space:]]*$/, "", creator)
  creator = tolower(squeeze(creator))
}

!/\|/ {
  flush()
  started = 0
  next
}

{
  line = trim($0)
  if (substr(line, 1, 1) != "|") {
    flush()
    printf "BAD|%d|a table line must start with \"|\" (the game skips it, GitHub shows it)\n", FNR
    next
  }
  body = substr(line, 2)
  sub(/\|[[:space:]]*$/, "", body)
  n = split(body, c, "|")
  rule = 1
  for (i = 1; i <= n; i++) {
    if (c[i] !~ /^[[:space:]]*:?-+:?[[:space:]]*$/) rule = 0
  }
  if (rule) {
    # The line before a table's one rule row is its header: drop it. A rule
    # row with no header above it, or a second one inside a table, is an error
    # (it would hide the row above it).
    if (started) {
      flush()
      printf "BAD|%d|a second rule row inside a table\n", FNR
    } else if (held == "") {
      printf "BAD|%d|a rule row with no header row above it\n", FNR
    }
    held = ""
    started = 1
    next
  }
  flush()
  if (n != 3) {
    held = sprintf("BAD|%d|a credit row needs exactly 3 cells (Asset, Source, Licence), found %d", FNR, n)
    next
  }
  asset = squeeze(c[1])
  source = squeeze(c[2])
  licence = squeeze(c[3])
  if (licence ~ /^\[[^]]+\]\([^)]*\)$/) {
    sub(/^\[/, "", licence)
    sub(/\]\(.*$/, "", licence)
  }
  lsource = tolower(source)
  origin = "own"
  if (source ~ /\[[^]]+\]\([Hh][Tt][Tt][Pp][Ss]?:\/\/[^)]+\)/ && lsource !~ /this repository|original/ &&
      (creator == "" || index(lsource, creator) == 0) && !owner_link(source)) origin = "third-party"
  paths = ""
  rest = asset
  while (match(rest, /`[^`]*`/)) {
    p = substr(rest, RSTART + 1, RLENGTH - 2)
    paths = paths (paths == "" ? "" : " ") p
    rest = substr(rest, RSTART + RLENGTH)
  }
  claim = (open_term(asset) || open_term(source)) ? "yes" : "no"
  held = sprintf("ROW|%d|%s|%s|%s|%s", FNR, origin, licence, paths, claim)
}

END { flush() }
