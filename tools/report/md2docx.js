// Convert docs/report/FINAL_REPORT.md into the Word deliverable. Usage: node md2docx.js <report.md> <out.docx>
const fs = require("fs"), path = require("path");
const d = require("docx");
const [mdPath, outPath] = process.argv.slice(2);
const mdDir = path.dirname(mdPath);
let text = fs.readFileSync(mdPath, "utf8").replace(/\r\n/g, "\n");

// Front matter
const fm = {};
text = text.replace(/^---\n([\s\S]*?)\n---\n/, (_, body) => {
  for (const l of body.split("\n")) { const m = l.match(/^(\w+):\s*"(.*)"$/); if (m) fm[m[1]] = m[2]; }
  return "";
});

const FONT = "Calibri", MONO = "Consolas", ACCENT = "0F7A52", DARK = "0E1412";
const CONTENT_W = 9026; // A4 width 11906 minus 2 × 1440 margins

function runs(s, base = {}) {
  const out = [];
  const re = /(\*\*(?:[^*]|`[^`]*`)+?\*\*|`[^`]+`|(?<![\w.])\*(?=[^\s*])[^*]+?(?<=\S)\*(?!\w))/g;
  let last = 0, m;
  while ((m = re.exec(s))) {
    if (m.index > last) out.push(new d.TextRun({ text: s.slice(last, m.index), ...base }));
    const t = m[0];
    if (t.startsWith("**")) out.push(...runs(t.slice(2, -2), { ...base, bold: true }));
    else if (t.startsWith("`")) out.push(new d.TextRun({ text: t.slice(1, -1), font: MONO, size: 19, color: "1F5F45", ...base }));
    else out.push(new d.TextRun({ text: t.slice(1, -1), italics: true, ...base }));
    last = m.index + t.length;
  }
  if (last < s.length) out.push(new d.TextRun({ text: s.slice(last), ...base }));
  return out;
}

function image(rel, caption, maxW = 600, maxH = 540) {
  const file = path.resolve(mdDir, rel);
  const buf = fs.readFileSync(file);
  const w = buf.readUInt32BE(16), h = buf.readUInt32BE(20); // PNG IHDR
  
  let sw = maxW, sh = Math.round(h * maxW / w);
  if (sh > maxH) { sh = maxH; sw = Math.round(w * maxH / h); }
  return [
    new d.Paragraph({ alignment: d.AlignmentType.CENTER, keepNext: true, spacing: { before: 160, after: 60 },
      children: [new d.ImageRun({ type: "png", data: buf, transformation: { width: sw, height: sh }, altText: { title: caption, description: caption, name: path.basename(file) } })] }),
    new d.Paragraph({ style: "Caption", alignment: d.AlignmentType.CENTER, children: runs(caption) }),
  ];
}

const border = { style: d.BorderStyle.SINGLE, size: 4, color: "B9CFC5" };
function table(rows) {
  const header = rows[0], body = rows.slice(1);
  const n = header.length;
  // Column widths proportional to the longest text in each column, within bounds.
  // Width per column: average cell length, but never narrower than its longest unbreakable word (code is wider).
  const len = header.map((_, i) => {
    const cells = rows.map(r => r[i] || "");
    const avg = cells.reduce((a, c) => a + c.replace(/[`*]/g, "").length, 0) / cells.length;
    const word = Math.max(...cells.map(c => Math.max(...c.split(/\s+/).map(w => w.replace(/\*/g, "").length * (w.includes("`") ? 1.25 : 1)))));
    return Math.min(70, Math.max(6, avg, word * 0.9));
  });
  for (let k = 0; k < 3; k++) { const t = len.reduce((a, b) => a + b, 0); for (let i = 0; i < n; i++) len[i] = Math.min(len[i], t * 0.45); }
  const total = len.reduce((a, b) => a + b, 0);
  const widths = len.map(l => Math.floor(CONTENT_W * l / total));
  widths[n - 1] += CONTENT_W - widths.reduce((a, b) => a + b, 0);
  const cell = (s, i, head) => new d.TableCell({
    width: { size: widths[i], type: d.WidthType.DXA },
    borders: { top: border, bottom: border, left: border, right: border },
    shading: head ? { type: d.ShadingType.CLEAR, color: "auto", fill: ACCENT } : undefined,
    margins: { top: 60, bottom: 60, left: 100, right: 100 },
    children: [new d.Paragraph({ spacing: { before: 0, after: 0 }, children: runs(s, head ? { bold: true, color: "FFFFFF", size: 19 } : { size: 19 }) })],
  });
  return new d.Table({
    width: { size: CONTENT_W, type: d.WidthType.DXA }, columnWidths: widths, layout: d.TableLayoutType.FIXED,
    rows: [new d.TableRow({ tableHeader: true, children: header.map((s, i) => cell(s, i, true)) }),
           ...body.map(r => new d.TableRow({ cantSplit: true, children: header.map((_, i) => cell(r[i] || "", i, false)) }))],
  });
}

const children = [];
let numberedInstance = 0;
const landscape = [];
const lines = text.split("\n");
const splitRow = l => l.trim().replace(/^\||\|$/g, "").split("|").map(c => c.trim());
for (let i = 0; i < lines.length; i++) {
  const l = lines[i];
  if (!l.trim()) continue;
  let m;
  if ((m = l.match(/^(#{1,3}) (.*)$/))) {
    const level = [d.HeadingLevel.HEADING_1, d.HeadingLevel.HEADING_2, d.HeadingLevel.HEADING_3][m[1].length - 1];
    if (m[1].length === 1 && children.length) children.push(new d.Paragraph({ children: [new d.PageBreak()] }));
    children.push(new d.Paragraph({ heading: level, children: runs(m[2]) }));
  } else if ((m = l.match(/^!\[(.*)\]\((.*)\)$/)) && /erd_/.test(m[2])) {
    landscape.push({ after: children.length, blocks: image(m[2], m[1], 920, 520) });
  } else if ((m = l.match(/^!\[(.*)\]\((.*)\)$/))) {
    children.push(...image(m[2], m[1]));
  } else if (l.startsWith("|")) {
    const rows = [];
    while (i < lines.length && lines[i].startsWith("|")) { if (!/^\|[\s|:-]+\|$/.test(lines[i])) rows.push(splitRow(lines[i])); i++; }
    i--;
    children.push(table(rows), new d.Paragraph({ spacing: { before: 0, after: 80 }, children: [] }));
  } else if ((m = l.match(/^- (.*)$/))) {
    children.push(new d.Paragraph({ numbering: { reference: "bullets", level: 0 }, children: runs(m[1]) }));
  } else if ((m = l.match(/^\d+\. (.*)$/))) {
    // Each numbered list restarts: give every list its own instance.
    if (!/^\d+\. /.test(lines[i - 1] || "")) numberedInstance++;
    children.push(new d.Paragraph({ numbering: { reference: "numbers", level: 0, instance: numberedInstance }, children: runs(m[1]) }));
  } else {
    children.push(new d.Paragraph({ children: runs(l) }));
  }
}

// Title page and table of contents
const authors = (fm.author || "").split(" · ");
const cover = [
  new d.Paragraph({ spacing: { before: 2400, after: 0 }, children: [] }),
  new d.Paragraph({ alignment: d.AlignmentType.CENTER, spacing: { after: 120 }, children: [new d.TextRun({ text: "TRANSACTRA", bold: true, size: 64, color: ACCENT, characterSpacing: 60 })] }),
  new d.Paragraph({ alignment: d.AlignmentType.CENTER, spacing: { after: 480 }, children: [new d.TextRun({ text: "Final Project Report", size: 36, color: DARK })] }),
  new d.Paragraph({ alignment: d.AlignmentType.CENTER, border: { top: { style: d.BorderStyle.SINGLE, size: 8, color: ACCENT, space: 12 } }, spacing: { after: 240 },
    children: [new d.TextRun({ text: fm.subtitle || "", size: 24, color: "444444" })] }),
  ...authors.map(a => new d.Paragraph({ alignment: d.AlignmentType.CENTER, spacing: { after: 60 }, children: [new d.TextRun({ text: a, size: 24 })] })),
  new d.Paragraph({ alignment: d.AlignmentType.CENTER, spacing: { before: 480 }, children: [new d.TextRun({ text: fm.date || "", size: 24, color: "444444" })] }),
  new d.Paragraph({ alignment: d.AlignmentType.CENTER, spacing: { before: 120 }, children: [new d.TextRun({ text: "github.com/Mohammed-Ayman-2023/Transactra", size: 20, color: ACCENT })] }),
  new d.Paragraph({ children: [new d.PageBreak()] }),
  new d.Paragraph({ spacing: { after: 200 }, children: [new d.TextRun({ text: "Contents", bold: true, size: 34, color: ACCENT })] }),
  new d.TableOfContents("Contents", { hyperlink: true, headingStyleRange: "1-2" }),
];

// Split the body into portrait sections with a landscape section for each ER diagram.
const header = () => ({ default: new d.Header({ children: [new d.Paragraph({ alignment: d.AlignmentType.RIGHT, children: [new d.TextRun({ text: "Transactra — Final Project Report", size: 17, color: "777777" })] })] }) });
const footer = () => ({ default: new d.Footer({ children: [new d.Paragraph({ alignment: d.AlignmentType.CENTER, children: [new d.TextRun({ children: [d.PageNumber.CURRENT], size: 18, color: "777777" })] })] }) });
const margin = { top: 1440, bottom: 1440, left: 1440, right: 1440 };
const portrait = (kids, first) => ({ properties: { page: { size: { width: 11906, height: 16838 }, margin, ...(first ? { pageNumbers: { start: 1 } } : {}) } }, headers: header(), footers: footer(), children: kids });
const bodySections = [];
let from = 0;
for (const [k, ls] of landscape.entries()) {
  if (ls.after > from) bodySections.push(portrait(children.slice(from, ls.after), bodySections.length === 0));
  bodySections.push({ properties: { page: { size: { width: 11906, height: 16838, orientation: d.PageOrientation.LANDSCAPE }, margin: { top: 1080, bottom: 1080, left: 1080, right: 1080 } } }, headers: header(), footers: footer(), children: ls.blocks });
  from = ls.after;
}
bodySections.push(portrait(children.slice(from), bodySections.length === 0));

const doc = new d.Document({
  title: "Transactra — Final Project Report", creator: "Transactra team",
  features: { updateFields: true },
  styles: {
    default: { document: { run: { font: FONT, size: 22 }, paragraph: { spacing: { after: 120, line: 276 } } } },
    paragraphStyles: [
      { id: "Heading1", name: "Heading 1", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { font: FONT, size: 34, bold: true, color: ACCENT }, paragraph: { spacing: { before: 120, after: 200 }, keepNext: true, outlineLevel: 0 } },
      { id: "Heading2", name: "Heading 2", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { font: FONT, size: 27, bold: true, color: DARK }, paragraph: { spacing: { before: 280, after: 120 }, keepNext: true, outlineLevel: 1 } },
      { id: "Heading3", name: "Heading 3", basedOn: "Normal", next: "Normal", quickFormat: true,
        run: { font: FONT, size: 23, bold: true, color: DARK }, paragraph: { spacing: { before: 200, after: 80 }, keepNext: true, outlineLevel: 2 } },
      { id: "Caption", name: "Caption", basedOn: "Normal", next: "Normal",
        run: { font: FONT, size: 19, italics: true, color: "555555" }, paragraph: { spacing: { before: 0, after: 240 } } },
    ],
  },
  numbering: { config: [
    { reference: "bullets", levels: [{ level: 0, format: d.LevelFormat.BULLET, text: "•", alignment: d.AlignmentType.LEFT, style: { paragraph: { indent: { left: 540, hanging: 270 } } } }] },
    { reference: "numbers", levels: [{ level: 0, format: d.LevelFormat.DECIMAL, text: "%1.", alignment: d.AlignmentType.LEFT, style: { paragraph: { indent: { left: 540, hanging: 300 } } } }] },
  ] },
  sections: [
    { properties: { page: { size: { width: 11906, height: 16838 }, margin: { top: 1440, bottom: 1440, left: 1440, right: 1440 } } }, children: cover },
    ...bodySections,
  ],
});
d.Packer.toBuffer(doc).then(b => { fs.writeFileSync(outPath, b); console.log("wrote", outPath, b.length, "bytes,", children.length, "blocks"); });

