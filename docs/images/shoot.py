#!/usr/bin/env python3

import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs/images"
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
DATA = Path(os.environ.get("XDG_DATA_HOME", Path.home() / ".local/share")) / "nvim"
THEME = Path(os.environ.get("EVERGARDEN", DATA / "lazy/evergarden"))
BLINK = Path(os.environ.get("BLINK", DATA / "lazy/blink.cmp"))
BLINK_LIB = Path(os.environ.get("BLINK_LIB", DATA / "lazy/blink.lib"))
PARSERS = Path(os.environ.get("CRYSTAL_PARSER", DATA / "site"))
COLS = 104
TITLE_BAR = "#191E21"

INIT = """
vim.opt.runtimepath:prepend({ THEME, PARSERS, BLINK, BLINK_LIB })
vim.o.termguicolors = true
vim.o.number = true
vim.o.signcolumn = "yes"
vim.o.laststatus = 0
vim.o.cmdheight = 0
vim.o.ruler = false
vim.o.showcmd = false
vim.o.showmode = false
vim.o.swapfile = false
vim.o.shadafile = "NONE"
vim.o.winborder = "rounded"
vim.o.expandtab = true
vim.o.shiftwidth = 2
vim.opt.fillchars = { eob = " " }
vim.opt.shortmess:append("IcF")
require("evergarden").setup({ theme = { variant = "winter", accent = "green" } })
vim.cmd.colorscheme("evergarden")
vim.api.nvim_set_hl(0, "LspReferenceRead", { bg = "#37464B" })
vim.api.nvim_set_hl(0, "LspReferenceWrite", { bg = "#5A4A36" })
vim.filetype.add({ extension = { cr = "crystal" } })
vim.api.nvim_create_autocmd("FileType", {
  pattern = "crystal",
  callback = function() vim.treesitter.start() end,
})
vim.diagnostic.config({
  virtual_text = {
    prefix = "●",
    spacing = 2,
    format = function(diagnostic) return vim.split(diagnostic.message, "\\n")[1] end,
  },
  signs = false,
  severity_sort = true,
  update_in_insert = false,
})
require("blink.cmp").setup({
  keymap = { preset = "enter", ["<Tab>"] = { "select_next", "fallback" } },
  completion = {
    list = { selection = { preselect = false, auto_insert = false } },
    menu = { max_height = 9, border = "none" },
  },
  fuzzy = { implementation = "lua" },
  signature = { enabled = false },
})
vim.lsp.handlers["$/heucristic/macros"] = function(_, status)
  if status.status == "done" then vim.g.compiled = true end
end
vim.lsp.config("heucristic", {
  capabilities = require("blink.cmp").get_lsp_capabilities(),
  cmd = { SERVER },
  filetypes = { "crystal" },
  root_markers = { "shard.yml" },
  init_options = { untyped = vim.env.UNTYPED == "1", inlayHints = vim.env.HINTS == "1" },
})
vim.lsp.enable("heucristic")
vim.lsp.inlay_hint.enable(vim.env.HINTS == "1")
"""

ORDER = """\
enum Size
  Small
  Medium
  Large
end

record Drink, name : String, size : Size, price : Float64

class Order
  getter customer : String
  getter drinks : Array(Drink)
  getter note : String?

  def initialize(@customer : String, @drinks : Array(Drink), @note : String? = nil)
  end

  def add(drink : Drink) : self
    @drinks << drink
    self
  end

  def total : Float64
    drinks.sum(&.price)
  end

  def cheapest : Drink?
    drinks.min_by?(&.price)
  end

  def receipt
    drinks.map { |drink| "#{drink.name}: #{drink.price}" }
  end
end
"""

MAIN = """\
require "./order"

order = Order.new("Ada", [
  Drink.new("Flat white", :small, 4.5),
  Drink.new("Long black", :large, 5.0),
])

if drink = order.cheapest
  puts "#{drink.name} is the cheapest"
end

puts order.receipt.join("\\n")
"""

TYPING = """
order.add("Mocha")
order.note.upcase
order.drinks.first.pric

case order.drinks.first.size
in .small?  then puts "One shot"
in .medium? then puts "Two shots"
end
"""

LABEL = """
def label(order : Order) : String
  note = order.note
  note.upcase

  return "No note" unless note

  note.upcase.center(20)
end
"""

