vim9script
# VSCode-style "Go to File" palette: a popup at the top of the screen with a
# live fuzzy match (Vim's built-in matchfuzzypos), file icons and match
# highlighting. Mouse: click a result to open it, scroll wheel to move.

import autoload 'explorer/icons.vim'

const MAX_ROWS = 14
const MAX_FILES = 300000

var popup: number = -1
var root: string = ''
var files: list<string> = []
var loading: bool = false
var job: job = null_job
var partial: string = ''
var query: string = ''
var results: list<string> = []
var positions: list<list<number>> = []
var sel: number = 0
var offset: number = 0
var width: number = 80
var redraw_timer: number = -1

var cache: dict<list<string>> = {}

export def Open(dir: string = '')
  root = dir != '' ? fnamemodify(dir, ':p') : explorer#Root()
  root = substitute(root, '/$', '', '')

  if g:explorer_finder == 'fzf' && exists(':Files') == 2
    explorer#FocusEditor()
    execute 'Files ' .. fnameescape(root)
    return
  endif

  query = ''
  sel = 0
  offset = 0
  width = min([100, &columns - 8])
  CreatePopup()
  if has_key(cache, root)
    files = cache[root]
    Filter()
  else
    files = []
  endif
  StartIndex()
enddef

def CreatePopup()
  if popup != -1
    popup_close(popup)
  endif
  popup = popup_create([], {
    line: 2,
    col: (&columns - width) / 2,
    minwidth: width, maxwidth: width,
    minheight: MAX_ROWS + 2, maxheight: MAX_ROWS + 2,
    border: [], padding: [0, 0, 0, 0],
    borderchars: ['─', '│', '─', '│', '╭', '╮', '╯', '╰'],
    borderhighlight: ['ExplorerFinderBorder'],
    highlight: 'ExplorerFinderNormal',
    title: ' Go to File ',
    zindex: 300,
    mapping: false,
    filter: OnKey,
    callback: (_, _) => {
      popup = -1
      StopIndex()
    },
  })
  Draw()
enddef

# ── file indexing (async, so huge trees never freeze Vim) ───────────────────

def Command(): list<string>
  if executable('rg')
    return ['rg', '--files', '--hidden', '--follow', '--glob', '!.git/', '--color', 'never']
  elseif executable('fd')
    return ['fd', '--type', 'f', '--hidden', '--follow', '--exclude', '.git', '--color', 'never']
  elseif executable('git') && isdirectory(root .. '/.git')
    return ['git', 'ls-files', '--cached', '--others', '--exclude-standard']
  endif
  return ['find', '.', '-type', 'f', '-not', '-path', '*/.git/*']
enddef

def StartIndex()
  StopIndex()
  var fresh: list<string> = []
  partial = ''
  loading = true
  job = job_start(Command(), {
    cwd: root,
    out_mode: 'raw',
    err_io: 'null',
    out_cb: (_, msg) => {
      const parts = split(partial .. msg, "\n", 1)
      partial = parts[-1]
      for p in parts[: -2]
        if p != ''
          add(fresh, p[0 : 1] == './' ? p[2 :] : p)
        endif
      endfor
      if len(fresh) > MAX_FILES
        StopIndex()
      endif
      if empty(files) || len(fresh) > len(files)
        files = fresh
        ScheduleFilter()
      endif
    },
    close_cb: (_) => {
      if partial != ''
        add(fresh, partial)
      endif
      loading = false
      files = fresh
      cache[root] = fresh
      ScheduleFilter()
    },
  })
enddef

def StopIndex()
  if job_status(job) == 'run'
    job_stop(job)
  endif
  loading = false
enddef

def ScheduleFilter()
  if redraw_timer != -1 || popup == -1
    return
  endif
  redraw_timer = timer_start(60, (_) => {
    redraw_timer = -1
    if popup != -1
      Filter()
    endif
  })
enddef

# ── matching ─────────────────────────────────────────────────────────────────

def Recent(): list<string>
  var out: list<string> = []
  const prefix = root .. '/'
  for f in v:oldfiles
    const p = fnamemodify(f, ':p')
    if stridx(p, prefix) == 0 && filereadable(p)
      add(out, p[len(prefix) :])
    endif
    if len(out) >= 50
      break
    endif
  endfor
  return out
enddef

def Filter()
  if query == ''
    # empty query: recently opened files first, then everything else
    const recent = Recent()
    var seen: dict<number> = {}
    for r in recent
      seen[r] = 1
    endfor
    results = recent + files[: 500]->filter((_, f) => !has_key(seen, f))
    positions = mapnew(results, (_, _) => [])
  else
    const m = matchfuzzypos(files, query, {limit: 300})
    results = m[0]
    positions = m[1]
  endif
  sel = min([sel, max([len(results) - 1, 0])])
  Draw()
enddef

# ── drawing ──────────────────────────────────────────────────────────────────

def Prop(group: string): string
  const name = 'explorer_finder_' .. group
  if empty(prop_type_get(name))
    prop_type_add(name, {highlight: group, combine: true,
      priority: group == 'ExplorerFinderSel' ? 1 : 10})
  endif
  return name
enddef

def Line(text: string, props: list<list<any>>): dict<any>
  return {text: text, props: mapnew(props, (_, p) => ({col: p[0], length: p[1], type: Prop(p[2])}))}
