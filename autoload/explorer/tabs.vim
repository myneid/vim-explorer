vim9script
# Buffer tabs, like VSCode's editor tabs, drawn in Vim's own 'tabline' — no
# extra window, so nothing fights the layout the way minibufexpl-style
# buffer bars do. Clicks use 'tabline' click regions (%[Func], Vim 9.2+).

import autoload 'explorer/icons.vim'

var offset: number = 0          # first tab shown when they don't all fit
var last_active: number = -1

export def Enabled(): bool
  return get(g:, 'explorer_tabs', 1) == 1
enddef

export def Setup()
  if !Enabled()
    return
  endif
  set showtabline=2
  set tabline=%!explorer#tabs#Render()
  augroup ExplorerTabs
    autocmd!
    autocmd BufAdd,BufDelete,BufWipeout,BufFilePost,BufWritePost * Redraw()
    if exists("##BufModifiedSet")
      autocmd BufModifiedSet * Redraw()
    endif
    autocmd WinResized,WinNew,WinClosed,VimResized,BufEnter * Redraw()
    autocmd OptionSet buflisted Redraw()
  augroup END
enddef

def Redraw()
  # after the event has finished changing buffers/windows
  timer_start(0, (_) => {
    redrawtabline
  })
enddef

# ── which buffers ────────────────────────────────────────────────────────────

def IsTabBuffer(nr: number): bool
  return buflisted(nr) && getbufvar(nr, '&buftype') == ''
enddef

export def Buffers(): list<number>
  return range(1, bufnr('$'))->filter((_, n) => IsTabBuffer(n))
enddef

# The buffer the editor area is showing (the current window may be a sidebar).
def ActiveBuffer(): number
  if IsTabBuffer(bufnr())
    return bufnr()
  endif
  const alt = winbufnr(winnr('#'))
  if alt > 0 && IsTabBuffer(alt)
    return alt
  endif
  for w in gettabinfo(tabpagenr())[0].windows
    if IsTabBuffer(winbufnr(w))
      return winbufnr(w)
    endif
  endfor
  return -1
enddef

# Unique labels: the file name, plus the parent folder when two files share
# a name (index.js src/a, index.js src/b).
def Labels(bufs: list<number>): dict<list<string>>
  var names: dict<number> = {}
  for b in bufs
    const t = fnamemodify(bufname(b), ':t')
    names[t] = get(names, t, 0) + 1
  endfor
  var out: dict<list<string>> = {}
  for b in bufs
    const full = bufname(b)
    var name = fnamemodify(full, ':t')
    var dir = ''
    if name == ''
      name = 'Untitled-' .. b
    elseif names[name] > 1
      dir = fnamemodify(full, ':~:.:h:t')
      dir = dir == '.' ? '' : dir
    endif
    out[b] = [name, dir]
  endfor
  return out
enddef

# ── colours ──────────────────────────────────────────────────────────────────

def Attr(group: string, what: string, mode: string): string
  return synIDattr(synIDtrans(hlID(group)), what, mode)
enddef

# The active tab takes the editor's background, so it joins the text below.
def DefineColours()
  if hlexists('ExplorerTabActive') && get(g:, 'explorer_tabs_hl_done', 0)
    return
  endif
  var gbg = Attr('Normal', 'bg#', 'gui')
  var cbg = Attr('Normal', 'bg', 'cterm')
  gbg = gbg == '' ? '#1f1f1f' : gbg
  cbg = cbg == '' ? '235' : cbg
  execute $'hi default ExplorerTabActive cterm=bold ctermfg=255 ctermbg={cbg} gui=bold guifg=#ffffff guibg={gbg}'
  execute $'hi default ExplorerTabActiveClose ctermfg=250 ctermbg={cbg} guifg=#cccccc guibg={gbg}'
  execute $'hi default ExplorerTabActiveMarker ctermfg=33 ctermbg={cbg} guifg=#0078d4 guibg={gbg}'
  execute $'hi default ExplorerTabActiveDir ctermfg=244 ctermbg={cbg} guifg=#8a8a8a guibg={gbg}'
  g:explorer_tabs_hl_done = 1
