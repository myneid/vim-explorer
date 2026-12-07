vim9script
# vim-explorer: VSCode-style file tree sidebar.

import autoload 'explorer/icons.vim'
import autoload 'explorer/git.vim'

const HEADER = 3          # title/toolbar, search box, spacer
const BUFNAME = 'explorer://tree'

var root: string = ''
var bufnr: number = -1
var expanded: dict<bool> = {}
var rows: list<dict<any>> = []        # rows[i] is drawn on line HEADER + 1 + i
var buttons: list<dict<any>> = []     # clickable toolbar ranges on line 1
var active_path: string = ''
var last_editor: number = -1
var cursor_timer: number = -1

# ── public API ───────────────────────────────────────────────────────────────

export def Open(dir: string = '')
  if dir != ''
    SetRoot(dir)
  elseif root == ''
    SetRoot(getcwd())
  endif
  if explorer#dock#Enabled()
    explorer#dock#Show('explorer')
  else
    OpenPanel()
  endif
enddef

# Open just the tree panel (the dock calls this; without the activity bar
# Open() does).
export def OpenPanel()
  if root == ''
    SetRoot(getcwd())
  endif
  if IsOpen()
    win_gotoid(WinId())
  else
    CreateWindow()
  endif
  Render()
  RefreshGit()
enddef

export def Toggle()
  const from = win_getid()
  if explorer#dock#Enabled()
    explorer#dock#Toggle()
  elseif IsOpen()
    ClosePanel()
  else
    OpenPanel()
  endif
  if g:explorer_follow && IsEditor(from) && win_id2win(from) != 0
    win_gotoid(from)
  endif
enddef

# `q` / :ExplorerClose: with the activity bar, hide the panel but keep the bar.
export def Close()
  if explorer#dock#Enabled() && explorer#dock#View() == 'explorer'
    explorer#dock#Collapse()
  else
    ClosePanel()
  endif
enddef

export def ClosePanel()
  const w = WinId()
  if w == -1
    return
  endif
  explorer#kitty#Clear()
  if len(gettabinfo(tabpagenr())[0].windows) == 1
    enew
  else
    win_execute(w, 'close')
  endif
enddef

export def Focus()
  if IsOpen()
    win_gotoid(WinId())
  else
    Open()
  endif
enddef

export def IsOpen(): bool
  return WinId() != -1
enddef

export def Root(): string
  return root == '' ? getcwd() : root
enddef

# Show the current file in the tree (expanding folders as needed).
export def Reveal(path: string = '')
  const p = path == '' ? expand('%:p') : path
  if !IsOpen()
    const from = win_getid()
    Open()
    win_gotoid(from)
  endif
  RevealPath(p, true)
enddef

# Open `path` in the editor area (never inside the tree window).
export def OpenPath(path: string, how: string = 'edit')
  var target = EditorWin()
  if target == -1
    const tw = WinId()
    if tw != -1
      win_gotoid(tw)
      execute 'rightbelow vertical new'
      ResizeTree()
    endif
    target = win_getid()
  endif
  win_gotoid(target)
  const cmd = {edit: 'confirm edit', split: 'split', vsplit: 'vsplit', tab: 'tabedit'}
  execute get(cmd, how, 'confirm edit') .. ' ' .. fnameescape(path)
enddef

export def DockViews(lead: string, _: string, _: number): list<string>
  return ['explorer', 'git', 'prs', 'search', 'agent']->filter((_, v) => v =~ '^' .. lead)
enddef

export def FocusEditor()
  const target = EditorWin()
  if target != -1
    win_gotoid(target)
  endif
enddef

export def Grep()
  FocusEditor()
  if g:explorer_grep != ''
    execute g:explorer_grep
  elseif exists(':Rg') == 2
    execute 'Rg'
  elseif exists(':Ag') == 2
    execute 'Ag'
  else
    const q = input('Search in files: ')
    if q != ''
      execute 'silent! vimgrep /' .. escape(q, '/') .. '/gj ' .. fnameescape(Root()) .. '/**'
      copen
    endif
  endif
