vim9script
# Image preview over the kitty graphics protocol, using Unicode placeholders:
# the image is sent once as a "virtual placement", and the popup's text is
# made of U+10EEEE placeholder cells that the terminal replaces with image
# pieces. Because the image travels as ordinary text it follows the popup,
# survives redraws, and works through tmux (with allow-passthrough on).
# Works in Wink, kitty and Ghostty.

import autoload 'explorer/term.vim'

const IMAGE_ID = 42                  # < 256 so it fits in a 256-colour fg
const exts = ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp', 'tiff', 'heic']
const PLACEHOLDER = "\U10EEEE"

# Row/column diacritics, index = value (kitty's rowcolumn-diacritics.txt).
const DIACRITICS = [
  0x0305, 0x030d, 0x030e, 0x0310, 0x0312, 0x033d, 0x033e, 0x033f, 0x0346, 0x034a, 0x034b, 0x034c,
  0x0350, 0x0351, 0x0352, 0x0357, 0x035b, 0x0363, 0x0364, 0x0365, 0x0366, 0x0367, 0x0368, 0x0369,
  0x036a, 0x036b, 0x036c, 0x036d, 0x036e, 0x036f, 0x0483, 0x0484, 0x0485, 0x0486, 0x0487, 0x0592,
  0x0593, 0x0594, 0x0595, 0x0597, 0x0598, 0x0599, 0x059c, 0x059d, 0x059e, 0x059f, 0x05a0, 0x05a1,
  0x05a8, 0x05a9, 0x05ab, 0x05ac, 0x05af, 0x05c4, 0x0610, 0x0611, 0x0612, 0x0613, 0x0614, 0x0615,
  0x0616, 0x0617, 0x0657, 0x0658, 0x0659, 0x065a, 0x065b, 0x065d, 0x065e, 0x06d6, 0x06d7, 0x06d8,
  0x06d9, 0x06da, 0x06db, 0x06dc, 0x06df, 0x06e0, 0x06e1, 0x06e2, 0x06e4, 0x06e7, 0x06e8, 0x06eb,
]

var popup: number = -1
var sent: bool = false
var shown_path: string = ''
var cachedir: string = ''

export def Enabled(): bool
  return get(g:, 'explorer_image_preview', 1) && !has('gui_running') && term.HasGraphics()
enddef

def Send(seq: string)
  echoraw(term.Wrap(seq))
enddef

export def Clear()
  if popup != -1
    popup_close(popup)
    popup = -1
  endif
  if sent
    Send("\e_Ga=d,d=I,i=" .. IMAGE_ID .. ",q=2\e\\")
    sent = false
  endif
  shown_path = ''
enddef

# Returns a PNG the terminal can read (converting with macOS `sips` if needed).
def AsPng(path: string): string
  if tolower(fnamemodify(path, ':e')) == 'png'
    return path
  endif
  if !executable('sips')
    return ''
  endif
  if cachedir == ''
    cachedir = fnamemodify(tempname(), ':h') .. '/explorer-previews'
    mkdir(cachedir, 'p')
  endif
  const out = cachedir .. '/' .. sha256(path .. getftime(path)) .. '.png'
  if !filereadable(out)
    system('sips -s format png ' .. shellescape(path) .. ' --out ' .. shellescape(out) .. ' >/dev/null 2>&1')
  endif
  return filereadable(out) ? out : ''
enddef

def PngSize(png: string): list<number>
  try
    const b = readblob(png, 16, 8)
    const w = (b[0] << 24) + (b[1] << 16) + (b[2] << 8) + b[3]
    const h = (b[4] << 24) + (b[5] << 16) + (b[6] << 8) + b[7]
    return [w, h]
  catch
    return [0, 0]
  endtry
enddef

def PropType(): string
  if empty(prop_type_get('explorer_image'))
    prop_type_add('explorer_image', {highlight: 'ExplorerImageId', combine: false, priority: 100})
  endif
  return 'explorer_image'
enddef

export def Update(winid: number, row: dict<any>)
  if !Enabled()
    return
  endif
  if winid == -1 || empty(row) || row.isdir || index(exts, tolower(fnamemodify(row.name, ':e'))) < 0
    Clear()
    return
  endif
  if row.path == shown_path && popup != -1
    return
  endif
  Clear()
  const png = AsPng(row.path)
  if png == ''
    return
  endif
  const [pw, ph] = PngSize(png)
  if pw <= 0 || ph <= 0
    return
  endif

  # Fit into a box of cells keeping the aspect ratio. Cells are ~2x taller
  # than wide; g:explorer_cell_px = [w, h] tunes this and caps upscaling.
  const cell = get(g:, 'explorer_cell_px', [10, 20])
  const [wy, wx] = win_screenpos(winid)
  const maxc = min([60, &columns - (wx + winwidth(winid)) - 4, len(DIACRITICS)])
  const maxr = min([24, &lines - 6, len(DIACRITICS)])
  if maxc < 8 || maxr < 4
    return
  endif
  var c = min([maxc, max([1, pw / cell[0]])])
  var r = float2nr(round(c * cell[0] * ph / (pw * cell[1] * 1.0)))
  if r > maxr
    r = maxr
    c = float2nr(round(r * cell[1] * pw / (ph * cell[0] * 1.0)))
  endif
  c = max([c, 1])
  r = max([r, 1])

  # 1. send the image as a virtual placement of c×r cells (U=1)
  const b64 = base64_encode(str2blob([png]))
  Send($"\e_Ga=T,U=1,t=f,f=100,i={IMAGE_ID},c={c},r={r},q=2;{b64}\e\\")
  sent = true

  # 2. a popup whose cells are placeholders: U+10EEEE + row + column marks
  const t = PropType()
  var lines: list<dict<any>> = []
  for y in range(r)
    var text = ''
    for x in range(c)
      text ..= PLACEHOLDER .. nr2char(DIACRITICS[y]) .. nr2char(DIACRITICS[x])
    endfor
    add(lines, {text: text, props: [{col: 1, length: len(text), type: t}]})
  endfor

  var line = wy + line('.', winid) - line('w0', winid)
  line = max([1, min([line, &lines - r - 3])])
  const name = fnamemodify(row.path, ':t')
  popup = popup_create(lines, {
    line: line, col: wx + winwidth(winid) + 1,
    minwidth: c, maxwidth: c, minheight: r, maxheight: r,
    border: [], padding: [0, 0, 0, 0],
    borderchars: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'],
    borderhighlight: ['ExplorerFinderBorder'],
    highlight: 'ExplorerFinderNormal',
    title: $' {Trunc(name, c - 2)} ',
    zindex: 200,
  })
  shown_path = row.path

  augroup ExplorerKitty
    autocmd!
    autocmd TabLeave,VimLeavePre * explorer#kitty#Clear()
  augroup END
enddef

def Trunc(s: string, w: number): string
  return strdisplaywidth(s) <= w ? s : strcharpart(s, 0, max([w - 1, 1])) .. '…'
enddef
