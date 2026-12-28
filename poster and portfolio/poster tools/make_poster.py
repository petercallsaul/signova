"""The Signova poster (110 x 80 cm) as one editable PowerPoint slide.

    python3 make_poster.py out.pptx [facts.json]

Everything measured comes from facts.json (made by poster_facts.py from the test files). A number that is not there yet
is printed as a yellow [VERIFY: ...] mark, never as a guess."""
import json
import os
import sys

from pptx import Presentation
from pptx.util import Emu

from pptx.dml.color import RGBColor
from pptx.oxml.ns import qn

import figs
from pptx.enum.shapes import MSO_SHAPE
from lib import (INK, NAVY, NB, TEAL, YELLOW, Column, P, equation, equation_width, height, label, line, picture, pt, rect,
                 table, text)

A = os.path.join(os.path.dirname(os.path.abspath(__file__)), "assets", "")
SIGNS = ["PLEASE", "SICK", "FRIEND", "ME", "WANT", "HELP", "HELLO", "FINISH", "WHERE", "DOCTOR",
         "I-LOVE-YOU", "NO", "EAT", "SORRY", "WATER", "YES", "SEE", "CALL", "THANK-YOU", "BATHROOM"]


def V(what):
    return "{{[VERIFY: " + what + "]}}"


def needs(f):
    """Returns a function that marks a sentence orange as long as one of the tests it describes has no result"""
    return lambda words, *tests: words if all(f.get(k) for k in tests) else "<<" + words + ">>"


def pct(ok, n):
    return f"{100 * ok / n:.1f}%"


# ------------------------------------------------------------------ every sentence with a number in it
class Words:
    def __init__(self, f):
        self.f = f
        t, l, r, w, c, u = (f.get(k) for k in ("test", "live", "response", "weight", "cloud", "unwanted"))
        self.train, self.n = (t["train"], t["n"]) if t else (320, 80)
        self.all = self.train + self.n
        self.t1 = pct(t["fingers_right"], t["n"]) if t else V("Trial 1, %")
        self.t2 = pct(t["right"], t["n"]) if t else V("Trial 2, %")
        self.t1n = f"{t['fingers_right']} of {t['n']}" if t else V("Trial 1, __ of 80")
        self.t2n = f"{t['right']} of {t['n']}" if t else V("Trial 2, __ of 80")
        self.pair = (f"{t['confused'][0]} and {t['confused'][1]}" if t and t.get("confused") else V("two signs it mixed up"))
        if l:
            self.tries = l["tries"]
            ok, n = l["right"], l["n"]
            p = ok / n
            half = 100 * 1.96 * (p * (1 - p) / n) ** .5
            self.live, self.half = f"{100 * p:.1f}%", f"{half:.1f}%"
            self.live_ci = f"{100 * p:.1f} ± {half:.1f}%"
            self.live_n, self.live_ok = str(n), str(ok)
            self.a, self.b = pct(*l["A"]), pct(*l["B"])
            s = l["signs"]
            best = max(s, key=lambda k: sum(s[k]))
            low = min(s, key=lambda k: sum(s[k]))
            self.best, self.low = f"{best} ({pct(sum(s[best]), 2 * l['tries'])})", f"{low} ({pct(sum(s[low]), 2 * l['tries'])})"
            self.n80 = str(sum(sum(v) / (2 * l["tries"]) >= .8 for v in s.values()))
            self.side = "above" if p >= .85 else "below"
        else:
            self.tries = 10
            self.live = self.live_ci = V("live test, %")
            self.half, self.live_n, self.live_ok = V("±"), "{{400}}", V("right tries")
            self.a, self.b, self.best, self.low = V("A, %"), V("B, %"), V("best sign"), V("lowest sign")
            self.n80, self.side = V("how many"), V("above or below")
        if r:
            self.word, self.speech = f"{figs.mean(r['word']):.2f} s", f"{figs.mean(r['speech']):.2f} s"
            self.word_sd = f"{figs.mean(r['word']):.2f} ± {figs.stdev(r['word']):.2f} s"
            self.speech_sd = f"{figs.mean(r['speech']):.2f} ± {figs.stdev(r['speech']):.2f} s"
            self.filmed, self.valid = str(r["filmed"]), str(len(r["word"]))
        else:
            self.word = self.word_sd = V("filmed, s")
            self.speech = self.speech_sd = V("filmed, s")
            self.filmed, self.valid = "{{30}}", V("clear trials")
        if w:
            self.g, self.g_sd = f"{w['whole']:.1f} g", f"{w['whole']:.1f} ± {w['scale']:.1f} g"
            self.newton = f"{w['whole'] / 1000 * 9.81:.2f} N"
            self.kg, self.load = f"{w['whole'] / 1000:.4f}", f"{100 * w['whole'] / 300:.0f}%"
            self.parts = [f"{w[k]:.1f} ± {e:.1f} g" for k, e in (("glove", w["scale"]), ("forearm", w["scale"]), ("straps", 2 * w["scale"]))]
        else:       # the team's earlier readings: weigh the finished glove again
            self.g, self.g_sd, self.newton, self.kg, self.load = "{{121.9 g}}", "{{121.9 ± 0.1 g}}", "{{1.20 N}}", "{{0.1219}}", "{{41%}}"
            self.parts = ["{{80.0 ± 0.1 g}}", "{{36.0 ± 0.1 g}}", "{{5.9 ± 0.2 g}}"]
        if c:
            ok, n = c["online"][0] + c["offline"][0], c["online"][1] + c["offline"][1]
            self.saved, self.sent, self.saved_p = str(ok), str(n), f"{100 * ok / n:.0f}%" if ok == n else pct(ok, n)
            self.offline_n, self.online_n = str(c["offline"][1]), str(c["online"][1])
        else:
            self.saved, self.sent, self.saved_p = V("saved words"), "{{200}}", V("%")
            self.offline_n = self.online_n = "{{100}}"
        blank = "{{____}}"
        self.eq_ok, self.eq_p = (self.live_ok, self.live) if l else (blank, blank + "%")
        self.eq_saved, self.eq_saved_p = (self.saved, self.saved_p) if c else (blank, blank + "%")
        self.un = f"{u['words']} in {u['minutes']} min" if u else V("__ in 6 min")
        self.ms = f"{f['decision_ms']:.1f} ms" if f.get("decision_ms") else V("decision time, ms")
        self.mistake = f.get("mistake") or V("the most common mistake and why")

    def met(self, value, ok):
        return "{{}}" if value is None else ("Yes" if ok else "No")