enddef

export def ResetColours()
  g:explorer_tabs_hl_done = 0
  for g in getcompletion('ExplorerTabIcon', 'highlight')
    execute 'hi clear ' .. g
  endfor
enddef

# An icon's colour on the tab's background.
def IconGroup(group: string, active: bool): string
  const name = 'ExplorerTabIcon' .. (active ? 'A' : 'I') .. substitute(group, '\W', '', 'g')
  if !hlexists(name) || empty(hlget(name)) || get(hlget(name)[0], 'cleared', false)
    const base = active ? 'ExplorerTabActive' : 'ExplorerTab'
    const gfg = Attr(group, 'fg#', 'gui')
    const cfg = Attr(group, 'fg', 'cterm')
    const gbg = Attr(base, 'bg#', 'gui')
    const cbg = Attr(base, 'bg', 'cterm')
    execute $'hi {name}'
      .. (gfg != '' ? $' guifg={gfg}' : '') .. (cfg != '' ? $' ctermfg={cfg}' : '')
      .. (gbg != '' ? $' guibg={gbg}' : '') .. (cbg != '' ? $' ctermbg={cbg}' : '')
  endif
  return name
enddef

# ── drawing ──────────────────────────────────────────────────────────────────

# Columns left of the editor area (activity bar + sidebar), so tabs start
# above the editor like in VSCode.
def LeftPad(): number
  var col = 0
  for info in getwininfo()->filter((_, i) => i.tabnr == tabpagenr())
    # sidebars (activity bar, tree, git panel) keep a fixed width;
    # everything else, diffs and help included, is the editor area
    const editor = !getwinvar(info.winid, '&winfixwidth')
    if editor
      col = col == 0 ? info.wincol : min([col, info.wincol])
    endif
  endfor
  return col > 1 ? col - 1 : 0
enddef

def Esc(s: string): string
  return substitute(s, '%', '%%', 'g')
enddef

# One tab: [rendered text, display width]
def Tab(b: number, label: list<string>, active: bool): list<any>
  const base = active ? 'ExplorerTabActive' : 'ExplorerTab'
  const ic = icons.ForFile(label[0])
  const modified = getbufvar(b, '&modified')
  var s = $'%{b}[explorer#tabs#Click]'
  var w = 0
  if active
    s ..= '%#ExplorerTabActiveMarker#▎'
  else
    s ..= $'%#{base}# '
  endif
  w += 1
  s ..= $'%#{IconGroup(ic[1], active)}#{ic[0]} '
  w += strdisplaywidth(ic[0]) + 1
  s ..= $'%#{base}#{Esc(label[0])}'
  w += strdisplaywidth(label[0])
  if label[1] != ''
    s ..= $'%#{active ? "ExplorerTabActiveDir" : "ExplorerTabDir"}# {Esc(label[1])}'
    w += 1 + strdisplaywidth(label[1])
  endif
  s ..= $'%#{base}# '
  w += 1
  # the close button (● while modified, as in VSCode)
  s ..= $'%{b}[explorer#tabs#CloseClick]'
  s ..= $'%#{modified ? "ExplorerTabModified" .. (active ? "Active" : "") : active ? "ExplorerTabActiveClose" : "ExplorerTabClose"}#{modified ? "●" : "×"}'
  s ..= $'%#{base}# %[]'
  w += 2
  return [s, w]
enddef

