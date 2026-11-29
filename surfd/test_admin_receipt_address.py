"""P1923: a VALID receipt carrying the address join's note (a stand-in tied to a known install key, a LAN
address) shows amber "address unmeasured" on the admin run page and top 10, not green.  Runs the templates'
own JavaScript under node (skipped without it), as test_admin_association_bounds does."""
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
FAILED = []
NOTE = "signed on '198.18.40.2:27620', a proxy's stand-in (198.18.0.0/15, fake-IP DNS): ..."


def check(label, got, want):
    ok = got == want
    print("%-4s %-70s %s" % ("ok" if ok else "FAIL", label, ascii(got)))
    if not ok:
        FAILED.append(label)


def template(name):
    with open(os.path.join(HERE, "templates", name), encoding="utf-8") as fh:
        return fh.read()


def node(js, *args):
    with tempfile.TemporaryDirectory(prefix="rcptlook-") as tmp:
        path = os.path.join(tmp, "t.js")
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(js)
        out = subprocess.run(["node", path] + list(args), capture_output=True, text=True,
                             encoding="utf-8", timeout=60)
    if out.returncode:
        return "node failed: " + out.stderr.strip()[-300:]
    return json.loads(out.stdout)


def case_look():
    cases = [["VALID", ""], ["VALID", NOTE], ["FAULT", "signed on ..., which is none of this host's"],
             ["FAULT", ""]]
    for name in ("admin_run.html", "admin_top10.html"):
        text = template(name)
        start = text.find("function rcptLook(")
        check("%s: has rcptLook" % name, start >= 0, True)
        if start < 0:
            continue
        body = text[start:text.index("\n}\n", start) + 3]
        got = node(body + "console.log(JSON.stringify(%s.map(c => rcptLook(c[0], c[1]))));" % json.dumps(cases))
        check("%s: VALID / VALID with a note / FAULT / FAULT" % name, got,
              [{"word": "VALID", "cls": "up"}, {"word": "address unmeasured", "cls": "warn"},
               {"word": "FAULT", "cls": "down"}, {"word": "FAULT", "cls": "down"}])
    top = template("admin_top10.html")
    row = top[top.index("function row(r) {"):]
    check("admin_top10.html: the row's receipt pill takes rcptLook's word and colour",
          ("rcptLook(r.rverdict, r.rreason)" in row[:2000], "look.word" in row[:2000]), (True, True))


def case_run_card():
    """The receipt card's own block, rendered (the stub harness of test_receipt_angle_reasons)."""
    text = template("admin_run.html")
    block = text[text.index('  const card = document.getElementById("rcptcard");'):text.index('  renderKey(j);')]
    helpers = text[text.index("function renderReceiptAssociations("):text.index("function renderRun(")]
    js = helpers + r'''
const j = {receipt: JSON.parse(process.argv[2])};
class Element {
  constructor(tag, cls, text) { this.tag=tag; this.cls=cls || ''; this.text=text || ''; this.children=[]; }
  append(...items) { this.children.push(...items); }
  replaceChildren(...items) { this.children=items; }
}
const nodes={rcptcard:new Element('div'), rcpt:new Element('dl'), rcptsum:new Element('div')};
const document={getElementById: id=>nodes[id]};
const el=(tag,cls,text)=>new Element(tag,cls,text);
const pill=(text,cls)=>el('span','pill '+(cls||''),text);
const ANG_CLS={}, JRN_CLS={};
const fmtDate=()=> 'date';
let sum=[];
const summarise=(id, bad, ...parts)=>{sum=parts.filter(p=>p).map(p=>[p.text, p.cls]);};
''' + block + r'''
console.log(JSON.stringify({sig: [nodes.rcpt.children[1].children[0].text, nodes.rcpt.children[1].children[0].cls],
                            sum: sum[0]}));
'''
    base = {"runid": "r", "map": "m", "pub": "ab" * 32, "angles": "BLIND", "at": 1}
    for verdict, reason, word, cls in (("VALID", NOTE, "address unmeasured", "pill warn"),
                                       ("VALID", "", "VALID", "pill up"),
                                       ("FAULT", "x", "FAULT", "pill down")):
        got = node(js, json.dumps(dict(base, verdict=verdict, reason=reason)))
        check("admin_run.html card: %s%s -> %s" % (verdict, " + note" if reason else "", word), got,
              {"sig": [word, cls], "sum": [word, cls]})


def main():
    if not shutil.which("node"):
        print("SKIP: node absent")
        return 0
    for case in (case_look, case_run_card):
        try:
            case()
        except Exception as exc:
            check("%s ran to the end" % case.__name__, "%s: %s" % (type(exc).__name__, exc), "no exception")
    print("\n%d failed" % len(FAILED))
    return 1 if FAILED else 0


if __name__ == "__main__":
    sys.exit(main())