# ------------------------------------------------------------------ parts of the page
def bar(slide, x, y, title, icon):
    rect(slide, x, y, 746, 72, fill=NAVY, name="Bar " + title)
    if icon == "chip":
        for k in range(3):
            o = 9 * k
            line(slide, x + 17, y + 26.6 + o, x + 26, y + 26.6 + o, "FFFFFF", 3, name="icon")
            line(slide, x + 56, y + 26.6 + o, x + 65, y + 26.6 + o, "FFFFFF", 3, name="icon")
            line(slide, x + 32 + o, y + 11.6, x + 32 + o, y + 20.6, "FFFFFF", 3, name="icon")
            line(slide, x + 32 + o, y + 50.6, x + 32 + o, y + 59.6, "FFFFFF", 3, name="icon")
        rect(slide, x + 26, y + 20.6, 30, 30, line="FFFFFF", lw=3, name="icon")
        rect(slide, x + 35, y + 29.6, 12, 12, fill="FFFFFF", name="icon")
    elif icon == "heart":
        h = slide.shapes.add_shape(MSO_SHAPE.HEART, pt(x + 17), pt(y + 17), pt(43), pt(40))
        h.name = "Icon " + title
        h.fill.solid()
        h.fill.fore_color.rgb = RGBColor.from_string("FFFFFF")
        h.line.fill.background()
        h._element.remove(h._element.find(qn("p:style")))
    else:
        picture(slide, A + f"icon_{icon}.png", x + 17, y + 13, 46.4, name="Icon " + title, alt="")
    text(slide, x + 81, y, 640, P(title, 60, "left", color="FFFFFF", bold=True), "Heading " + title, h=72, anchor="ctr")


def heading(col, title, gap=8, size=25):
    q = P(title, size, "left", bold=True, lead=1.15)
    col.add(q.pitch, lambda s, y: text(s, col.x, y, col.w, q, "Heading " + title), gap)


def caption(col, words, gap=3, name="Caption"):
    q = P(words, 16.5, "left", bold=True, lead=1.18)
    h = q.height(col.w)
    col.add(h, lambda s, y: text(s, col.x, y, col.w, q, name), gap)


def missing(slide, x, y, w, h, words, name):
    r = rect(slide, x, y, w, h, fill="FFFBE0", line="C9A400", lw=1.5, dash=True, name=name)
    label(r, [P("{{" + words + "}}", 15, "center")], margin=8)


def chart(col, f, need, draw, fname, h, words, alt, out):
    """A chart from measured data, or a marked empty place as long as the data does not exist"""
    def put(s, y):
        if all(f.get(k) for k in need):
            picture(s, draw(f, os.path.join(out, fname), col.w, h), col.x, y, col.w, h, name=fname[:-4], alt=alt)
        else:
            missing(s, col.x, y, col.w, h, f"[VERIFY: {words}]", fname[:-4] + " (empty)")
    col.add(h, put, 8)


def box(slide, x, y, w, h, head, rows, fill, edge, dash=False, size=12.6):
    s = rect(slide, x, y, w, h, fill=fill, line=edge, lw=1.4, rounded=True, dash=dash, name="Box " + head)
    label(s, [P(head, size + .8, "center", bold=True, lead=1.14)] + [P(r, size, "center", lead=1.14) for r in rows], margin=1)


def fig4(slide, x, y, w):
    """Signal path: 348 x 186"""
    blue, line_c = "EAF0FA", "1F3A7A"
    box(slide, x, y + 8, 84, 56, "Sensors", ["5 flex sensors", "MPU-6050"], blue, line_c)
    box(slide, x + 102, y, 152, 72, "STM32 on the glove", ["1. Calibration: open, fist", "2. Median of a 0.5 s hold", "3. Network + 3-NN → word"], "DCEFF4", line_c)
    box(slide, x + 272, y + 14, w - 272, 44, "HC-05", ["Bluetooth"], blue, line_c)
    box(slide, x, y + 84, 134, 44, "Training (laptop)", ["on the recorded signs"], "FFF6E2", "B07818", dash=True)
    box(slide, x + 212, y + 136, w - 212, 50, "Phone app (Android)", ["shows and speaks the word"], "FBE9DF", "B5490F", size=12)
    box(slide, x, y + 138, 130, 46, "Adafruit IO (cloud)", ["saves every word"], "EDF0F6", line_c)
    n = "Arrow"
    line(slide, x + 84, y + 36, x + 101, y + 36, line_c, 1.6, True, name=n)
    line(slide, x + 254, y + 36, x + 271, y + 36, line_c, 1.6, True, name=n)
    line(slide, x + 310, y + 58, x + 310, y + 135, line_c, 1.6, True, name=n)
    line(slide, x + 134, y + 98, x + 160, y + 73, "B07818", 1.6, True, dash=True, name=n)
    line(slide, x + 212, y + 161, x + 131, y + 161, line_c, 1.6, True, name=n)
    text(slide, x + 160, y + 80, 60, P("//model//", 13, "left", color="8A5A0C"), "Label model", wrap=False)
    text(slide, x + 244, y + 88, 62, P("//word//", 13, "right", color=line_c), "Label word")
    text(slide, x + 134, y + 143, 76, P("//internet//", 13, "center", color=line_c), "Label internet")
    return 188


def fig12(slide, x, y, w):
    """How each word is saved: 292 x 100"""
    c = "1F3A7A"
    box(slide, x, y, 82, 40, "Word arrives", ["by Bluetooth"], "DCEFF4", c, size=11.6)
    box(slide, x + 100, y, 82, 40, "Shown and", ["spoken"], "DCEFF4", c, size=11.6)
    box(slide, x + 208, y, w - 208, 40, "Adafruit IO", ["saves it"], "EDF0F6", c, size=11.6)
    box(slide, x + 88, y + 62, 106, 38, "Kept on the phone", ["until it is online"], "FBE9DF", "B5490F", size=11.6)
    line(slide, x + 82, y + 20, x + 99, y + 20, c, 1.5, True)
    line(slide, x + 182, y + 20, x + 207, y + 20, c, 1.5, True)
    line(slide, x + 141, y + 40, x + 141, y + 61, "B5490F", 1.5, True)
    line(slide, x + 194, y + 81, x + 250, y + 81, "B5490F", 1.5)
    line(slide, x + 250, y + 81, x + 250, y + 41, "B5490F", 1.5, True)
    text(slide, x + 60, y + 43, 77, P("//no internet//", 11.5, "right", color="8F3A0C"), "Label offline")
    text(slide, x + 198, y + 85, 80, P("//online again//", 11.5, "left", color="8F3A0C"), "Label online")
    return 100