enddef

export def Refresh()
  Render()
  RefreshGit()
enddef

# ── window & buffer ──────────────────────────────────────────────────────────

def WinId(): number
  for w in gettabinfo(tabpagenr())[0].windows
    if getwinvar(w, 'explorer_tree', 0)
      return w
    endif
  endfor
  return -1
enddef

def IsEditor(w: number): bool
  if w <= 0 || win_id2win(w) == 0 || getwinvar(w, 'explorer_tree', 0)
    return false
  endif
  const b = winbufnr(w)
  return getbufvar(b, '&buftype') == '' && !getwinvar(w, '&previewwindow')
enddef

def EditorWin(): number
  if IsEditor(last_editor) && win_id2tabwin(last_editor)[0] == tabpagenr()
    return last_editor
  endif
  for w in gettabinfo(tabpagenr())[0].windows
    if IsEditor(w)
      return w
    endif
  endfor
  return -1
enddef

def SetRoot(dir: string)
  root = fnamemodify(dir, ':p')
  if root != '/' && root[-1 :] == '/'
    root = root[: -2]
  endif
  expanded[root] = true
enddef

def ResizeTree()
  const w = WinId()
  if w != -1
    win_execute(w, 'vertical resize ' .. g:explorer_width)
  endif
enddef

def CreateWindow()
  if bufnr == -1 || !bufexists(bufnr)
    bufnr = bufadd(BUFNAME)
    setbufvar(bufnr, '&buftype', 'nofile')
    setbufvar(bufnr, '&bufhidden', 'hide')
    setbufvar(bufnr, '&swapfile', 0)
    setbufvar(bufnr, '&buflisted', 0)
    bufload(bufnr)
    setbufvar(bufnr, '&modifiable', 0)
  endif
  execute 'silent topleft vertical sbuffer ' .. bufnr
  execute 'vertical resize ' .. g:explorer_width
  w:explorer_tree = 1
  w:airline_disabled = 1
  setlocal nowrap nonumber norelativenumber signcolumn=no foldcolumn=0
  setlocal nofoldenable winfixwidth nolist nospell nocursorline nocursorcolumn
  setlocal colorcolumn= scrolloff=0 sidescrolloff=0 conceallevel=0
  setlocal wincolor=ExplorerNormal
  setlocal fillchars=eob:\ ,vert:\│
  setlocal statusline=%#ExplorerStatus#\ \ EXPLORER%=?\ help\ \ %*
  setlocal filetype=explorer
  if !getbufvar(bufnr, 'explorer_mapped', 0)
    Mappings()
    b:explorer_mapped = 1
  endif
  Autocmds()
enddef

def Mappings()
  const maps = {
    '<CR>':          'Activate("edit")',
    'o':             'Activate("edit")',
    'l':             'Expand()',
    'h':             'Collapse()',
    '<LeftRelease>': 'OnClick()',
    's':             'Activate("vsplit")',
    'i':             'Activate("split")',
    't':             'Activate("tab")',
    'p':             'Preview()',
    'a':             'NewFile()',
    'A':             'NewFolder()',
    'r':             'Rename()',
    'D':             'Delete()',
    'yy':            'CopyPath(false)',
    'yr':            'CopyPath(true)',
    'R':             'Refresh()',
    'H':             'ToggleHidden()',
    'W':             'CollapseAll()',
    'P':             'GoParent()',
    'u':             'RootUp()',
    'C':             'RootHere()',
    'O':             'RevealInFinder()',
    'f':             'explorer#finder#Open()',
    '<C-p>':         'explorer#finder#Open()',
    'S':             'Grep()',
    'q':             'Close()',
    '?':             'Help()',
  }
  for [lhs, rhs] in items(maps)
    execute $'nnoremap <buffer> <silent> <nowait> {lhs} <ScriptCmd>{rhs}<CR>'
  endfor
enddef