PAYMENT = """
record Cash, given : Float64
record Card, last_four : String
record Voucher, code : String

alias Payment = Cash | Card | Voucher

def describe(payment : Payment) : String
  case payment
  in Cash then "Cash, #{payment.given}"
  in Card then "Card ending #{payment.last_four}"
  end
end
"""

DISCOUNT = """\
require "./order"

abstract class Discount
  abstract def apply(price : Float64) : Float64
end

class HappyHour < Discount
  def apply(price : Float64) : Float64
    price / 2
  end
end

class Loyalty < Discount
  def initialize(@visits : Int32)
  end

  def apply(price : Float64) : Float64
    @visits > 10 ? 0.0 : price
  end
end
"""

HINTS = """
def summary(orders : Array(Order)) : Nil
  first = orders.first?
  names = orders.map(&.customer)

  orders.each_with_index do |order, index|
    total = order.total
    note = order.note || "No note"
    puts "#{index}: #{names[index]} #{total} #{note}"
  end
end
"""

RUNNING = """
def longest(order : Order) : String
  name = ""
  order.drinks.each do |drink|
    name = drink.name if drink.name.size > name.size
  end
  name
end
"""

PROJECT = {
    "shard.yml": "name: cafe\nversion: 0.1.0\n\ntargets:\n  cafe:\n    main: src/main.cr\n",
    "src/order.cr": ORDER,
    "src/main.cr": MAIN,
    "src/label.cr": 'require "./order"\n',
    "src/payment.cr": 'require "./order"\n',
    "src/summary.cr": 'require "./order"\n',
    "src/discount.cr": DISCOUNT,
}

READY = """
local client = vim.lsp.get_clients({ name = "heucristic" })[1]
if not client or not vim.g.compiled then return false end
local answer = client:request_sync("workspace/symbol", { query = "Order" }, 2000, 0)
return answer ~= nil and answer.result ~= nil and #answer.result > 0
"""

SHOTS = {
    "diagnostics": {"file": "src/main.cr", "rows": 22, "typing": TYPING, "steps": ["edit"]},
    "hover": {"file": "src/main.cr", "rows": 16, "steps": ["at:order.cheapest:6", "hover"]},
    "unknown": {"file": "src/main.cr", "rows": 14, "steps": ["at:order.receipt:6", "hover"]},
    "narrowing": {"file": "src/label.cr", "rows": 17, "typing": LABEL, "steps": ["edit", "at:note.upcase.center:0", "hover"]},
    "exhaustive": {"file": "src/payment.cr", "rows": 19, "typing": PAYMENT, "steps": ["lines", "edit"]},
    "fixed": {"file": "src/payment.cr", "rows": 19, "typing": PAYMENT, "steps": ["lines", "edit", "at:case payment:0", "fix=Add the missing branches"]},
    "signature": {"file": "src/main.cr", "rows": 20, "steps": ["signature=order.drinks << Drink.new(\"Mocha\", "]},
    "hints": {"file": "src/summary.cr", "rows": 15, "typing": HINTS, "hints": True, "steps": ["edit"]},
    "highlight": {"file": "src/summary.cr", "rows": 12, "typing": RUNNING, "steps": ["edit", "at:> name:2", "highlight"]},
    "implementations": {"file": "src/discount.cr", "rows": 27, "steps": ["at:def apply:4", "implementations"]},
    "autocast": {"file": "src/main.cr", "rows": 12, "steps": ["at::small:1", "hover"]},
    "completion": {"file": "src/main.cr", "rows": 25, "steps": ["complete=order."]},
    "constructor": {"file": "src/main.cr", "rows": 25, "steps": ["complete=Order.n"]},
    "references": {"file": "src/order.cr", "rows": 24, "steps": ["at:record Drink:7", "references"]},
    "untyped": {"file": "src/main.cr", "rows": 13, "untyped": True, "steps": ["at:order.receipt:6"]},
}


class Ext:
    def __init__(self, data):
        self.data = data


def pack(value):
    if value is None:
        return b"\xc0"
    if isinstance(value, bool):
        return b"\xc3" if value else b"\xc2"
    if isinstance(value, int):
        return struct.pack(">Bq", 0xD3, value)
    if isinstance(value, str):
        data = value.encode()
        return struct.pack(">BI", 0xDB, len(data)) + data
    if isinstance(value, list):
        return struct.pack(">BI", 0xDD, len(value)) + b"".join(map(pack, value))
    return struct.pack(">BI", 0xDF, len(value)) + b"".join(pack(k) + pack(v) for k, v in value.items())