def fit(make, sizes):
    """The first (largest) sizes with which the column fits"""
    for v in sizes:
        c = make(*v)
        if c.needed() <= c.y1 - c.y0:
            break
    print("size", v, end=" ")
    return c


# ------------------------------------------------------------------ the poster
def build(facts, path):
    f, w, only = facts, Words(facts), needs(facts)
    r, share = f.get("response"), f.get("cloud")
    mw, ms = (figs.mean(r["word"]), figs.mean(r["speech"])) if r else (None, None)
    out = os.path.splitext(os.path.abspath(path))[0] + "_figures"
    os.makedirs(out, exist_ok=True)
    prs = Presentation()
    prs.slide_width, prs.slide_height = Emu(39_600_000), Emu(28_800_000)      # 110 x 80 cm
    s = prs.slides.add_slide(prs.slide_layouts[6])
    s.background.fill.solid()
    s.background.fill.fore_color.rgb = RGBColor.from_string("203864")
    W = 3118.14
    picture(s, A + "header.jpg", 0, 0, W, 516.7, name="Header picture", alt="")
    picture(s, A + "logo_ministry.png", 40, 3, 330, 330, name="Logo of the ministry", alt="Logo of the Ministry of Education and Technical Education")
    picture(s, A + "logo_school.png", 2748, 3, 330, 330, name="Logo of the school", alt="Logo of New Cairo STEM School")
    cream = "F3F3E0"
    from lib import _run
    box_t = s.shapes.add_textbox(pt(500), pt(10), pt(W - 1000), pt(140))
    box_t.name = "Title"
    tf = box_t.text_frame
    tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
    p = tf.paragraphs[0]
    p._p.get_or_add_pPr().set("algn", "ctr")
    _run(p, "Signova: ", 115, True, False, False, False, "45D0E8")
    _run(p, "ASL Recognition Glove", 115, True, False, False, False, cream)
    for y, words, size in ((139, "New Cairo STEM School    2026/2027    Grade 12 – Semester 1 – Group 30302", 48),
                           (205, "Abdullah Hussien – AL Hussien Mohamed – Elsayed Waleed", 48),
                           (270, "Keywords: Sign language – Flex sensors – STM32 – Edge AI – IoT", 46)):
        q = P(words, size, "center", color=cream, bold=True)
        q.runs = [(words, True, False, False, False)]
        text(s, 400, y, W - 800, q, "Header line")
    X = [22, 798, 1574, 2350]
    for i, x in enumerate(X):
        rect(s, x, 340, 746, 1885.9, fill="FFFFFF", name=f"Column {i + 1}")

    # ---------------------------------------------------------------- column 1
    bar(s, 22, 340, "Abstract", "abstract")
    def abstract(size):
        c = Column(39, 712, 422, 766, stretch=0)
        c.text(P("Egypt’s Grand Challenges include increasing the industrial and agricultural base, solving public health issues, and "
                 "improving the scientific and technological environment. The last two meet when a signing patient cannot explain symptoms "
                 "to a doctor. The Purpose of the study is to develop a wearable glove that translates American Sign Language into text and "
                 "speech. The Chosen solution connects five homemade piezoresistive flex sensors and a motion sensor to a microcontroller "
                 "whose AI model classifies each sign and sends its word to a phone application. The design requirements are accuracy, "
                 "response time, weight, cloud logging, AI accuracy and safety, and they were addressed through per-wearer calibration, "
                 "filtering capacitors, forearm-mounted electronics, insulation and an offline queue. " +
                 only("The major findings are that the finger "
                      f"values alone recognized {w.t1} of the test samples and the hand’s direction raised this to {w.t2}; in live use the glove "
                      f"was right in {w.live} of the tries. The Prototype Testing Results and Conclusions support the Major conclusions: a "
                      "low-cost glove can turn basic signs into text and speech.", "test", "live"), size, first=43), "Abstract")
        return c

    c = fit(abstract, [(v / 10,) for v in range(202, 170, -2)])
    c.place(s, "abstract")

    bar(s, 22, 772.3, "Introduction", "book")
    y = 854
    q = P("Egypt’s Grand Challenges include expanding the industrial and agricultural base, addressing public health, and improving the "
          "scientific and technological environment. Signova addresses the last two by reducing the communication barrier between "
          "American Sign Language (ASL) users and healthcare professionals who do not sign.", 20, first=50)
    y += text(s, 30, y, 730, q, "Introduction 1") + 3
    q = P("Worldwide, 1.57 billion people had hearing loss in 2019, and that number is projected to increase to 2.45 billion by 2050 (GBD "
          "2019 Hearing Loss Collaborators, 2021; Fig. 1). A study of students at two schools in El-Mahalla El-Kubra, Egypt, found that "
          "9.2% of 300 students surveyed had hearing loss (Morgan et al., 2021). Deaf patients who use sign language need an intermediary "
          "to share their personal information with medical providers, which can interfere with the sharing of health information. Deaf "
          "patients who do not need an intermediary to share their personal information with medical providers may have better health "
          "outcomes.", 20)
    h = text(s, 30, y, 467, q, "Introduction 2")
    picture(s, A + "fig1.png", 505, y + 6, 255, 146.7, name="Fig. 1", alt="Bar chart: 1.57 billion people with hearing loss in 2019, 2.45 billion projected for 2050")
    text(s, 505, y + 157, 255, P("Fig. 1. Global hearing loss.", 16.5, "left", bold=True), "Caption Fig. 1")
    y += h + 3
    q = [P("The project meets the semester’s capstone challenge through sensing, edge artificial intelligence, wireless communication and "
           "cloud computing. A triboelectric glove created by researchers in Singapore achieved 91.3% accuracy in recognizing 50 words, "
           "according to Wen et al. (2021). Challenges include the need for specialized sensors and deep-learning integration in the "
           "triboelectric glove. Stretchable-yarn sensors created by researchers in China and the United States achieved 98.63% accuracy "
           "in recognizing words in less than 1 second, according to Zhou et al. (2020). Challenges include difficulty duplicating the "
           "manufacturing process in the classroom.", 20),
         P("The chosen solution involves wearable sensors and includes five custom Velostat sensors, an MPU-6050 sensor, an STM32 edge "
           "AI-enabled microcontroller, Bluetooth, and a mobile app linked to a cloud database. It costs 20 Egyptian pounds to produce "
           "each of the custom sensors and 850 Egyptian pounds for each commercial flex sensor, a 97.6% cost reduction. Design "
           "requirements include at least 85% system accuracy and 80% per-sign accuracy, a per-word display time of 1 second or less, a "
           "device weight of 300 grams or less, at least 95% cloud database storage success, at least 80% AI model accuracy on the test "
           "set, and electrical safety.", 20, before=2)]
    y += text(s, 30, y, 730, q, "Introduction 3")
    print(f"introduction ends at {y:.0f} of 1632")

    bar(s, 22, 1632.2, "Materials and methods", "chip")
    text(s, 39, 1713, 700, P("Table 1. Materials.", 16.5, "left", bold=True), "Caption Table 1")
    rows = [["Item", "Quantity", "Usage", "Picture"],
            ["STM32F401", "1", "12-bit ADC digitizes the sensor\nvoltages; classifies each sign", ""],
            ["MPU-6050", "1", "6-axis motion sensor detects\nstillness and hand direction", ""],
            ["HC-05", "1", "UART Bluetooth module sends\neach word to the phone", ""],
            ["Velostat\nsensors", f"5 (10.0 ×\n1.5 ± 0.1{NB}cm)", "Piezoresistive polymer; its\nresistance drops when bent", ""],
            ["Resistors and\ncapacitors", "5 (200 kΩ) and\n5 (100 nF)", "200 kΩ voltage dividers and\n100 nF low-pass noise filters", ""],
            ["Breadboard,\nwires", "1 and 25–30", "Solderless layout allows rapid\npart replacement", ""],
            ["Glove, strap,\ncase", "1 each", "Hold the sensors and move the\ncircuit mass to the forearm", ""]]
    table(s, 39, 1738, [140, 142, 270, 160], rows, [26] + [64] * 7, size=20, name="Table 1", align=["left"] * 4)
    for i, n in enumerate(["stm32", "mpu", "hc05", "velostat", "resistors", "breadboard", "glove"]):
        r = rect(s, 591.5, 1764.5 + 64 * i, 159, 63, fill="FFFFFF", name="Picture field")
        picture(s, A + f"part_{n}.png", 618.5, 1766 + 64 * i, 104.9, 59.9, name="Picture " + rows[i + 1][0].replace("\n", " "), alt=rows[i + 1][0].replace("\n", " "))

    # ---------------------------------------------------------------- column 2, methods
    extra = " A public glove dataset (Faisal et al., 2022) was added for training only." if f.get("extra_used") else ""
    def methods(size):
        c = Column(815, 350, 350, 1062, stretch=8)
        heading(c, "Methods", 0)
        c.text(P("The glove was built from the parts in Table 1 (Fig. 2). Each Velostat strip was placed between two aluminium-foil layers, "
                 "sealed with tape, fixed along one finger and wired to the STM32 through a 200 kΩ resistor on a breadboard strapped to the "
                 "forearm (Fig. 3). Calibration saves each finger’s reading with the hand open and in a fist. " +
                 only("To build the AI model, 2 wearers "
                      f"held each of the 20 signs {'10' if f.get('test') else '{{10}}'} times ({w.all if f.get('test') else '{{400}}'} samples). A laptop "
                      f"trained the model on {w.train if f.get('test') else '{{320}}'} of them and tested it on the other "
                      f"{w.n if f.get('test') else '{{80}}'}.{extra}", "test") + " " +
                 only("The STM32 runs the model and sends each word along the path in Fig. 4.", "live"), size), "Methods", 3)
        heading(c, "Safety precautions")
        c.text(P("All metal parts were covered with tape, and the glove was checked for bare wires and sharp edges. The sensors run on only "
                 "3.3 V.", size, "left"), "Safety", 3)
        heading(c, "Design requirements")
        c.text([P("•\u2002" + t, size, "left", before=3 if i else 0) for i, t in enumerate((
            "**Accuracy:** ≥ 85%, each sign ≥ 80%", "**Response time:** ≤ 1 s (talking pace)", "**Weight:** ≤ 300 g (less arm fatigue)",
            "**Cloud logging:** ≥ 95% (full record)", "**Safety:** no bare wires (skin safety)", "**AI model:** ≥ 80% on tests (reliability)"))],
            "Design requirements", 3)
        return c

    c = fit(methods, [(v / 10,) for v in range(200, 170, -2)])
    c.place(s, "methods, left")
    x, y = 1179, 352
    picture(s, A + "photo_glove.jpg", x, y, 348, 193.4, name="Fig. 2", alt="The glove with five taped finger sensors, wired to a breadboard with the STM32, the motion sensor and the Bluetooth module")
    y += 196
    text(s, x, y, 348, P("Fig. 2. The finished prototype.", 16.5, "left", bold=True), "Caption Fig. 2")
    y += 30
    picture(s, A + "photo_connect.jpg", x, y, 348, 193.4, name="Fig. 3", alt="Hands connecting the finger sensors of the glove to the breadboard")
    y += 196
    text(s, x, y, 348, P("Fig. 3. Connecting the sensors.", 16.5, "left", bold=True), "Caption Fig. 3")
    y += 32
    y += fig4(s, x, y, 348) + 5
    text(s, x, y, 348, P("Fig. 4. Signal path, sensors to cloud.", 16.5, "left", bold=True), "Caption Fig. 4")
    print(f"methods, right ends at {y + 20:.0f} of 1062")

    c = Column(815, 712, 1078, 1234, stretch=4)
    heading(c, "Test plan", 0)
    tr = "ten" if w.tries == 10 else str(w.tries)
    c.text(P(" ".join((
        only(f"Two wearers made each of the 20 signs {tr if f.get('live') else '{{ten}}'} times in random order, and every answer of the glove was saved, right or "
             "wrong.", "live"),
        only(f"The AI model had to recognize at least 80% of {w.n if f.get('test') else '{{80}}'} samples that it never saw in training.", "test"),
        only(f"Unwanted words were counted over {'6 min' if f.get('unwanted') else '{{6 min}}'} of six activities,", "unwanted"),
        only(f"the response time was filmed {w.filmed} times,", "response"), only("the glove was weighed three times,", "weight"), "and",
        only(f"{w.online_n} online and {w.offline_n} offline words were checked in Adafruit IO.", "cloud"))), 20), "Test plan", 3)
    c.place(s, "test plan")

    # ---------------------------------------------------------------- column 2, results
    bar(s, 798, 1243.6, "Results", "results")
    t, l, r, u = (f.get(k) for k in ("test", "live", "response", "unwanted"))

    def results(size, tf, rh):
        c = Column(815, 712, 1321, 2222, stretch=6)
        c.text([P(only(f"**Trial 1 (negative):** With the five finger values only, the model recognized {w.t1n} test samples ({w.t1}), because "
                       "several signs share a hand shape.", "test"), size),
                P(only(f"**Trial 2 (positive):** Three values for the hand’s direction were added and {w.t2n} were recognized ({w.t2}, Fig. 5).", "test") + " " +
                  only(f"In live use the glove was right in {w.live_ci} of {w.live_n} tries (Equation 1, Table 3),", "live") + " " +
                  only(f"and the word appeared after {w.word_sd} (Equation 2, Table 4):", "response"), size, before=5)], "Trials", 0)
        e1 = ["Accuracy = ", (w.eq_ok, w.live_n), f" × 100 = {w.eq_p}   (Eq. 1)"]
        e2 = ["t = t~~word~~ − t~~stop~~   (Eq. 2)"]

        def two(e, g):
            wa, wb = equation_width(e), equation_width(g)
            gap = (712 - wa - wb) / 3
            def put(sl, y):
                equation(sl, 815 + max(0, gap), y, e, name="Equation")
                equation(sl, 815 + 2 * max(4, gap) + wa, y, g, name="Equation")
            c.add(46, put, 1)
        two(e1, e2)
        c.text(P(only(f"The parts in Table 5 weigh {w.g_sd}, a load of {w.newton} on the arm (Equation 3).", "weight") + " " +
                 only(f"{w.saved} of {w.sent} words reached Adafruit IO, including those of {w.offline_n} signed offline (Equation 4):", "cloud"), size), "Weight and cloud", 1)
        two([f"W = mg = {w.kg} × 9.81 = {w.newton}   (Eq. 3)"], ["Saved = ", (w.eq_saved, w.sent), f" × 100 = {w.eq_saved_p}   (Eq. 4)"])

        rows = [["Test", "Target", "Result", "Met?"],
                ["AI model, test set", "80% or more", w.t2 if t else "{{}}", w.met(t, t and t["right"] / t["n"] >= .8)],
                ["Live accuracy", "85% or more", w.live_ci if l else "{{}}", w.met(l, l and l["right"] / l["n"] >= .85)],
                ["Word on screen", "1 s or less", w.word_sd if r else "{{}}", w.met(r, r and figs.mean(r["word"]) <= 1)],
                ["Speech starts", "1 s or less", w.speech_sd if r else "{{}}", w.met(r, r and figs.mean(r["speech"]) <= 1)],
                ["Unwanted words", "0 in 6 min", w.un if u else "{{}}", w.met(u, u and u["words"] == 0)]]

        def table2(sl, y):
            text(sl, 815, y, 470, P("Table 2. Results against the targets.", 16.5, "left", bold=True), "Caption Table 2")
            table(sl, 815, y + 21, [166, 112, 124, 62], rows, rh, tf, name="Table 2")
            fh = 21 + rh * 6 - 44  # the picture gets smaller when the table does, so its caption stays above Table 3
            if t:
                picture(sl, figs.trials(f, os.path.join(out, "Fig. 5.png"), 236, fh), 1291, y + 2, 236, fh, name="Fig. 5",
                        alt=f"Bar chart: {w.t1} of the test samples with finger values only, {w.t2} with the hand's direction")
            else:
                missing(sl, 1291, y + 3, 236, fh - 3, "[VERIFY: Fig. 5, both models on the 80 test samples]", "Fig. 5 (empty)")
            text(sl, 1291, y + fh + 4, 236, P("Fig. 5. Both trials, with 95% confidence intervals.", 16.5, "left", bold=True), "Caption Fig. 5")
        c.add(21 + rh * 6, table2, 4)

        sg = l["signs"] if l else {}
        order = sorted(SIGNS, key=lambda k: (-sum(sg[k]), SIGNS.index(k))) if l else SIGNS
        half = [["Sign", "A", "B", "Accuracy"] * 2]
        for i in range(10):
            row = []
            for k in (order[i], order[i + 10]):
                row += [k] + ([str(sg[k][0]), str(sg[k][1]), f"{100 * sum(sg[k]) / (2 * w.tries):.0f}%"] if l else ["{{}}"] * 3)
            half.append(row)

        def table3(sl, y):
            text(sl, 815, y, 712, P(f"Table 3. Right answers in the live test (wearers A and B, {w.tries} tries of each sign).", 16.5, "left", bold=True), "Caption Table 3")
            table(sl, 815, y + 21, [150, 50, 50, 106] * 2, half, rh, tf, name="Table 3", bold_cols=(0, 4), align=["left", "center", "center", "center"] * 2)
        c.add(21 + rh * 11, table3, 4)

        if r:
            k = len(r["word"])
            cut = [0, round(k / 3), round(2 * k / 3), k]
            rt = [[f"{a + 1}–{b}", f"{figs.mean(r['word'][a:b]):.2f}", f"{figs.mean(r['speech'][a:b]):.2f}"] for a, b in zip(cut, cut[1:])]
            rt += [["Average", w.word_sd[:-2], w.speech_sd[:-2]]]
        else:
            rt = [[n, "{{}}", "{{}}"] for n in ("1–10", "11–20", "21–30", "Average")]

        def table45(sl, y):
            text(sl, 815, y, 348, P(f"Table 4. Mean of {w.valid} clear trials of {w.filmed}." if r else "Table 4. Mean times of the filmed trials.", 16.5, "left", bold=True), "Caption Table 4")
            table(sl, 815, y + 21, [92, 126, 130], [["Readings", "Word (s)", "Speech (s)"]] + rt, rh, tf, name="Table 4", last_bold=True)
            text(sl, 1179, y, 348, P("Table 5. Weight of the glove.", 16.5, "left", bold=True), "Caption Table 5")
            table(sl, 1179, y + 21, [216, 132], [["Measurement", "Result"], ["Glove and sensors", w.parts[0]], ["Forearm part", w.parts[1]],
                  ["Straps and wires", w.parts[2]], ["Whole glove", w.g_sd]], rh, tf, name="Table 5")
        c.add(21 + rh * 5, table45, 4)
        return c

    c = fit(results, [(20, 19, 24.8), (19.5, 18.6, 24.2), (19, 18.2, 23.7), (18.5, 17.8, 23.2), (18, 17.4, 22.7)])
    c.place(s, "results")

    # ---------------------------------------------------------------- column 3, analysis
    bar(s, 1574, 340, "Analysis", "analysis")

    def analysis(size):
        c = Column(1591, 405, 420, 2030, stretch=9)
        T = lambda words, **k: P(words, size, **k)
        c.text(T("Signova addresses the Grand Challenges in health and technology in Egypt by helping signing patients communicate with their "
                 "doctors.", first=30), "Analysis intro", 0)
        heading(c, "How the glove and its AI work")
        c.text(T("Each sensor is a strip of Velostat between two sheets of aluminium foil, sealed with electrical tape (Fig. 2). Velostat is a "
                 "plastic sheet filled with tiny particles of carbon, and current passes through it from one foil to the other. When the finger "
                 "bends, the sheet is pressed and the particles make more contact, so the resistance falls. The sensor and a 200 kΩ resistor "
                 "form the voltage divider in Fig. 6; lower resistance leads to higher output voltage:"), "How it works 1", 2)

        def eq(parts, h=44):
            c.add(h, lambda sl, y: equation(sl, c.x + (c.w - equation_width(parts, 18.5)) / 2, y - 1, parts, 18.5, "Equation"), 1)
        eq(["V~~out~~ = 3.3 × ", ("200", "200 + R~~flex~~"), "   (Eq. 5)"])
        c.text(T("The STM32 ADC converts the voltage into an integer N from 0 to 4095. Calibration scales N to a bend value B, from 0 (open "
                 "hand) to 1 (fist):"), "How it works 2", 1)
        eq(["N = ", ("V~~out~~", "3.3"), " × 4095   (Eq. 6)"])
        eq(["B = ", ("N − N~~open~~", "N~~fist~~ − N~~open~~"), "   (Eq. 7)"])
        c.text(T("For example, lowering the resistance from 200 kΩ to 100 kΩ raises V~~out~~ from 1.65 V to 2.20 V and N from 2048 to 2730 "
                 "(Fig. 7). The curve is steepest at low resistances, so a bent finger changes N the most. The 100 nF capacitor and the resistors "
                 "form a low-pass filter (16–24 Hz) that blocks fast noise but not finger movements."), "How it works 3", 1)
        c.text(T("**AI model:** The model answers only when the gyroscope shows that the hand is still for 0.5 s. It uses eight values: the bend "
                 "of the five fingers and the direction of the hand (three values from pitch and roll). A neural network with hidden layers of 32 "
                 "and 16 neurons gives each sign a confidence, and the three most similar recorded samples vote (3-NN). The score is 70% network "
                 "and 30% votes; below 50% the glove stays silent. Signova runs its model on the glove’s own microcontroller, as DelPreto et al. "
                 f"(2022) did with an LSTM network. One decision takes {w.ms}."), "AI model", 4)
        heading(c, "Trial 1 and Trial 2")
        c.text(T(only(f"In Trial 1 the model used only the five finger values. Signs with the same hand shape, such as {w.pair}, gave almost the same "
                      f"five numbers, so only {w.t1} of the test samples were recognized. In Trial 2 the motion sensor added the direction of the hand: "
                      f"the same shape held in another direction now gives different numbers, and {w.t2} were recognized (Fig. 5). Both trials used the "
                      "same recordings, so the direction values caused the change.", "test")), "Trial analysis", 2)
        heading(c, "Results of each design requirement")
        if l:
            fig8 = f"In Fig. 8, {w.n80} of the 20 signs reach 80%; the best is {w.best} and the lowest {w.low}. Wearer A scored {w.a} and wearer B {w.b} (Fig. 9)."
            acc = f"the ± is the 95% confidence interval, 1.96 × √({l['right'] / l['n']:.3f} × {1 - l['right'] / l['n']:.3f} / {l['n']})."
        else:
            fig8 = f"In Fig. 8, {w.n80} of the 20 signs reach 80%; the best is {w.best} and the lowest {w.low}. Wearer A scored {w.a} and wearer B {w.b} (Fig. 9)."
            acc = "the ± is the 95% confidence interval, 1.96 × √(p(1 − p) / n)."
        if r:
            t2 = (f"The word appears after {w.word}, {'inside' if mw <= 1 else 'over'} the 1 s limit, and speech starts after {w.speech}, "
                  f"{'also inside it' if ms <= 1 and mw <= 1 else 'inside it' if ms <= 1 else 'over it'} (Fig. 10). ")
            lag = f"{ms - mw:.2f} s later on average (Fig. 11)"
        else:
            t2 = f"The word appears after {w.word} and speech starts after {w.speech}, against a limit of 1 s (Fig. 10). "
            lag = V("s") + " later on average (Fig. 11)"
        lost = (f"All {w.sent} words were saved (Fig. 12). " if share and w.saved == w.sent else f"{w.saved} of {w.sent} words were saved (Fig. 12). ")
        c.text([T("**1. Accuracy (85% overall, 80% per sign):** " +
                  only(f"In live use the glove was right in {w.live_ci} of the tries, {w.side} the 85% target, and in {w.t2} of the "
                       f"test samples; {acc} {fig8} {w.mistake}", "live", "test")),
                T("**2. Response time (1 s or less):** " +
                  only(f"{t2}The 0.5 s hold is the largest part:", "response") + " the hand must be still before the glove answers. The "
                  "app shows the word first and then plays a sound file that it made in advance, " + only(f"so speech starts {lag}.", "response"), before=2),
                T("**3. Weight (300 g or less):** " + only(f"The glove applies {w.newton}, which is {w.load} of the 2.94 N limit.", "weight"), before=2),
                T("**4. Cloud logging (95% or more):** " + only(lost.strip(), "cloud") + " Without internet the app keeps the words on the phone and sends them later, at most 28 a "
                  "minute, so 100 offline words need about 100 / 28 = 3.6 min.", before=2),
                T("**5. Safety (no bare wires):** Tape covers the metal parts, so no bare wire touches the skin.", before=2)], "Requirement results", 2)
        return c

    c = fit(analysis, [(v / 10,) for v in range(200, 159, -2)])
    c.place(s, "analysis, text")

    g = Column(2010.6, 292.5, 424, 2030, stretch=9)
    g.add(292.5 * 534 / 1217, lambda sl, y: picture(sl, A + "old_fig6.png", g.x, y, 292.5, name="Fig. 6",
          alt="Circuit: 3.3 V, flex sensor, output to the STM32 ADC, 200 kilo-ohm resistor and 100 nanofarad capacitor to ground"), 0)
    caption(g, "Fig. 6. Circuit of one finger.")
    g.add(164, lambda sl, y: picture(sl, figs.curve(os.path.join(out, "Fig. 7.png"), 292.5, 164), g.x, y, 292.5, 164, name="Fig. 7",
          alt="Curve of the ADC reading against the sensor resistance: 2730 at 100 kilo-ohm, 2048 at 200 kilo-ohm"), 8)
    caption(g, "Fig. 7. Reading N calculated from Equations 5 and 6.")
    chart(g, f, ["live"], figs.signs, "Fig. 8.png", 292, "Fig. 8, drawn from the live test: accuracy of each sign", "Accuracy of each sign with 95% confidence intervals", out)
    caption(g, "Fig. 8. Accuracy of each sign with 95% confidence intervals.")
    chart(g, f, ["live"], figs.wearers, "Fig. 9.png", 196, "Fig. 9, drawn from the live test: wearer A against wearer B", "Right answers of wearer A against wearer B", out)
    caption(g, "Fig. 9. Wearer A against wearer B for each sign (number = signs).")
    chart(g, f, ["response"], figs.times, "Fig. 10.png", 182, "Fig. 10, drawn from the filmed trials: mean times", "Mean time until the word is on the screen and until speech starts", out)
    caption(g, "Fig. 10. Response time (mean ± SD).")
    chart(g, f, ["response"], figs.pairs, "Fig. 11.png", 196, "Fig. 11, drawn from the filmed trials: every trial", "Speech time against word time of every trial", out)
    caption(g, f"Fig. 11. Speech time against word time in each of the {w.valid + ' ' if r else ''}filmed trials.")
    g.add(100, lambda sl, y: fig12(sl, g.x, y, 292.5), 10)
    caption(g, "Fig. 12. How each word is saved.")
    g.place(s, "analysis, figures")

    q = P("Learning transfer", 25, "left", bold=True, lead=1.15)
    text(s, 1591, 2036, 700, q, "Heading Learning transfer")
    table(s, 1591, 2067, [118, 594], [["Subject", "Capstone connection"],
          ["Physics", "PH.3.04 (Communication): helped send the word to the phone.\nPH.3.05 (Encoding): helped turn voltage into a digital number."],
          ["Mechanics", "ME.3.03 (Angular velocity): helped detect when the hand is still."],
          ["Chemistry", "CH.3.01 (Scientific method): helped plan fair, repeated tests.\nCH.3.02 (Uncertainty): helped report each result with its error."]],
          [24.8, 47.6, 24.8, 47.6], name="Learning transfer", align=["left", "left"])

    # ---------------------------------------------------------------- column 4
    bar(s, 2350, 340, "Conclusions", "conclusions")
    def conclusions(size):
        c = Column(2362, 722, 420, 811, stretch=0)
        done = f"{w.saved} of {w.sent}" if not (share and w.saved == w.sent) else f"all {w.sent}"
        c.text(P("The public health problem this project addressed is the lack of communication between a patient who uses sign language and a doctor "
                 "who does not. Signova reduces this problem, and through it addresses Egypt’s public health and technology Grand Challenges, by "
                 "turning sign language words into text and voice on a mobile phone. " +
                 only("Data analysis found that a sign can be identified only while the "
                      f"hand is still, and that the finger values alone are not enough: they recognized {w.t1} of the test samples, against {w.t2} with the "
                      "direction of the hand.", "test") + " " +
                 only(f"In live use the glove was right in {w.live_ci} of {w.live_n} tries.", "live") + " " +
                 only(f"The word appeared after {w.word} and speech started after {w.speech}, against a target of 1 s;", "response") + " " +
                 only(f"the glove weighs {w.g};", "weight") + " " + only(f"and {done} words were stored online.", "cloud") + " The gloves of Wen et "
                 "al. (2021) and Zhou et al. (2020) reached 91.3% and 98.63%, but Signova does not need 100 recordings per new sign word, and its sensors "
                 "are handmade and easily replaced. Differences in testing of the three gloves make direct comparisons of their accuracy difficult "
                 "(Kudrinko et al., 2021). " +
                 only("Testing of Signova included 20 still signs with one hand and two users, who also recorded the training "
                      "samples; findings demonstrate a functional prototype but not full sign language translation capability or clinical use.", "test", "live") + " The "
                 "recommendation is to add moving signs and more signers.", size, first=38), "Conclusions")
        return c

    c = fit(conclusions, [(v / 10,) for v in range(202, 170, -2)])
    c.place(s, "conclusions")

    bar(s, 2350, 817.8, "Recommendation", "bulb")
    y = 900
    y += text(s, 2367, y, 712, P("Commercial flex sensors, a nine-axis motion sensor, and a printed flexible circuit were too expensive for this "
              "small prototype. Suggestions for future prototypes:", 20, "left", first=40), "Recommendation intro") + 3
    items = ["Replace homemade Velostat strips with store-bought flex sensors. Less calibration is needed.",
             "Use the BNO055 instead of the MPU-6050. The BNO055 includes a magnetometer that can help differentiate between similar hand movements.",
             "Move the circuit into a flexible sleeve and wear two gloves to sign with both hands.",
             "Record several deaf Egyptians who use sign language, with moving signs, and train a model that recognizes movement.",
             "Test the glove on deaf patients at Kasr Al-Ainy, a teaching hospital in Cairo."]
    for n, words in zip(("I.", "II.", "III.", "IV.", "V."), items):
        text(s, 2367, y, 34, P(n, 20, "left"), "Number " + n)
        y += text(s, 2403, y, 676, P(words, 20, "left"), "Recommendation " + n) + 2.5
    print(f"recommendation ends at {y:.0f} of 1181")

    bar(s, 2350, 1180.6, "Literature cited", "books")
    refs = ["DelPreto, J., Hughes, J., D’Aria, M., de Fazio, M., & Rus, D. (2022). A wearable smart glove and its application of pose and gesture "
            "detection to sign language classification. //IEEE Robotics and Automation Letters, 7//(4), 10589–10596. https://doi.org/10.1109/LRA.2022.3191232"]
    if f.get("extra_used"):
        refs += ["Faisal, M. A. A., Abir, F. F., Ahmed, M. U., & Ahad, M. A. R. (2022). Exploiting domain transformation and deep learning for hand "
                 "gesture recognition using a low-cost dataglove. //Scientific Reports, 12//, Article 21446. https://doi.org/10.1038/s41598-022-25108-2"]
    refs += ["GBD 2019 Hearing Loss Collaborators. (2021). Hearing loss prevalence and years lived with disability, 1990–2019: Findings from the Global "
             "Burden of Disease Study 2019. //The Lancet, 397//(10278), 996–1009. https://doi.org/10.1016/S0140-6736(21)00516-X",
             "Kudrinko, K., Flavin, E., Zhu, X., & Li, Q. (2021). Wearable sensor-based sign language recognition: A comprehensive review. //IEEE Reviews in "
             "Biomedical Engineering, 14//, 82–97. https://doi.org/10.1109/RBME.2020.3019769",
             "Morgan, A., El Ghor, S., Khafagy, M., & Zaghloul, H. (2021). Prevalence of hearing loss among primary school children in El-Mahalla El-Kubra "
             "District, Egypt. //Egyptian Journal of Ear, Nose, Throat and Allied Sciences, 22//(22), 1–6. https://doi.org/10.21608/ejentas.2021.94765.1417",
             "Wen, F., Zhang, Z., He, T., & Lee, C. (2021). AI enabled sign language recognition and VR space bidirectional communication using triboelectric "
             "smart glove. //Nature Communications, 12//, Article 5378. https://doi.org/10.1038/s41467-021-25637-w",
             "Zhou, Z., Chen, K., Li, X., Zhang, S., Wu, Y., Zhou, Y., Meng, K., Sun, C., He, Q., Fan, W., Fan, E., Lin, Z., Tan, X., Deng, W., Yang, J., & "
             "Chen, J. (2020). Sign-to-speech translation using machine-learning-assisted stretchable sensor arrays. //Nature Electronics, 3//(9), 571–578. "
             "https://doi.org/10.1038/s41928-020-0428-6"]
    rs = 20 if len(refs) == 6 else 18.4
    paras = [P(t, rs, "left", hang=36, before=5 if i else 0) for i, t in enumerate(refs)]
    for q in paras:                 # a doi is one unit: no spaces are inserted, no unit rule applies
        q.runs = [(t.replace(NB + "%", " %"), *k) for t, *k in q.runs]
    end = 1262 + text(s, 2367, 1262, 712, paras, "Literature")
    print(f"literature ends at {end:.0f} of 1862")

    bar(s, 2350, 1867, "Acknowledgements", "heart")
    text(s, 2367, 1949, 712, P("We thank Allah for guiding us through this project. We also thank our capstone teachers for their advice, our families for "
         "their constant support, and everyone who wore the glove and helped us test it.", 20), "Acknowledgements")
    bar(s, 2350, 2032.8, "Contact us", "book")
    text(s, 2374, 2119, 700, [P("**Abdullah Hussien:** Abdullah.3024001@stemnewcairo.moe.edu.eg", 20, "left"),
                              P("**AL Hussien Mohamed:** AlHussien.3024016@stemnewcairo.moe.edu.eg", 20, "left", before=3),
                              P("**Elsayed Waleed:** Elsayed.3024021@stemnewcairo.moe.edu.eg", 20, "left", before=3)], "Contacts")
    prs.core_properties.title = "Signova: ASL Recognition Glove"
    prs.core_properties.author = "Abdullah Hussien, AL Hussien Mohamed, Elsayed Waleed"
    prs.core_properties.subject = "Capstone poster, Group 30302"
    prs.save(path)