enddef

def Pad(s: string, w: number): string
  const n = w - strdisplaywidth(s)
  return n > 0 ? s .. repeat(' ', n) : s
enddef

def Draw()
  if popup == -1
    return
  endif
  var lines: list<dict<any>> = []

  # prompt line
  const icon = icons.Glyph('search')
  const before = ' ' .. icon .. ' '
  const input = Pad(query .. '▏', width - strdisplaywidth(before) - 1)
  add(lines, Line(before .. input .. ' ', [
    [1, len(before), 'ExplorerFinderPrompt'],
    [len(before) + 1, len(input), 'ExplorerFinderInput'],
  ]))

  # status line
  var info = ''
  if loading
    info = $' indexing… {len(files)} files'
  elseif query == ''
    info = $' recently opened · {len(files)} files'
  else
    info = $' {len(results)} matches'
  endif
  add(lines, Line(Pad(info, width), [[1, len(info), 'ExplorerFinderInfo']]))

  # keep selection visible
  if sel < offset
    offset = sel
  elseif sel >= offset + MAX_ROWS
    offset = sel - MAX_ROWS + 1
  endif

  for i in range(offset, min([offset + MAX_ROWS, len(results)]) - 1)
    add(lines, ResultLine(i))
  endfor
  if empty(results) && !loading
    add(lines, Line('   No matching files', [[1, 20, 'ExplorerFinderInfo']]))
  endif
  popup_settext(popup, lines)
enddef

# " <icon> basename  dir/path" with the fuzzy-matched characters highlighted.
def ResultLine(i: number): dict<any>
  const rel = results[i]
  const base = fnamemodify(rel, ':t')
  const dir = fnamemodify(rel, ':h')
  const dirtext = dir == '.' ? '' : dir
  const ic = icons.ForFile(base)
  var text = '  ' .. ic[0] .. ' '
  var props: list<list<any>> = [[3, len(ic[0]), ic[1]]]
  const base_col = len(text) + 1
  text ..= base .. '  '
  const dir_col = len(text) + 1
  text ..= dirtext
  add(props, [dir_col, len(dirtext), 'ExplorerFinderDir'])

  # positions are character indexes into `rel`; map them onto the line
  const base_start = strchars(rel) - strchars(base)
  for cidx in positions[i]
    var col: number
    if cidx >= base_start
      col = base_col + byteidx(base, cidx - base_start)
      add(props, [col, len(strcharpart(base, cidx - base_start, 1)), 'ExplorerFinderMatch'])
    elseif dirtext != ''
      col = dir_col + byteidx(dirtext, cidx)
      add(props, [col, len(strcharpart(dirtext, cidx, 1)), 'ExplorerFinderMatch'])
    endif
  endfor

  text = Pad(text, width)
  if i == sel
    add(props, [1, len(text), 'ExplorerFinderSel'])
  endif
  return Line(text, props)
enddef

# ── input ────────────────────────────────────────────────────────────────────

def Accept(how: string)
  if empty(results)
    return
  endif
  const path = root .. '/' .. results[sel]
  popup_close(popup)
  explorer#OpenPath(path, how)
enddef

def Move(delta: number)
  if empty(results)
    return
  endif
  sel = (sel + delta + len(results)) % len(results)
  Draw()
enddef

def OnKey(id: number, key: string): bool
  if key == "\<Esc>" || key == "\<C-c>"
    popup_close(id)
  elseif key == "\<CR>"
    Accept('edit')
  elseif key == "\<C-v>"
    Accept('vsplit')
  elseif key == "\<C-x>" || key == "\<C-s>"
    Accept('split')
  elseif key == "\<C-t>"
    Accept('tab')
  elseif key == "\<Down>" || key == "\<C-n>" || key == "\<C-j>" || key == "\<Tab>"
    Move(1)
  elseif key == "\<Up>" || key == "\<C-p>" || key == "\<C-k>" || key == "\<S-Tab>"
    Move(-1)
  elseif key == "\<PageDown>"
    Move(MAX_ROWS)
  elseif key == "\<PageUp>"
    Move(-MAX_ROWS)
  elseif key == "\<ScrollWheelDown>"
    Move(3)
  elseif key == "\<ScrollWheelUp>"
    Move(-3)
  elseif key == "\<LeftMouse>" || key == "\<LeftRelease>"
    const pos = getmousepos()
    if pos.winid != id
      if key == "\<LeftMouse>"
        popup_close(id)       # click outside closes, like VSCode
      endif
      return true
    endif
    const idx = offset + pos.line - 3
    if pos.line >= 3 && idx < len(results)
      sel = idx
      if key == "\<LeftRelease>"
        Accept('edit')
      else
        Draw()
      endif
    endif
  elseif key == "\<BS>" || key == "\<C-h>"
    query = strcharpart(query, 0, strchars(query) - 1)
    sel = 0
    Filter()
  elseif key == "\<C-u>"
    query = ''
    sel = 0
    Filter()
  elseif key == "\<C-w>"
    query = substitute(query, '\S*\s*$', '', '')
    sel = 0
    Filter()
  elseif key == "\<C-r>"
    remove(cache, root)
    StartIndex()
  elseif key[0] != "\x80" && strchars(key) == 1 && char2nr(key) >= 32
    query ..= key
    sel = 0
    Filter()
  endif
  return true
enddef