class Unpacker:
    NUMBERS = {
        0xCA: ">f", 0xCB: ">d", 0xCC: ">B", 0xCD: ">H", 0xCE: ">I", 0xCF: ">Q",
        0xD0: ">b", 0xD1: ">h", 0xD2: ">i", 0xD3: ">q",
    }
    SIZED = {
        0xC4: (">B", "raw"), 0xC5: (">H", "raw"), 0xC6: (">I", "raw"),
        0xD9: (">B", "raw"), 0xDA: (">H", "raw"), 0xDB: (">I", "raw"),
        0xDC: (">H", "list"), 0xDD: (">I", "list"), 0xDE: (">H", "map"), 0xDF: (">I", "map"),
        0xC7: (">B", "ext"), 0xC8: (">H", "ext"), 0xC9: (">I", "ext"),
    }

    def __init__(self, stream):
        self.stream = stream

    def number(self, form):
        return struct.unpack(form, self.stream.read(struct.calcsize(form)))[0]

    def next(self):
        first = self.stream.read(1)
        if not first:
            sys.exit("nvim closed")
        tag = first[0]
        if tag < 0x80:
            return tag
        if tag >= 0xE0:
            return tag - 256
        if tag < 0x90:
            return self.sized("map", tag & 15)
        if tag < 0xA0:
            return self.sized("list", tag & 15)
        if tag < 0xC0:
            return self.sized("raw", tag & 31)
        if tag in (0xC0, 0xC2, 0xC3):
            return {0xC0: None, 0xC2: False, 0xC3: True}[tag]
        if tag in self.NUMBERS:
            return self.number(self.NUMBERS[tag])
        if 0xD4 <= tag <= 0xD8:
            return self.sized("ext", 1 << (tag - 0xD4))
        form, kind = self.SIZED[tag]
        return self.sized(kind, self.number(form))

    def sized(self, kind, size):
        if kind == "raw":
            return self.stream.read(size).decode("utf-8", "replace")
        if kind == "ext":
            return Ext(self.stream.read(size + 1))
        if kind == "list":
            return [self.next() for _ in range(size)]
        return {self.next(): self.next() for _ in range(size)}


class Screen:
    def __init__(self, rows):
        self.rows = [[(" ", 0)] * COLS for _ in range(rows)]
        self.styles = {0: {}}
        self.foreground = self.background = 0
        self.cursor = (0, 0)

    def redraw(self, events):
        for name, *calls in events:
            handle = getattr(self, name, None)
            for call in calls if handle else []:
                handle(*call)

    def default_colors_set(self, foreground, background, *_):
        self.foreground, self.background = foreground, background

    def hl_attr_define(self, id, attributes, *_):
        self.styles[id] = attributes

    def grid_clear(self, _):
        self.rows = [[(" ", 0)] * COLS for _ in self.rows]

    def grid_cursor_goto(self, _, row, column):
        self.cursor = (row, column)

    def grid_line(self, _, row, column, cells, *__):
        style = 0
        for text, *rest in cells:
            style = rest[0] if rest else style
            for _ in range(rest[1] if len(rest) > 1 else 1):
                self.rows[row][column] = (text, style)
                column += 1

    def grid_scroll(self, _, top, bottom, left, right, by, __):
        source = [list(row) for row in self.rows]
        for row in range(top, bottom):
            if top <= row + by < bottom:
                self.rows[row][left:right] = source[row + by][left:right]

    def cells(self):
        return [[self.cell(text, self.styles[style], (r, c) == self.cursor) for c, (text, style) in enumerate(row)] for r, row in enumerate(self.rows)]

    def cell(self, text, style, under_cursor):
        colour = lambda value: "#%06x" % value
        front = style.get("foreground", self.foreground)
        back = style.get("background", self.background)
        if style.get("reverse", False) != under_cursor:
            front, back = back, front
        return {
            "t": text, "f": colour(front), "b": None if back == self.background else colour(back),
            "w": style.get("bold", False), "i": style.get("italic", False),
            "u": style.get("underline", False) or style.get("undercurl", False),
            "s": colour(style.get("special", front)),
        }