def contradictions(f):
    """The fixed sentences expect good results. Say which of them are wrong for these facts, so that they get rewritten."""
    t, l, r, c, u = (f.get(k) for k in ("test", "live", "response", "cloud", "unwanted"))
    if t and t["right"] <= t["fingers_right"]:
        yield "Trial 2 is not better than Trial 1: rewrite Trial 1, Trial 2, 'raised this to', 'are not enough' and 'caused the change'"
    if t and t["right"] / t["n"] < .8:
        yield "Trial 2 is below the 80% target: it is not a positive trial"
    if l and l["right"] / l["n"] < .85:
        yield "Live accuracy is below the 85% target: say so in the abstract and the conclusions, with the reason"
    if l and l["tries"] != 10:
        yield f"The live test has {l['tries']} tries of each sign and wearer, not 10"
    if r and figs.mean(r["word"]) > 1:
        yield "The word needs more than 1 s: 'the 0.5 s hold is the largest part' may be wrong"
    if r and r["filmed"] != 30:
        yield f"{r['filmed']} filmed trials, not 30"
    if u and u["words"]:
        yield "There were unwanted words: say during which activity"
    if c and sum(v[0] for v in c.values()) < .95 * sum(v[1] for v in c.values()):
        yield "Fewer than 95% of the words were saved: say why"


if __name__ == "__main__":
    facts = json.load(open(sys.argv[2])) if len(sys.argv) > 2 else {}
    build(facts, sys.argv[1])
    for words in contradictions(facts):
        print("REWRITE:", words)
