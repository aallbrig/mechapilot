# Parse the credit table of a CREDITS.md file, the way the game's Credits
# screen (CreditsScreen.parse_row) does: a row is a line starting with "|",
# with one leading and one optional trailing "|" stripped, split on "|". Used by
# scripts/checks/asset-credits and scripts/checks/original-work-licence so the
# two never disagree about what a row is.
#
# Prints one line per table row:
#   ROW|<line>|<origin>|<licence>|<paths>|<claim>
#     origin   "third-party" when the Source cell links an upstream http(s)
#              URL and names neither the file's "Created by" creator nor this
#              repository; any other row is "own" (fail closed: a row must
#              prove it is third-party)
#     licence  the Licence cell, a Markdown link reduced to its text
#     paths    the backticked paths in the Asset cell, space-separated
#     claim    "yes" when the Asset or Source cell names an open licence term
#   BAD|<line>|<reason>
# Cells have every run of whitespace (a non-breaking space included) squeezed
# to one space and are trimmed. The header ("Asset") and rule rows are skipped.

function trim(s) {
  gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
  return s
}

function squeeze(s) {
  gsub(/\302\240/, " ", s)
  gsub(/[[:space:]]+/, " ", s)
  return trim(s)
}

# An open licence term, in any spelling the repository has seen.
function open_term(s) {
  s = tolower(s)
  return s ~ /(^|[^a-z0-9])cc[- ]?(0|zero)([^a-z0-9]|$)/ || s ~ /(^|[^a-z0-9])cc[- ]?by([^a-z0-9]|$)/ ||
    s ~ /creative[- ]?commons/ || s ~ /public[- ]?domain/ || s ~ /right[s] reserved/
}

{ gsub(/\302\240/, " ") }

/^Created by / {
  creator = $0
  sub(/^Created by /, "", creator)
  sub(/\.[[:space:]]*$/, "", creator)
  creator = tolower(squeeze(creator))
}

/^[[:space:]]*\|/ {
  body = trim($0)
  body = substr(body, 2)
  sub(/\|[[:space:]]*$/, "", body)
  n = split(body, c, "|")
  rule = 1
  for (i = 1; i <= n; i++) {
    if (c[i] !~ /^[[:space:]]*:?-+:?[[:space:]]*$/) rule = 0
  }
  if (rule) next
  if (n != 3) {
    printf "BAD|%d|a credit row needs exactly 3 cells (Asset, Source, Licence), found %d\n", FNR, n
    next
  }
  asset = squeeze(c[1])
  source = squeeze(c[2])
  licence = squeeze(c[3])
  if (asset == "Asset") next
  if (licence ~ /^\[[^]]*\]\([^)]*\)$/) {
    sub(/^\[/, "", licence)
    sub(/\]\(.*$/, "", licence)
  }
  lsource = tolower(source)
  origin = "own"
  if (source ~ /\[[^]]+\]\(https?:\/\/[^)]+\)/ && lsource !~ /this repository|original/ &&
      (creator == "" || index(lsource, creator) == 0)) origin = "third-party"
  paths = ""
  rest = asset
  while (match(rest, /`[^`]*`/)) {
    p = substr(rest, RSTART + 1, RLENGTH - 2)
    paths = paths (paths == "" ? "" : " ") p
    rest = substr(rest, RSTART + RLENGTH)
  }
  claim = (open_term(asset) || open_term(source)) ? "yes" : "no"
  printf "ROW|%d|%s|%s|%s|%s\n", FNR, origin, licence, paths, claim
}
