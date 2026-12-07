vim9script
# The VSCode-style activity bar: a slim strip at the far left whose icons
# swap what the left dock shows (Explorer, Source Control, Pull Requests).
# Clicking the active icon hides the dock and leaves just the bar.

import autoload 'explorer/icons.vim'
import autoload 'explorer/git.vim'

const BUFNAME = 'explorer://activity'
const WIDTH = 4   # marker + icon + space (wide icons span icon+space) + gap

# [id, nerd glyph, unicode glyph, ascii, label]
const items = [
  ['explorer', "", '▤', 'E', 'Explorer'],
  ['search',   "", '⌕', 'S', 'Search in files'],
  ['git',      "", '⑂', 'G', 'Source Control'],
  ['prs',      "", '⇅', 'P', 'Pull Requests'],
]
# Buttons that toggle something rather than switch the dock's view,
# drawn below the views after a gap.
const tools = [
  ['agent',    "\ueb99", '✦', 'A', 'AI Agent (vim-popup-agent)'],
]
const bottom = [
  ['help',     "", '?', '?', 'Help'],
]

var bufnr: number = -1
var view: string = 'explorer'     # the dock's current view
var shown: bool = false           # is the view's panel open (vs. bar only)
var rows: dict<string> = {}       # line number -> item id

export def Enabled(): bool
  return get(g:, 'explorer_activity_bar', 1)
enddef

export def View(): string
  return view
enddef

# ── public API ───────────────────────────────────────────────────────────────

# Show the dock with `which` view (default: the last one).
export def Show(which: string = '')
  const target = which == '' ? view : which
  if target == 'search'
    explorer#Grep()
    return
  endif
  if target == 'help'
    Help()
    return
  endif
  if target == 'agent'
    ToggleAgent()
    return
  endif
  if shown && target != view
    CloseView(view)
  endif
  if !shown || target != view || !ViewOpen(target)
    if !OpenView(target)
      return
    endif
  endif
  view = target
  shown = true
  EnsureBar()
  FocusView()
enddef

# Toggle the whole dock (bar + panel), like <C-n> used to toggle the tree.
export def Toggle()
  if BarWin() != -1 || (shown && ViewOpen(view))
    Hide()
  else
    Show()
  endif
enddef

export def Hide()
  if shown
    CloseView(view)
  endif
  shown = false
  const w = BarWin()
  if w != -1
    win_execute(w, 'close')
  endif
enddef

# Clicking an icon: switch view, or collapse the panel if it's the active one.
export def Activate(id: string)
  if id == 'agent'
    ToggleAgent()
    return
  endif
  if id == view && shown && ViewOpen(view)
    CloseView(view)
    shown = false
    Render()
    return
  endif
  Show(id)
enddef

export def Refresh()
  Render()
enddef

# Re-read `git status` and redraw the badge (git-changes calls this after
# staging or committing, which don't fire any autocommand).
export def RefreshCount()
  if BarWin() != -1
    git.Refresh(getcwd(), () => Render())
  endif
enddef

# Hide the panel but keep the bar (what `q` does in a view).
export def Collapse()
  CloseView(view)
  shown = false
  Render()
enddef

# A view closed by its own keys (e.g. q in git-changes): update the marker.
def Sync()
  if shown && !ViewOpen(view)
    shown = false
  endif
  if BarWin() != -1
    Render()
  endif
enddef

# ── views ────────────────────────────────────────────────────────────────────

def GitWins(): list<number>
  return gettabinfo(tabpagenr())[0].windows->filter((_, w) =>
    getbufvar(winbufnr(w), '&filetype') == 'gitchangesfiles')
enddef

def ViewOpen(id: string): bool
  if id == 'explorer'
    return explorer#IsOpen()
  elseif id == 'git'
    return !empty(GitWins())
  elseif id == 'prs'
    return explorer#prs#IsOpen()
  endif
  return false
enddef

def OpenView(id: string): bool
  if id == 'explorer'
    explorer#OpenPanel()
  elseif id == 'git'
    if !exists('*git_changes#Toggle')
      silent! runtime autoload/git_changes.vim
    endif
    if !exists('*git_changes#Toggle')
      echohl WarningMsg | echo 'Source Control needs the vim-git-changes plugin' | echohl None
      return false
    endif
    if empty(GitWins())
      # git-changes finds the repo from the current buffer, so run it from
      # the editor area, not from the bar or another sidebar
      explorer#FocusEditor()
      git_changes#Toggle()
    endif
    if empty(GitWins())
      return false    # not a git repo; git-changes already said so
    endif
  elseif id == 'prs'
    explorer#prs#Open()
  else
    return false
  endif
  return true