export def Render(): string
  DefineColours()
  const bufs = Buffers()
  const active = ActiveBuffer()
  const labels = Labels(bufs)
  const pad = LeftPad()
  var tabpages = ''
  var tabpages_w = 0
  if tabpagenr('$') > 1
    for t in range(1, tabpagenr('$'))
      tabpages ..= $'%{t}T%#{t == tabpagenr() ? "ExplorerTabActive" : "ExplorerTab"}# {t} '
      tabpages_w += 2 + len(string(t))
    endfor
    tabpages ..= '%T'
  endif
  const avail = &columns - pad - tabpages_w

  var parts: list<list<any>> = []
  var ai = -1
  for b in bufs
    if b == active
      ai = len(parts)
    endif
    add(parts, Tab(b, labels[b], b == active))
  endfor

  # scroll so the active tab is visible, leaving room for ‹ › markers
  var total = 0
  for p in parts
    total += p[1] + 1
  endfor
  var first = 0
  var last = len(parts) - 1
  if total > avail && !empty(parts)
    if active != last_active
      last_active = active
    endif
    first = min([offset, len(parts) - 1])
    if ai >= 0 && ai < first
      first = ai
    endif
    while true
      var w = first > 0 ? 3 : 0
      last = first - 1
      while last + 1 < len(parts) && w + parts[last + 1][1] + 1 + 3 <= avail
        last += 1
        w += parts[last][1] + 1
      endwhile
      if ai < 0 || ai <= last || first >= ai
        break
      endif
      first += 1
    endwhile
    offset = first
  else
    offset = 0
  endif

  var s = ''
  if pad > 0
    s ..= '%#ExplorerTabSidebar#' .. repeat(' ', pad)
  endif
  if first > 0
    s ..= $'%#ExplorerTabMore#‹{first} '
  endif
  for i in range(first, last)
    s ..= parts[i][0]
    s ..= '%#ExplorerTabSep#' .. (i == ai || i + 1 == ai ? ' ' : '│')
  endfor
  if last < len(parts) - 1
    s ..= $'%#ExplorerTabMore# {len(parts) - 1 - last}›'
  endif
  s ..= '%#ExplorerTabFill#%='
  return s .. tabpages
enddef

# ── clicks and commands ──────────────────────────────────────────────────────

# Show buffer `nr` in the editor area, not in a sidebar.
def Show(nr: number)
  if !IsTabBuffer(bufnr()) || &winfixbuf
    var target = -1
    for w in gettabinfo(tabpagenr())[0].windows
      if getbufvar(winbufnr(w), '&buftype') == '' && !getwinvar(w, '&winfixbuf')
        target = w
        break
      endif
    endfor
    if target != -1
      win_gotoid(target)
    elseif exists('*explorer#FocusEditor')
      explorer#FocusEditor()
    endif
  endif
  execute 'buffer ' .. nr
enddef

export def Click(info: dict<any>): number
  const nr = info.minwid
  if !bufexists(nr)
    return 1
  endif
  if info.button == 'm'
    Close(nr)
  elseif info.button == 'l'
    Show(nr)
  endif
  return 1
enddef

export def CloseClick(info: dict<any>): number
  if info.button == 'l' || info.button == 'm'
    Close(info.minwid)
  endif
  return 1
enddef

# Close a buffer without closing its windows (they show the next tab).
export def Close(nr: number = 0)
  const b = nr == 0 ? ActiveBuffer() : nr
  if b <= 0 || !bufexists(b)
    return
  endif
  if getbufvar(b, '&modified')
    const choice = confirm($'Save changes to {fnamemodify(bufname(b), ":t") ?? "Untitled"}?',
      "&Save\n&Don't Save\n&Cancel", 1, 'Question')
    if choice == 1
      win_execute(bufwinid(b) != -1 ? bufwinid(b) : win_getid(), $'buffer {b} | write')
    elseif choice != 2
      return
    endif
  endif
  const others = Buffers()->filter((_, n) => n != b)
  # the tab to the right, else to the left, like VSCode
  const all = Buffers()
  const i = index(all, b)
  var next = -1
  if !empty(others)
    next = i + 1 < len(all) ? all[i + 1] : all[i - 1]
  endif
  for w in win_findbuf(b)
    win_execute(w, next != -1 ? $'buffer {next}' : 'enew')
  endfor
  execute $'silent! bdelete! {b}'
  redrawtabline
enddef

export def Next(step: number = 1)
  const bufs = Buffers()
  if empty(bufs)
    return
  endif
  var i = index(bufs, ActiveBuffer())
  i = i < 0 ? 0 : (i + step + len(bufs) * 10) % len(bufs)
  Show(bufs[i])
enddef

export def Go(n: number)
  const bufs = Buffers()
  if n >= 1 && n <= len(bufs)
    Show(bufs[n - 1])
  endif
enddef