class Editor:
    def __init__(self, scratch, rows, untyped, hints):
        init = scratch / "init.lua"
        names = {"THEME": THEME, "PARSERS": PARSERS, "BLINK": BLINK, "BLINK_LIB": BLINK_LIB, "SERVER": ROOT / "bin/heucristic"}
        init.write_text("".join(f"local {k} = {json.dumps(str(v))}\n" for k, v in names.items()) + INIT)
        env = {
            "PATH": os.environ["PATH"], "HOME": str(scratch / "home"), "LANG": "en_US.UTF-8",
            "NVIM_LOG_FILE": str(scratch / "nvim.log"), "UNTYPED": "1" if untyped else "0",
            "HINTS": "1" if hints else "0",
        }
        self.process = subprocess.Popen(
            ["nvim", "--embed", "--clean", "-u", str(init)], cwd=scratch / "cafe", env=env,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        )
        self.incoming = Unpacker(self.process.stdout)
        self.screen = Screen(rows)
        self.sent = 0
        self.call("nvim_ui_attach", COLS, rows, {"rgb": True, "ext_linegrid": True})

    def call(self, method, *args):
        self.sent += 1
        self.process.stdin.write(pack([0, self.sent, method, list(args)]))
        self.process.stdin.flush()
        while True:
            kind, *message = self.incoming.next()
            if kind == 2 and message[0] == "redraw":
                self.screen.redraw(message[1])
            elif kind == 1 and message[0] == self.sent:
                if message[1]:
                    sys.exit(f"{method}: {message[1]}")
                return message[2]

    def lua(self, code, *args):
        return self.call("nvim_exec_lua", code, list(args))

    def settle(self, milliseconds):
        self.lua("vim.wait(...)", milliseconds)
        self.lua("vim.cmd.redraw()")

    def open(self, path):
        self.lua("vim.cmd.edit(...)", path)
        for _ in range(120):
            if self.lua(READY):
                return
            self.settle(500)
        sys.exit("heucristic never finished indexing")

    def at(self, text, offset):
        self.lua("vim.fn.search('\\\\V' .. ...)", text)
        self.lua("local at = vim.api.nvim_win_get_cursor(0); vim.api.nvim_win_set_cursor(0, { at[1], at[2] + ... })", int(offset))

    def type(self, keys):
        for key in keys:
            self.call("nvim_input", key)
            self.settle(60)

    def step(self, step, shot):
        name, _, given = step.partition("=")
        if name.startswith("at:"):
            text, _, offset = name[3:].rpartition(":")
            self.at(text, offset)
        elif name == "hover":
            self.lua("vim.lsp.buf.hover()")
        elif name == "lines":
            self.lua("vim.diagnostic.config({ virtual_text = false, virtual_lines = true })")
        elif name == "references":
            self.lua("vim.lsp.buf.references({ includeDeclaration = false })")
        elif name == "implementations":
            self.lua("vim.lsp.buf.implementation()")
        elif name == "highlight":
            self.lua("vim.lsp.buf.document_highlight()")
        elif name == "fix":
            self.lua("local title = ...; vim.lsp.buf.code_action({ apply = true, filter = function(action) return action.title == title end })", given)
        elif name == "signature":
            self.type(["G", "o", "<CR>", *["<lt>" if key == "<" else key for key in given]])
            self.settle(800)
            self.type(["<C-e>"])
            self.lua("vim.lsp.buf.signature_help()")
        elif name == "edit":
            self.lua("vim.api.nvim_buf_set_lines(0, -1, -1, false, ...)", shot["typing"].splitlines())
            self.lua("vim.cmd.normal('G$')")
        elif name == "complete":
            self.type(["G", "o", "<CR>", *given])
            self.settle(800)
            self.type(["<Tab>"] * shot.get("tabs", 1))
        self.settle(1500)

    def close(self):
        self.process.kill()
        self.process.wait()