def Autocmds()
  augroup ExplorerTree
    autocmd!
    autocmd BufEnter * OnBufEnter()
    autocmd BufWinEnter * GuardWindow()
    autocmd WinLeave * if IsEditor(win_getid()) | last_editor = win_getid() | endif
    autocmd WinResized * if index(v:event.windows, WinId()) >= 0 | Render() | endif
    autocmd VimResized * if IsOpen() | Render() | endif
    autocmd BufWritePost,FocusGained,ShellCmdPost * if IsOpen() | Refresh() | endif
    autocmd CursorMoved explorer://tree OnCursorMoved()
    autocmd BufLeave explorer://tree explorer#kitty#Clear()
    autocmd BufEnter explorer://tree OnCursorMoved()
  augroup END
enddef

def OnBufEnter()
  if !IsOpen() || &buftype != '' || getwinvar(0, 'explorer_tree', 0)
    return
  endif
  const p = expand('%:p')
  if p == '' || p == active_path
    return
  endif
  active_path = p
  if g:explorer_follow && stridx(p, root .. '/') == 0
    RevealPath(p, false)
  else
    Render()
  endif
enddef

# Something tried to load another buffer into the tree window: put the tree
# back and show that buffer in the editor area instead.
def GuardWindow()
  if !getwinvar(0, 'explorer_tree', 0) || bufnr() == bufnr
    return
  endif
  const intruder = bufnr()
  timer_start(0, (_) => {
    const tw = WinId()
    if tw == -1 || winbufnr(tw) == bufnr
      return
    endif
    win_execute(tw, 'silent buffer ' .. bufnr)
    var target = EditorWin()
    if target == -1
      win_gotoid(tw)
      execute 'rightbelow vertical sbuffer ' .. intruder
      ResizeTree()
    else
      win_gotoid(target)
      execute 'silent buffer ' .. intruder
    endif
  })
enddef

# Quitting the last editor window also closes the tree, the activity bar and
# any other sidebar panels (git changes, pull requests), so :q / :wq exit Vim.
export def OnQuitPre()
  const cur = win_getid()
  if !IsEditor(cur)
    return
  endif
  var wins = gettabinfo(tabpagenr())[0].windows
  var editors = copy(wins)->filter((_, w) => IsEditor(w))
  if len(editors) != 1 || editors[0] != cur
    return
  endif
  explorer#kitty#Clear()
  for w in wins
    if w != cur && getbufvar(winbufnr(w), '&buftype') == 'nofile'
      win_execute(w, 'close')
    endif
  endfor
enddef

# ── tree model ───────────────────────────────────────────────────────────────

