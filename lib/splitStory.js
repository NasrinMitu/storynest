// Splits a pasted story into page-sized chunks.
//   mode "blank":  one or more blank lines separate pages
//   mode "dashes": a line containing only --- separates pages
export function splitStory(text, mode = "blank") {
  const t = String(text).replace(/\r\n?/g, "\n").trim();
  const parts = mode === "dashes" ? t.split(/^[ \t]*---[ \t]*$/m) : t.split(/\n[ \t]*\n/);
  return parts.map((s) => s.trim()).filter(Boolean);
}