enddef

def CloseView(id: string)
  if id == 'explorer'
    explorer#ClosePanel()
  elseif id == 'git'
    if !empty(GitWins()) && exists('*git_changes#Toggle')
      git_changes#Toggle()
    endif
  elseif id == 'prs'
    explorer#prs#Close()
  endif
enddef

def FocusView()
  var w = -1
  if view == 'explorer'
    w = bufwinid('explorer://tree')
  elseif view == 'git'
    w = get(GitWins(), 0, -1)
  elseif view == 'prs'
    w = bufwinid('explorer://prs')
  endif
  if w != -1
    win_gotoid(w)
    # rebuilding the bar can make Vim share out the columns again
    const width = view == 'git' ? get(g:, 'git_changes_width', 42) : g:explorer_width
    execute 'vertical resize ' .. width
  endif
enddef

# ── agent ────────────────────────────────────────────────────────────────────

def HasAgent(): bool
  if !exists('*popup_agent#Toggle')
    silent! runtime autoload/popup_agent.vim
  endif
  return exists('*popup_agent#Toggle')
enddef

def AgentOpen(): bool
  return exists('*popup_agent#IsOpen') && popup_agent#IsOpen()
enddef

def ToggleAgent()
  if !HasAgent()
    echohl WarningMsg | echo 'The agent button needs the vim-popup-agent plugin' | echohl None
    return
  endif
  # from a timer, not inside the click mapping: a terminal popup opened
  # inside a mapping doesn't get mouse events until a key is typed
  timer_start(0, (_) => {
    popup_agent#Toggle()
    timer_start(50, (_) => Render())
  })
enddef

# ── the bar ──────────────────────────────────────────────────────────────────

def BarWin(): number
  for w in gettabinfo(tabpagenr())[0].windows
    if getwinvar(w, 'explorer_activity', 0)
      return w
    endif
  endfor
  return -1
enddef

# (Re)create the bar as the leftmost, full-height window. Views open with
# `topleft` too, so after a switch the bar is rebuilt to stay outermost.
def EnsureBar()
  const old = BarWin()
  if old != -1
    win_execute(old, 'close')
  endif
  if bufnr == -1 || !bufexists(bufnr)
    bufnr = bufadd(BUFNAME)
    setbufvar(bufnr, '&buftype', 'nofile')
    setbufvar(bufnr, '&bufhidden', 'hide')
    setbufvar(bufnr, '&swapfile', 0)
    setbufvar(bufnr, '&buflisted', 0)
    bufload(bufnr)
    setbufvar(bufnr, '&modifiable', 0)
    setbufvar(bufnr, '&filetype', 'explorer_activity')
  endif
  const back = win_getid()
  execute 'noautocmd silent topleft vertical sbuffer ' .. bufnr
  execute 'vertical resize ' .. WIDTH
  w:explorer_activity = 1
  w:airline_disabled = 1
  setlocal winfixwidth winfixbuf nowrap nonumber norelativenumber signcolumn=no
  setlocal foldcolumn=0 nofoldenable nolist nocursorline nocursorcolumn colorcolumn=
  setlocal scrolloff=0 sidescrolloff=0 wincolor=ExplorerActivity
  &l:fillchars = 'eob: ,vert: '
  setlocal statusline=%#ExplorerActivity#
  if !get(b:, 'explorer_mapped', 0)
    nnoremap <buffer> <silent> <nowait> <LeftRelease> <ScriptCmd>OnClick()<CR>
    nnoremap <buffer> <silent> <nowait> <CR> <ScriptCmd>OnKey()<CR>
    nnoremap <buffer> <silent> <nowait> q <ScriptCmd>Hide()<CR>
    b:explorer_mapped = 1
  endif
  win_gotoid(back)
  Render()
enddef

def Glyph(item: list<string>): string
  const s = icons.Style()
  return s == 'nerd' ? item[1] : s == 'unicode' ? item[2] : item[3]
enddef

def PropType(group: string): string
  const name = 'explorer_' .. group
  if empty(prop_type_get(name))
    prop_type_add(name, {highlight: group, combine: true, priority: 10})
  endif
  return name
enddef

