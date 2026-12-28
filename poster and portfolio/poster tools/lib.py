"""Small layout helpers for a one-slide poster: text with inline marks, equations, tables, pictures.
All positions are in points on a 110 x 80 cm slide. Marks inside a text:
  **bold**   //italic//   ~~subscript~~   {{yellow: not measured yet}}   <<orange: true only after a test>>"""
import os
import re

from lxml import etree
from PIL import ImageFont
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_CONNECTOR, MSO_SHAPE
from pptx.oxml.ns import qn
from pptx.util import Emu, Pt

FONT = "Times New Roman"
INK = "111D2D"
TEAL = "156082"
NAVY = "002060"
BAND = ("E3EFF5", "F5F9FB")
YELLOW = "FFF27A"
ORANGE = "FFDDB5"
NB = "\u00a0"
_fonts = next(q for q in (                 # regular, bold, italic, bold italic; both families have the same widths
    ["/usr/share/fonts/truetype/liberation/LiberationSerif-%s.ttf" % n for n in ("Regular", "Bold", "Italic", "BoldItalic")],
    [r"C:\Windows\Fonts\times%s.ttf" % n for n in ("", "bd", "i", "bi")]) if os.path.exists(q[0]))
_faces = {k: ImageFont.truetype(n, 1000) for k, n in zip(((0, 0), (1, 0), (0, 1), (1, 1)), _fonts)}
_mark = re.compile(r"<<(.+?)>>|\*\*(.+?)\*\*|//(.+?)//|\{\{(.+?)\}\}|~~(.+?)~~", re.S)


def pt(v):
    return Emu(int(round(v * 12700)))


# ------------------------------------------------------------------ text
def tidy(s):
    """Keep a number together with its unit, and 'Fig. 5' or '± 3' on one line"""
    s = re.sub(r"(\d) (s|ms|g|N|V|kΩ|nF|Hz|min|cm|pt|EGP|%)\b", rf"\1{NB}\2", s)
    s = re.sub(r"(Fig\.|Table|Equation|Equations|Trial|Eq\.) (\d)", rf"\1{NB}\2", s)
    s = re.sub(r" ([±≥≤×=]) ?(?=[\d(√{])", rf"{NB}\1{NB}", s)
    return s


def runs(s, bold=False, italic=False, mark=False, sub=False):
    out, at = [], 0
    for m in _mark.finditer(s):
        if m.start() > at:
            out.append((s[at:m.start()], bold, italic, mark, sub))
        o, b, i, v, u = m.groups()
        out += runs(o or b or i or v or u, bold or bool(b), italic or bool(i), YELLOW if v else mark or (ORANGE if o else False), sub or bool(u))
        at = m.end()
    if at < len(s):
        out.append((s[at:], bold, italic, mark, sub))
    return out


def width(rs, size):
    return sum(_faces[(int(b), int(i))].getlength(t) / 1000 * size * (.66 if u else 1) for t, b, i, v, u in rs)


def lines(rs, size, w, first=0.0, hang=0.0):
    """How many lines the text needs: the same greedy wrap that PowerPoint and LibreOffice do, with kerning"""
    chars = [(c, r[1:]) for r in rs for c in r[0]]
    text = "".join(c for c, _ in chars)

    def measure(a, b):
        tot, k = 0.0, a
        while k < b:
            e = k
            while e < b and chars[e][1] == chars[k][1]:
                e += 1
            bold, italic, _, sub = chars[k][1]
            tot += _faces[(int(bold), int(italic))].getlength(text[k:e]) / 1000 * size * (.66 if sub else 1)
            k = e
        return tot

    ends = [m.end() for m in re.finditer(r" +|[-–/](?=\w)|\n", text)]
    ends = [e for e in ends if e < len(text)] + [len(text)]
    n, start, last, limit = 1, 0, 0, w - first
    for e in ends:
        if last > start and measure(start, start + len(text[start:e].rstrip(" "))) > limit + .01:
            n, start, limit = n + 1, last, w - hang
        last = e
    return n


class P:
    """One paragraph"""

    def __init__(self, text, size=20, align="just", first=0, hang=0, before=0, lead=1.2, color=INK, bold=False):
        self.runs = runs(tidy(text), bold=bold)
        self.size, self.align, self.first, self.hang, self.before = size, align, first, hang, before
        self.pitch, self.color = size * lead, color

    def height(self, w):
        first = self.first if self.hang == 0 else 0
        return self.before + self.pitch * lines(self.runs, self.size, w - self.hang, first=first, hang=0)


def height(paras, w):
    return sum(p.height(w) for p in paras) - (paras[0].before if paras else 0)