def ReadDir(dir: string): list<dict<any>>
  var entries: list<dict<any>>
  try
    entries = readdirex(dir)
  catch
    return []
  endtry
  const ignore = mapnew(g:explorer_ignore, (_, g) => glob2regpat(g))
  var out: list<dict<any>> = []
  for e in entries
    if indexof(ignore, (_, re) => e.name =~# re) >= 0
      continue
    endif
    if !g:explorer_show_hidden && e.name[0] == '.'
      continue
    endif
    const path = (dir == '/' ? '' : dir) .. '/' .. e.name
    const isdir = e.type == 'dir' || e.type == 'linkd'
    add(out, {name: e.name, path: path, isdir: isdir, link: e.type =~ '^link'})
  endfor
  sort(out, CompareEntries)
  return out
enddef

def CompareEntries(x: dict<any>, y: dict<any>): number
  if x.isdir != y.isdir
    return x.isdir ? -1 : 1
  endif
  const a = tolower(x.name)
  const b = tolower(y.name)
  return a == b ? 0 : a < b ? -1 : 1
enddef

def Walk(dir: string, depth: number)
  for e in ReadDir(dir)
    e.depth = depth
    add(rows, e)
    if e.isdir && get(expanded, e.path, false)
      Walk(e.path, depth + 1)
    endif
  endfor
enddef

# ── rendering ────────────────────────────────────────────────────────────────

def Push(b: dict<any>, text: string, group: string)
  if group != '' && text != ''
    add(b.props, [len(b.text) + 1, len(text), group])
  endif
  b.text ..= text
enddef

def Trunc(s: string, width: number): string
  if strdisplaywidth(s) <= width
    return s
  endif
  if width <= 1
    return '…'
  endif
  var t = s
  while strdisplaywidth(t) > width - 1 && t != ''
    t = strcharpart(t, 0, strchars(t) - 1)
  endwhile
  return t .. '…'
enddef

def Pad(b: dict<any>, width: number, right_width: number)
  const n = width - strdisplaywidth(b.text) - right_width
  if n > 0
    b.text ..= repeat(' ', n)
  endif
enddef

const button_defs = [
  ['search',     'Grep()',        'Search in files'],
  ['new_file',   'NewFile()',     'New file'],
  ['new_folder', 'NewFolder()',   'New folder'],
  ['refresh',    'Refresh()',     'Refresh'],
  ['collapse',   'CollapseAll()', 'Collapse folders'],
]

def HeaderLines(width: number): list<dict<any>>
  # line 1: project name + toolbar buttons
  var l1 = {text: '', props: []}
  var btext = ''
  for d in button_defs
    btext ..= ' ' .. icons.Glyph(d[0]) .. ' '
  endfor
  const title = ' ' .. Trunc(toupper(fnamemodify(root, ':t') ?? root), width - strdisplaywidth(btext) - 2)
  Push(l1, title, 'ExplorerTitle')
  Pad(l1, width, strdisplaywidth(btext))
  buttons = []
  for d in button_defs
    const seg = ' ' .. icons.Glyph(d[0]) .. ' '
    add(buttons, {start: len(l1.text) + 1, end: len(l1.text) + len(seg), action: d[1], tip: d[2]})
    Push(l1, seg, 'ExplorerButton')
  endfor

  # line 2: the clickable "search files" box
  var l2 = {text: '', props: []}
  Push(l2, ' ', '')
  const icon = icons.Glyph('search')
  const key = '^P '
  var box = {text: '', props: []}
  Push(box, ' ' .. icon .. ' ', 'ExplorerSearchIcon')
  Push(box, 'Search files…', 'ExplorerSearch')
  Pad(box, width - 2, strdisplaywidth(key))
  Push(box, key, 'ExplorerSearchKey')
  for p in box.props
    add(l2.props, [p[0] + len(l2.text), p[1], p[2]])
  endfor
  # paint the gap between label and key with the box background too
  add(l2.props, [len(l2.text) + 1, len(box.text), 'ExplorerSearch'])
  l2.text ..= box.text

  return [l1, l2, {text: '', props: []}]
enddef

def RowLine(r: dict<any>, width: number): dict<any>
  var b = {text: '', props: []}
  Push(b, ' ', '')
  if r.depth > 0
    Push(b, repeat(icons.Glyph('guide') .. ' ', r.depth), 'ExplorerIndent')
  endif
  const st = git.Get(r.path)
  const stgroup = get(git.groups, st, '')
  var badge = ''
  if st != ''
    badge = r.isdir ? ' ● ' : ' ' .. st .. ' '
  endif
  const nerd = icons.Style() == 'nerd'
  if r.isdir
    const open = get(expanded, r.path, false)
    Push(b, icons.Chevron(open) .. ' ', 'ExplorerChevron')
    if nerd
      Push(b, icons.Folder(open) .. ' ', 'ExplorerFolder')
    endif
  else
    # nerd: icon sits after the chevron column; plain styles: a coloured dot
    # takes the chevron's place, so file and folder names line up
    if nerd
      Push(b, '  ', '')
    endif
    const ic = icons.ForFile(r.name)
    Push(b, ic[0] .. ' ', ic[1])
  endif
  const avail = width - strdisplaywidth(b.text) - strdisplaywidth(badge)
  const name = Trunc(r.name .. (r.link ? ' ' .. icons.Glyph('link') : ''), max([avail, 1]))
  Push(b, name, stgroup != '' ? stgroup : (r.isdir ? 'ExplorerDir' : 'ExplorerFile'))
  Pad(b, width, strdisplaywidth(badge))
  Push(b, badge, stgroup)
  if r.path == active_path
    add(b.props, [1, len(b.text), 'ExplorerActive'])
  endif
  return b
enddef

const priorities = {ExplorerCursor: 1, ExplorerActive: 2, ExplorerSearch: 3}

def PropType(group: string): string
  const name = 'explorer_' .. group
  if empty(prop_type_get(name))
    prop_type_add(name, {highlight: group, combine: true, priority: get(priorities, group, 10)})
  endif
  return name
enddef

export def Render()
  const w = WinId()
  if bufnr == -1 || !bufexists(bufnr)
    return
  endif
  const width = w != -1 ? winwidth(w) : g:explorer_width
  const keep = CursorRow()

  rows = []
  Walk(root, 0)

  var built = HeaderLines(width)
  for r in rows
    add(built, RowLine(r, width))
  endfor

  var lines: list<string> = []
  var byGroup: dict<list<list<number>>> = {}
  var lnum = 0
  for b in built
    lnum += 1
    add(lines, b.text)
    for p in b.props
      if !has_key(byGroup, p[2])
        byGroup[p[2]] = []
      endif
      add(byGroup[p[2]], [lnum, p[0], lnum, p[0] + p[1]])
    endfor
  endfor

  setbufvar(bufnr, '&modifiable', 1)
  silent setbufline(bufnr, 1, lines)
  silent deletebufline(bufnr, len(lines) + 1, '$')
  setbufvar(bufnr, '&modifiable', 0)
  prop_clear(1, len(lines), {bufnr: bufnr})
  for [group, items] in items(byGroup)
    prop_add_list({type: PropType(group), bufnr: bufnr}, items)
  endfor

  if !empty(keep) && w != -1
    const idx = IndexOf(keep.path)
    if idx >= 0
      win_execute(w, $'cursor({HEADER + 1 + idx}, 1)')
    endif
  endif
  PaintCursor()
enddef

def PaintCursor()
  if bufnr == -1 || !bufexists(bufnr)
    return
  endif
  const t = PropType('ExplorerCursor')
  prop_remove({type: t, bufnr: bufnr, all: true})
  const w = WinId()
  if w == -1
    return
  endif
  const lnum = line('.', w)
  if lnum > HEADER && lnum <= HEADER + len(rows)
    prop_add(lnum, 1, {type: t, bufnr: bufnr, length: len(getbufline(bufnr, lnum)[0])})
  endif
enddef

def OnCursorMoved()
  PaintCursor()
  if cursor_timer != -1
    timer_stop(cursor_timer)
  endif
  cursor_timer = timer_start(120, (_) => {
    cursor_timer = -1
    explorer#kitty#Update(WinId(), CursorRow())
  })
enddef

def RefreshGit()
  git.Refresh(root, () => {
    Render()
    explorer#dock#Refresh()
  })
enddef

def IndexOf(path: string): number
  var i = 0
  for r in rows
    if r.path == path
      return i
    endif
    i += 1
  endfor
  return -1
enddef

def RevealPath(p: string, focus_row: bool)
  if stridx(p, root .. '/') != 0
    return
  endif
  var dir = fnamemodify(p, ':h')
  while len(dir) > len(root)
    expanded[dir] = true
    dir = fnamemodify(dir, ':h')
  endwhile
  active_path = p
  Render()
  const idx = IndexOf(p)
  const w = WinId()
  if idx >= 0 && w != -1
    win_execute(w, $'cursor({HEADER + 1 + idx}, 1) | normal! zz')
    PaintCursor()
  endif
enddef

# ── actions ──────────────────────────────────────────────────────────────────

def CursorRow(): dict<any>
  const w = WinId()
  if w == -1
    return {}
  endif
  const idx = line('.', w) - HEADER - 1
  return idx >= 0 && idx < len(rows) ? rows[idx] : {}
enddef

def CursorDir(): string
  const r = CursorRow()
  if empty(r)
    return root
  endif
  return r.isdir ? r.path : fnamemodify(r.path, ':h')
enddef

def Activate(how: string)
  const r = CursorRow()
  if empty(r)
    if line('.') == 2
      explorer#finder#Open()
    endif
    return
  endif
  if r.isdir
    if how == 'edit'
      expanded[r.path] = !get(expanded, r.path, false)
      Render()
    endif
  else
    OpenPath(r.path, how)
  endif
enddef

def Preview()
  const r = CursorRow()
  if !empty(r) && !r.isdir
    const tw = WinId()
    OpenPath(r.path, 'edit')
    win_gotoid(tw)
  endif
enddef

def Expand()
  const r = CursorRow()
  if empty(r)
    return
  endif
  if r.isdir
    if !get(expanded, r.path, false)
      expanded[r.path] = true
      Render()
    elseif line('.') < HEADER + len(rows)
      normal! j
    endif
  else
    Preview()
  endif
enddef

def Collapse()
  const r = CursorRow()
  if empty(r)
    return
  endif
  if r.isdir && get(expanded, r.path, false)
    expanded[r.path] = false
    Render()
    return
  endif
  const parent = fnamemodify(r.path, ':h')
  if parent != root
    expanded[parent] = false
    Render()
    const idx = IndexOf(parent)
    if idx >= 0
      cursor(HEADER + 1 + idx, 1)
    endif
  endif
enddef

def GoParent()
  const r = CursorRow()
  if !empty(r)
    const idx = IndexOf(fnamemodify(r.path, ':h'))
    if idx >= 0
      cursor(HEADER + 1 + idx, 1)
    endif
  endif
enddef

def CollapseAll()
  expanded = {}
  expanded[root] = true
  Render()
enddef

def ToggleHidden()
  g:explorer_show_hidden = !g:explorer_show_hidden
  Render()
enddef

def RootUp()
  const old = root
  SetRoot(fnamemodify(root, ':h'))
  expanded[old] = true
  Refresh()
enddef

def RootHere()
  const r = CursorRow()
  if !empty(r) && r.isdir
    SetRoot(r.path)
    execute 'cd ' .. fnameescape(root)
    Refresh()
  endif
enddef

def OnClick()
  const pos = getmousepos()
  if pos.winid != WinId()
    return
  endif
  if pos.line == 1
    for b in buttons
      if pos.column >= b.start && pos.column <= b.end
        execute b.action
        return
      endif
    endfor
  elseif pos.line == 2
    explorer#finder#Open()
  elseif pos.line > HEADER
    const r = CursorRow()
    if empty(r)
      return
    endif
    # click on a folder's chevron/icon/name toggles it; on a file opens it
    Activate('edit')
  endif
enddef

def Rel(path: string): string
  return path[len(root) + 1 :]
enddef

def NewFile()
  const dir = CursorDir()
  const prefix = dir == root ? '' : Rel(dir) .. '/'
  const name = input('New file (end with / for a folder): ', prefix, 'file')
  redraw
  if name == ''
    return
  endif
  const path = root .. '/' .. name
  if name[-1 :] == '/'
    mkdir(path, 'p')
  else
    mkdir(fnamemodify(path, ':h'), 'p')
    if !filereadable(path)
      writefile([], path)
    endif
  endif
  RevealPath(substitute(path, '/$', '', ''), true)
  RefreshGit()
  if name[-1 :] != '/'
    OpenPath(path)
  endif
enddef

def NewFolder()
  const dir = CursorDir()
  const prefix = dir == root ? '' : Rel(dir) .. '/'
  const name = input('New folder: ', prefix, 'dir')
  redraw
  if name == ''
    return
  endif
  const path = substitute(root .. '/' .. name, '/$', '', '')
  mkdir(path, 'p')
  expanded[path] = true
  RevealPath(path, true)
enddef

def Rename()
  const r = CursorRow()
  if empty(r)
    return
  endif
  const dest = input('Rename to: ', Rel(r.path), 'file')
  redraw
  if dest == '' || dest == Rel(r.path)
    return
  endif
  const newpath = root .. '/' .. substitute(dest, '/$', '', '')
  if filereadable(newpath) || isdirectory(newpath)
    echohl ErrorMsg | echo 'Already exists: ' .. dest | echohl None
    return
  endif
  mkdir(fnamemodify(newpath, ':h'), 'p')
  if rename(r.path, newpath) != 0
    echohl ErrorMsg | echo 'Rename failed' | echohl None
    return
  endif
  # follow open buffers to their new name
  for info in getbufinfo({bufloaded: 1})
    if info.name == r.path || stridx(info.name, r.path .. '/') == 0
      const nn = newpath .. info.name[len(r.path) :]
      if info.changed
        echohl WarningMsg | echo 'Buffer has unsaved changes, left as is: ' .. info.name | echohl None
        continue
      endif
      for w in info.windows
        win_execute(w, 'silent edit ' .. fnameescape(nn))
      endfor
      execute 'silent! bwipeout ' .. info.bufnr
    endif
  endfor
  RevealPath(newpath, true)
  RefreshGit()
enddef

def Delete()
  const r = CursorRow()
  if empty(r)
    return
  endif
  const trash = executable('trash')
  const what = (r.isdir ? 'folder ' : '') .. Rel(r.path)
  const msg = trash ? $'Move {what} to Trash?' : $'Permanently delete {what}?'
  if confirm(msg, "&Yes\n&No", 2) != 1
    return
  endif
  var ok: bool
  if trash
    system('trash ' .. shellescape(r.path))
    ok = v:shell_error == 0
  else
    ok = delete(r.path, r.isdir ? 'rf' : '') == 0
  endif
  if !ok
    echohl ErrorMsg | echo 'Delete failed: ' .. what | echohl None
    return
  endif
  for info in getbufinfo({bufloaded: 1})
    if (info.name == r.path || stridx(info.name, r.path .. '/') == 0) && !info.changed
      execute 'silent! bwipeout ' .. info.bufnr
    endif
  endfor
  Refresh()
enddef

def CopyPath(relative: bool)
  const r = CursorRow()
  if empty(r)
    return
  endif
  const p = relative ? Rel(r.path) : r.path
  setreg('"', p)
  silent! setreg('+', p)
  echo 'Copied: ' .. p
enddef

def RevealInFinder()
  const r = CursorRow()
  const p = empty(r) ? root : r.path
  if has('mac')
    system('open -R ' .. shellescape(p))
  elseif executable('xdg-open')
    system('xdg-open ' .. shellescape(fnamemodify(p, ':h')))
  endif
enddef

def Help()
  const lines = [
    ' Explorer keys',
    '',
    '  <CR> o click   open file / toggle folder',
    '  l / h          expand / collapse',
    '  s  i  t        open in vsplit / split / tab',
    '  p              preview (keep focus here)',
    '  a              new file  (end with / for folder)',
    '  A              new folder',
    '  r              rename / move',
    '  D              delete (to Trash)',
    '  yy / yr        copy absolute / relative path',
    '  f  <C-p>       fuzzy find file',
    '  S              search in files (grep)',
    '  R              refresh      H  toggle hidden',
    '  W              collapse all P  parent folder',
    '  u / C          root up / set root here',
    '  O              reveal in Finder',
    '  q              close',
  ]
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

# ── startup ──────────────────────────────────────────────────────────────────

export def OnVimEnter()
  if g:explorer_hijack_netrw
    silent! autocmd! FileExplorer
    augroup ExplorerHijack
      autocmd!
      autocmd BufEnter * ++nested HijackDir()
    augroup END
  endif
  if !g:explorer_open_on_start
    return
  endif
  if argc() == 0 && line2byte('$') == -1
    const editor = win_getid()
    Open()
    win_gotoid(editor)
  elseif argc() == 1 && isdirectory(argv(0))
    HijackDir()
  endif
enddef

def HijackDir()
  const d = expand('%:p')
  if d == '' || !isdirectory(d) || getwinvar(0, 'explorer_tree', 0)
    return
  endif
  const dirbuf = bufnr()
  enew
  execute 'silent! bwipeout ' .. dirbuf
  execute 'cd ' .. fnameescape(d)
  const editor = win_getid()
  Open(d)
  win_gotoid(editor)
enddef