export def Render()
  if bufnr == -1 || !bufexists(bufnr)
    return
  endif
  const w = BarWin()
  const height = w != -1 ? winheight(w) : &lines - 2
  var lines: list<string> = ['']
  var props: list<list<any>> = []
  rows = {}
  const changes = git.Count()

  for it in items
    const active = shown && it[0] == view
    add(lines, (active ? '▎' : ' ') .. Glyph(it) .. '  ')
    const ln = len(lines)
    rows[ln] = it[0]
    if active
      add(props, [ln, 1, len('▎'), 'ExplorerActivityMarker'])
    endif
    const icon_col = active ? len('▎') + 1 : 2
    add(props, [ln, icon_col, len(Glyph(it)),
      active ? 'ExplorerActivityActive' : 'ExplorerActivityIcon'])
    # the spacer row under an icon carries its badge (changed-file count)
    var badge = ''
    if it[0] == 'git' && changes > 0
      # a pill like VSCode's: " 5 ", " 12 ", "99+"
      badge = changes > 99 ? '99+' : ' ' .. changes .. ' '
    endif
    add(lines, badge == '' ? '' : repeat(' ', WIDTH - len(badge)) .. badge)
    if badge != ''
      rows[len(lines)] = it[0]
      add(props, [len(lines), WIDTH - len(badge) + 1, len(badge), 'ExplorerActivityBadge'])
    endif
  endfor

  # a two-row gap, then the toggle buttons
  if HasAgent()
    add(lines, '')
    add(lines, '')
    var toggle_lines: list<number> = []
    for it in tools
      const on = it[0] == 'agent' && AgentOpen()
      add(lines, (on ? '▎' : ' ') .. Glyph(it) .. '  ')
      rows[len(lines)] = it[0]
      add(toggle_lines, len(lines))
      if on
        add(props, [len(lines), 1, len('▎'), 'ExplorerActivityMarker'])
      endif
      add(props, [len(lines), on ? len('▎') + 1 : 2, len(Glyph(it)),
        on ? 'ExplorerActivityActive' : 'ExplorerActivityIcon'])
      add(lines, '')
    endfor
    # tells vim-popup-agent that a click here closes it (its popup keeps
    # focus, so it sees the click before we do)
    setbufvar(bufnr, 'popup_agent_toggle_lines', toggle_lines)
  endif

  while len(lines) < height - len(bottom) - 1
    add(lines, '')
  endwhile
  for it in bottom
    add(lines, ' ' .. Glyph(it) .. '  ')
    rows[len(lines)] = it[0]
    add(props, [len(lines), 2, len(Glyph(it)), 'ExplorerActivityIcon'])
  endfor

  setbufvar(bufnr, '&modifiable', 1)
  silent setbufline(bufnr, 1, lines)
  silent deletebufline(bufnr, len(lines) + 1, '$')
  setbufvar(bufnr, '&modifiable', 0)
  prop_clear(1, len(lines), {bufnr: bufnr})
  for p in props
    prop_add(p[0], p[1], {length: p[2], type: PropType(p[3]), bufnr: bufnr})
  endfor
enddef

def OnClick()
  const pos = getmousepos()
  if pos.winid != BarWin()
    return
  endif
  const id = get(rows, pos.line, '')
  if id != ''
    Activate(id)
  endif
enddef

def OnKey()
  const id = get(rows, line('.'), '')
  if id != ''
    Activate(id)
  endif
enddef

def Help()
  var lines = [' Activity bar', '']
  for it in items + (HasAgent() ? tools : []) + bottom
    add(lines, $'  {Glyph(it)}  {it[4]}')
  endfor
  add(lines, '')
  add(lines, '  Click an icon to switch the sidebar;')
  add(lines, '  click the active one to hide it.')
  add(lines, '  :Dock explorer|git|prs   :DockToggle')
  add(lines, '')
  add(lines, '  In a view, press ? for its keys.')
  popup_create(lines, {
    pos: 'center', border: [], padding: [0, 1, 0, 1],
    borderchars: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'],
    highlight: 'ExplorerFinderNormal', borderhighlight: ['ExplorerFinderBorder'],
    filter: (id, _) => {
      popup_close(id)
      return true
    },
    mapping: false,
  })
enddef

# Keep the badge current as files change.
augroup ExplorerDock
  autocmd!
  autocmd BufWritePost,FocusGained,ShellCmdPost,CursorHold * RefreshCount()
  autocmd VimResized,WinResized * if BarWin() != -1 | Render() | endif
  autocmd WinClosed * timer_start(0, (_) => Sync())
augroup END