def _run(p, text, size, bold, italic, mark, sub, color):
    r = p.add_run()
    r.text = text
    f = r.font
    f.size, f.bold, f.italic, f.name = Pt(size), bold, italic, FONT
    f.color.rgb = RGBColor.from_string(color)
    rp = r._r.get_or_add_rPr()
    rp.set("lang", "en-GB")
    rp.set("kern", "1200")
    if sub:
        rp.set("baseline", "-25000")
    if mark:
        h = etree.SubElement(rp, qn("a:highlight"))
        etree.SubElement(h, qn("a:srgbClr")).set("val", mark)
        rp.remove(h)
        rp.insert(list(rp).index(rp.find(qn("a:solidFill"))) + 1, h)
    for tag in ("a:cs",):
        e = etree.SubElement(rp, qn(tag))
        e.set("typeface", FONT)
    return r


def _fill(tf, paras):
    tf.word_wrap = True
    for i, q in enumerate(paras):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        for r in q.runs:
            _run(p, r[0], q.size, r[1], r[2], r[3], r[4], q.color)
        if not q.runs:              # an empty cell keeps its font size, or the row grows
            e = etree.SubElement(p._p, qn("a:endParaRPr"))
            e.set("sz", str(int(q.size * 100)))
        pr = p._p.get_or_add_pPr()
        pr.set("algn", {"just": "just", "left": "l", "center": "ctr", "right": "r"}[q.align])
        if q.hang:
            pr.set("marL", str(int(q.hang * 12700)))
            pr.set("indent", str(int(-q.hang * 12700)))
        elif q.first:
            pr.set("indent", str(int(q.first * 12700)))
        for tag, val in (("a:lnSpc", q.pitch), ("a:spcBef", q.before if i else 0), ("a:spcAft", 0)):
            e = etree.SubElement(pr, qn(tag))
            etree.SubElement(e, qn("a:spcPts")).set("val", str(int(round(val * 100))))


def text(slide, x, y, w, paras, name, h=None, anchor="t", wrap=True):
    paras = [paras] if isinstance(paras, P) else paras
    h = height(paras, w) if h is None else h
    box = slide.shapes.add_textbox(pt(x), pt(y), pt(w), pt(h))
    box.name = name
    tf = box.text_frame
    tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
    _fill(tf, paras)
    body = tf._txBody.find(qn("a:bodyPr"))
    body.set("anchor", anchor)
    if not wrap:
        tf.word_wrap = False
    return h


# ------------------------------------------------------------------ shapes and pictures
def rect(slide, x, y, w, h, fill=None, line=None, lw=1.0, name="", rounded=False, dash=False, radius=.08):
    s = slide.shapes.add_shape(MSO_SHAPE.ROUNDED_RECTANGLE if rounded else MSO_SHAPE.RECTANGLE, pt(x), pt(y), pt(w), pt(h))
    s.name = name
    if rounded:
        s.adjustments[0] = radius
    if fill:
        s.fill.solid()
        s.fill.fore_color.rgb = RGBColor.from_string(fill)
    else:
        s.fill.background()
    if line:
        s.line.color.rgb = RGBColor.from_string(line)
        s.line.width = Pt(lw)
        if dash:
            etree.SubElement(s.line._get_or_add_ln(), qn("a:prstDash")).set("val", "dash")
    else:
        s.line.fill.background()
    st = s._element.find(qn("p:style"))
    if st is not None:
        s._element.remove(st)
    return s


def label(shape, paras, margin=2):
    tf = shape.text_frame
    tf.margin_left = tf.margin_right = pt(margin)
    tf.margin_top = tf.margin_bottom = 0
    _fill(tf, paras)
    tf._txBody.find(qn("a:bodyPr")).set("anchor", "ctr")


def line(slide, x1, y1, x2, y2, color=INK, lw=1.2, arrow=False, dash=False, name="line"):
    c = slide.shapes.add_connector(MSO_CONNECTOR.STRAIGHT, pt(x1), pt(y1), pt(x2), pt(y2))
    c.name = name
    c.line.color.rgb = RGBColor.from_string(color)
    c.line.width = Pt(lw)
    ln = c.line._get_or_add_ln()
    if dash:
        etree.SubElement(ln, qn("a:prstDash")).set("val", "dash")
    if arrow:
        e = etree.SubElement(ln, qn("a:tailEnd"))
        e.set("type", "triangle")
        e.set("w", "med")
        e.set("len", "med")
    st = c._element.find(qn("p:style"))
    if st is not None:
        c._element.remove(st)
    return c


def picture(slide, path, x, y, w, h=None, name="", alt="", crop=None):
    p = slide.shapes.add_picture(path, pt(x), pt(y), pt(w), pt(h) if h else None)
    if crop:
        p.crop_left, p.crop_top, p.crop_right, p.crop_bottom = crop
    p.name = name
    p._element.nvPicPr.cNvPr.set("descr", alt or name)
    return p