PAGE = """<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:transparent}canvas{display:block}</style>
<canvas id="c"></canvas><script>
const {grid, cols, rows, bg, bar, title} = DATA
const W = 9, H = 21, S = 2, PAD = 10, BAR = 34, R = 11
const w = cols * W + PAD * 2, h = rows * H + PAD * 2 + BAR
const c = document.getElementById('c'); c.width = w * S; c.height = h * S; c.style.width = w + 'px'
const x = c.getContext('2d'); x.scale(S, S)
document.fonts.load('15px "JetBrains Mono"').then(() => {
  x.beginPath(); x.roundRect(0, 0, w, h, R); x.clip()
  x.fillStyle = bg; x.fillRect(0, 0, w, h)
  x.fillStyle = bar; x.fillRect(0, 0, w, BAR)
  ;['#EC6A5E', '#F4BF4F', '#61C554'].forEach((colour, i) => {
    x.fillStyle = colour; x.beginPath(); x.arc(20 + i * 20, BAR / 2, 6, 0, 7); x.fill()
  })
  x.fillStyle = '#9AA5A3'; x.font = '600 13px -apple-system, sans-serif'; x.textBaseline = 'middle'; x.fillText(title, 82, BAR / 2 + 1)
  const at = (r, k) => [PAD + k * W, BAR + PAD + r * H]
  grid.forEach((row, r) => row.forEach((cell, k) => {
    if (cell.b) { const [X, Y] = at(r, k); x.fillStyle = cell.b; x.fillRect(X, Y, W + .5, H + .5) }
  }))
  const arms = {'─': 'lr', '│': 'ud', '├': 'udr', '┤': 'udl'}
  const arcs = {'╭': [1, 1], '╮': [-1, 1], '╰': [1, -1], '╯': [-1, -1]}
  grid.forEach((row, r) => row.forEach((cell, k) => {
    const [X, Y] = at(r, k), cx = X + W / 2, cy = Y + H / 2, t = cell.t
    if (cell.u) {
      x.strokeStyle = cell.s; x.lineWidth = 1.2; x.beginPath(); x.moveTo(X, Y + H - 2)
      x.quadraticCurveTo(X + W / 4, Y + H - 5, X + W / 2, Y + H - 2); x.quadraticCurveTo(X + W * 3 / 4, Y + H + 1, X + W, Y + H - 2); x.stroke()
    }
    if (t === ' ' || t === '') return
    x.fillStyle = x.strokeStyle = cell.f; x.lineWidth = 1.2
    if (arms[t]) {
      x.beginPath()
      for (const a of arms[t]) { x.moveTo(cx, cy); x.lineTo(a == 'l' ? X : a == 'r' ? X + W : cx, a == 'u' ? Y : a == 'd' ? Y + H : cy) }
      x.stroke()
    } else if (arcs[t]) {
      const [dx, dy] = arcs[t]
      x.beginPath(); x.moveTo(cx + dx * W / 2, cy); x.arcTo(cx, cy, cx, cy + dy * H / 2, 4.5); x.lineTo(cx, cy + dy * H / 2); x.stroke()
    } else {
      x.font = `${cell.i ? 'italic ' : ''}${cell.w ? 700 : 400} 15px "JetBrains Mono", "JetBrainsMono Nerd Font", Menlo, monospace`
      x.textBaseline = 'alphabetic'; x.fillText(t, X, Y + 15.5)
    }
  }))
})
</script>"""


def draw(screen, to, title, scratch):
    grid = screen.cells()
    data = json.dumps({"grid": grid, "cols": COLS, "rows": len(grid), "bg": "#%06x" % screen.background, "bar": TITLE_BAR, "title": title})
    page = scratch / "page.html"
    page.write_text(PAGE.replace("DATA", data, 1))
    subprocess.run(
        [CHROME, "--headless=new", "--disable-gpu", f"--user-data-dir={scratch / 'chrome'}", "--no-first-run",
         "--hide-scrollbars", "--force-device-scale-factor=2", "--default-background-color=00000000",
         "--virtual-time-budget=3000", f"--window-size={COLS * 9 + 20},{len(grid) * 21 + 54}", f"--screenshot={to}", page.as_uri()],
        check=True, capture_output=True, timeout=60,
    )
    print(to.relative_to(ROOT))


def shoot(name, shot, scratch):
    editor = Editor(scratch, shot["rows"], shot.get("untyped", False), shot.get("hints", False))
    try:
        editor.open(shot["file"])
        editor.settle(1500)
        for step in shot["steps"]:
            editor.step(step, shot)
        editor.settle(500)
        draw(editor.screen, OUT / f"{name}.png", shot["file"], scratch)
    finally:
        editor.close()


def main():
    for needed in (THEME, BLINK, BLINK_LIB, PARSERS / "parser/crystal.so", ROOT / "bin/heucristic"):
        if not needed.exists():
            sys.exit(f"{needed} is missing")
    scratch = Path(tempfile.mkdtemp(prefix="shoot.", dir="/tmp")).resolve()
    try:
        (scratch / "home").mkdir()
        (scratch / "cafe/src").mkdir(parents=True)
        for path, source in PROJECT.items():
            (scratch / "cafe" / path).write_text(source)
        for name in sys.argv[1:] or SHOTS:
            shoot(name, SHOTS[name], scratch)
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


if __name__ == "__main__":
    main()