# ------------------------------------------------------------------ equations: "text" or ("top", "bottom")
def equation(slide, x, y, parts, size=20, name="Equation"):
    """Draws the parts from x to the right, centred on the line y + 23. Returns the end x. Height: 46"""
    mid, lh = y + 23, size * 1.2
    for part in parts:
        if isinstance(part, str):
            rs = P(part, size)
            w = width(rs.runs, size)
            text(slide, x, mid - lh / 2, w + 3, P(part, size, "left"), name, wrap=False)
            x += w
        else:
            a, b = P(part[0], size, "center"), P(part[1], size, "center")
            w = max(width(a.runs, size), width(b.runs, size)) + 8
            text(slide, x, mid - lh - .5, w, a, name, h=lh, wrap=False)
            text(slide, x, mid + 1.5, w, b, name, h=lh, wrap=False)
            line(slide, x + 1, mid + 1, x + w - 1, mid + 1, lw=1.2, name=name + " bar")
            x += w
    return x


def equation_width(parts, size=20):
    return sum(width(P(q, size).runs, size) if isinstance(q, str)
               else max(width(P(q[0], size).runs, size), width(P(q[1], size).runs, size)) + 8 for q in parts)


# ------------------------------------------------------------------ tables
def table(slide, x, y, widths, rows, heights, size=19, name="Table", align=None, bold_first=True, header=True, last_bold=False,
          margin=4.2, merge=(), bold_cols=(0,)):
    """rows: lists of strings (with marks). heights: one number or one per row"""
    heights = heights if isinstance(heights, (list, tuple)) else [heights] * len(rows)
    g = slide.shapes.add_table(len(rows), len(widths), pt(x), pt(y), pt(sum(widths)), pt(sum(heights)))
    g.name = name
    t = g.table
    tp = t._tbl.tblPr
    for k in list(tp.attrib):
        del tp.attrib[k]
    if header:
        tp.set("firstRow", "1")
    sid = tp.find(qn("a:tableStyleId"))
    if sid is not None:
        sid.text = "{2D5ABB26-0587-4C30-8999-92F81FD0307C}"
    for i, w in enumerate(widths):
        t.columns[i].width = pt(w)
    for r, row in enumerate(rows):
        t.rows[r].height = pt(heights[r])
        head = header and r == 0
        for c, val in enumerate(row):
            cell = t.cell(r, c)
            al = "left" if c == 0 and align is None else (align[c] if align else "center")
            bold = head or (bold_first and c in bold_cols) or (last_bold and r == len(rows) - 1)
            color = "FFFFFF" if head else INK
            paras = [P(v, size, al, lead=1.16, color=color, bold=bold) for v in ("" if val == "{{}}" else val).split("\n")]
            _fill(cell.text_frame, paras)
            cell.margin_left = cell.margin_right = pt(margin)
            cell.margin_top = cell.margin_bottom = pt(1)
            tc = cell._tc.get_or_add_tcPr()
            tc.set("anchor", "ctr")
            for side in ("a:lnL", "a:lnR", "a:lnT", "a:lnB"):
                ln = etree.SubElement(tc, qn(side))
                ln.set("w", "9525")
                sf = etree.SubElement(ln, qn("a:solidFill"))
                etree.SubElement(sf, qn("a:srgbClr")).set("val", "FFFFFF")
            sf = etree.SubElement(tc, qn("a:solidFill"))
            fill = TEAL if head else BAND[(r + 1) % 2]
            if val == "{{}}":
                fill = YELLOW
            etree.SubElement(sf, qn("a:srgbClr")).set("val", fill)
    for (r1, c1, r2, c2) in merge:
        t.cell(r1, c1).merge(t.cell(r2, c2))
    return sum(heights)


# ------------------------------------------------------------------ a column: blocks from top to bottom
class Column:
    """Blocks are placed from y0 down; what is left over is shared between the gaps (at most `stretch` each)"""

    def __init__(self, x, w, y0, y1, stretch=10):
        self.x, self.w, self.y0, self.y1, self.stretch, self.items = x, w, y0, y1, stretch, []

    def add(self, h, draw, gap=6):
        self.items.append((h, draw, gap))

    def text(self, paras, name, gap=6):
        paras = [paras] if isinstance(paras, P) else paras
        self.add(height(paras, self.w), lambda s, y: text(s, self.x, y, self.w, paras, name), gap)

    def needed(self):
        return sum(h + (g if i else 0) for i, (h, _, g) in enumerate(self.items))

    def place(self, slide, label=""):
        spare = self.y1 - self.y0 - self.needed()
        extra = max(0, min(self.stretch, spare / max(1, len(self.items) - 1)))
        print(f"{label}: needs {self.needed():.0f} of {self.y1 - self.y0:.0f} pt, spare {spare:.0f}")
        y = self.y0
        for i, (h, draw, gap) in enumerate(self.items):
            y += (gap + extra) if i else 0
            draw(slide, y)
            y += h
        return spare
