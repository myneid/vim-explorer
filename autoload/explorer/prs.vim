vim9script
# Pull Requests view for the dock, in the spirit of VSCode's GitHub PR panel.
# Uses the `gh` CLI (gh auth login) and loads everything asynchronously.

import autoload 'explorer/icons.vim'

const BUFNAME = 'explorer://prs'
const HEADER = 2
const FIELDS = 'number,title,author,headRefName,baseRefName,isDraft,reviewDecision,statusCheckRollup,reviewRequests,url,updatedAt'

var bufnr: number = -1
var root: string = ''
var prs: list<dict<any>> = []
var me: string = ''
var branch: string = ''
var status_msg: string = 'Loading…'
var job: job = null_job
var collapsed: dict<bool> = {}
var rows: dict<any> = {}          # line -> {kind: 'section'|'pr', ...}
var buttons: list<dict<any>> = []

export def IsOpen(): bool
  return bufwinid(BUFNAME) != -1
enddef

export def Open()
  root = Root()
  if IsOpen()
    win_gotoid(bufwinid(BUFNAME))
  else
    CreateWindow()
  endif
  Render()
  Load()
enddef

export def Close()
  const w = bufwinid(BUFNAME)
  if w != -1
    win_execute(w, 'close')
  endif
enddef

def Root(): string
  const out = systemlist('git -C ' .. shellescape(getcwd()) .. ' rev-parse --show-toplevel 2>/dev/null')
  return v:shell_error == 0 && !empty(out) ? out[0] : getcwd()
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
  execute 'vertical resize ' .. get(g:, 'explorer_prs_width', max([g:explorer_width, 36]))
  w:explorer_prs = 1
  w:airline_disabled = 1
  setlocal winfixwidth winfixbuf nowrap nonumber norelativenumber signcolumn=no
  setlocal foldcolumn=0 nofoldenable nolist nocursorline colorcolumn= scrolloff=0
  setlocal wincolor=ExplorerNormal fillchars=eob:\ ,vert:\│
  setlocal statusline=%#ExplorerStatus#\ \ PULL\ REQUESTS%=?\ help\ \ %*
  setlocal filetype=explorer_prs
  if !get(b:, 'explorer_mapped', 0)
    const maps = {
      '<CR>': 'Activate()', 'o': 'Activate()', '<LeftRelease>': 'OnClick()',
      'c': 'Checkout()', 'd': 'Diff()', 'b': 'Browser()', 'gx': 'Browser()',
      'n': 'NewPR()', '+': 'NewPR()', 'R': 'Load()', 'r': 'Load()',
      'q': 'explorer#dock#Collapse()', '?': 'Help()',
    }
    for [lhs, rhs] in items(maps)
      execute $'nnoremap <buffer> <silent> <nowait> {lhs} <ScriptCmd>{rhs}<CR>'
    endfor
    b:explorer_mapped = 1
  endif
enddef

# ── loading ──────────────────────────────────────────────────────────────────

def Load()
  if !executable('gh')
    status_msg = 'Install the GitHub CLI (gh) to see pull requests.'
    Render()
    return
  endif
  if job_status(job) == 'run'
    job_stop(job)
  endif
  status_msg = 'Loading…'
  Render()
  branch = trim(system('git -C ' .. shellescape(root) .. ' branch --show-current 2>/dev/null'))
  if me == ''
    const who = trim(system('gh api user --jq .login 2>/dev/null'))
    me = v:shell_error == 0 ? who : ''
  endif
  var out: list<string> = []
  var err: list<string> = []
  job = job_start(['gh', 'pr', 'list', '--state', 'open', '--limit', '100', '--json', FIELDS], {
    cwd: root,
    out_mode: 'raw', err_mode: 'raw',
    out_cb: (_, msg) => {
      add(out, msg)
    },
    err_cb: (_, msg) => {
      add(err, msg)
    },
    close_cb: (_) => {
      timer_start(0, (_) => Loaded(join(out, ''), join(err, '')))
    },
  })
enddef

def Loaded(json: string, err: string)
  try
    prs = json_decode(json)
    status_msg = ''
  catch
    prs = []
    const first = get(split(err, "\n"), 0, '')
    status_msg = first =~? 'auth' ? 'Run `gh auth login` to see pull requests.'
      : first =~? 'no git remote\|not a git\|none of the git remotes' ? 'No GitHub remote for this folder.'
      : first != '' ? first : 'Could not load pull requests.'
  endtry
  Render()
enddef

# ── rendering ────────────────────────────────────────────────────────────────

def Checks(pr: dict<any>): list<string>
  const runs = get(pr, 'statusCheckRollup', []) ?? []
  if empty(runs)
    return ['', '']
  endif
  var pending = false
  for r in runs
    const c = toupper(get(r, 'conclusion', '') ?? '')
    const s = toupper(get(r, 'status', get(r, 'state', '')) ?? '')
    if c =~ 'FAILURE\|ERROR\|CANCELLED\|TIMED_OUT\|ACTION_REQUIRED' || s =~ 'FAILURE\|ERROR'
      return ['✗', 'ExplorerGitDeleted']
    endif
    if c == '' && s !~ 'SUCCESS\|COMPLETED'
      pending = true
    endif
  endfor
  return pending ? ['●', 'ExplorerGitModified'] : ['✓', 'ExplorerGitAdded']
enddef

def ReviewRequested(pr: dict<any>): bool
  for r in get(pr, 'reviewRequests', []) ?? []
    if get(r, 'login', '') == me
      return true
    endif
  endfor
  return false
enddef

def Sections(): list<list<any>>
  const mine = prs->copy()->filter((_, p) => me != '' && get(p.author, 'login', '') == me)
  const review = prs->copy()->filter((_, p) => me != '' && ReviewRequested(p))
  const here = prs->copy()->filter((_, p) => branch != '' && p.headRefName == branch)
  return [
    ['here', 'THIS BRANCH', here],
    ['review', 'WAITING FOR MY REVIEW', review],
    ['mine', 'CREATED BY ME', mine],
    ['all', 'ALL OPEN', prs],
  ]
enddef

def Trunc(s: string, w: number): string
  if strdisplaywidth(s) <= w
    return s
  endif
  var t = s
  while strdisplaywidth(t) > w - 1 && t != ''
    t = strcharpart(t, 0, strchars(t) - 1)
  endwhile
  return t .. '…'
enddef

def Push(b: dict<any>, text: string, group: string)
  if group != '' && text != ''
    add(b.props, [len(b.text) + 1, len(text), group])
  endif
  b.text ..= text
enddef

def Pad(b: dict<any>, width: number, right: number)
  const n = width - strdisplaywidth(b.text) - right
  if n > 0
    b.text ..= repeat(' ', n)
  endif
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
  const w = bufwinid(BUFNAME)
  const width = w != -1 ? winwidth(w) : 36
  const nerd = icons.Style() == 'nerd'
  var built: list<dict<any>> = []
  rows = {}
  buttons = []

  # title + buttons (new PR, refresh)
  var l1 = {text: '', props: []}
  const btns = [[nerd ? "" : '+', 'NewPR()'], [icons.Glyph('refresh'), 'Load()']]
  var bw = 0
  for b in btns
    bw += strdisplaywidth(' ' .. b[0] .. ' ')
  endfor
  Push(l1, ' ' .. Trunc('PULL REQUESTS', width - bw - 2), 'ExplorerTitle')
  Pad(l1, width, bw)
  for b in btns
    const seg = ' ' .. b[0] .. ' '
    add(buttons, {start: len(l1.text) + 1, end: len(l1.text) + len(seg), action: b[1]})
    Push(l1, seg, 'ExplorerButton')
  endfor
  add(built, l1)
  add(built, {text: '', props: []})

  if status_msg != ''
    for part in split(status_msg, '.\{' .. max([width - 4, 10]) .. '}\zs')
      add(built, {text: '  ' .. part, props: [[1, len(part) + 2, 'ExplorerFinderInfo']]})
    endfor
  else
    for [id, title, list] in Sections()
      if id != 'all' && empty(list)
        continue
      endif
      const open = !get(collapsed, id, false)
      var s = {text: '', props: []}
      Push(s, ' ' .. icons.Chevron(open) .. ' ', 'ExplorerChevron')
      Push(s, title, 'ExplorerTitle')
      Pad(s, width, len(string(len(list))) + 2)
      Push(s, ' ' .. len(list) .. ' ', 'ExplorerFinderInfo')
      add(built, s)
      rows[len(built)] = {kind: 'section', id: id}
      if !open
        continue
      endif
      if empty(list)
        add(built, {text: '     none', props: [[1, 9, 'ExplorerFinderInfo']]})
      endif
      for pr in list
        # line 1: PR icon + title
        var a = {text: '', props: []}
        const icon = nerd ? (pr.isDraft ? "" : "") : (pr.isDraft ? '○' : '●')
        Push(a, '   ', '')
        Push(a, icon .. ' ', pr.isDraft ? 'ExplorerFinderInfo' : 'ExplorerGitAdded')
        Push(a, Trunc(pr.title, width - strdisplaywidth(a.text) - 1), 'ExplorerFile')
        add(built, a)
        rows[len(built)] = {kind: 'pr', pr: pr}
        # line 2: #number · author · checks · review
        var b = {text: '', props: []}
        Push(b, '     ', '')
        Push(b, '#' .. pr.number .. ' ' .. get(pr.author, 'login', ''), 'ExplorerFinderDir')
        const [mark, group] = Checks(pr)
        if mark != ''
          Push(b, '  ' .. mark, group)
        endif
        const rd = get(pr, 'reviewDecision', '') ?? ''
        if rd == 'APPROVED'
          Push(b, '  approved', 'ExplorerGitAdded')
        elseif rd == 'CHANGES_REQUESTED'
          Push(b, '  changes', 'ExplorerGitDeleted')
        endif
        if pr.isDraft
          Push(b, '  draft', 'ExplorerFinderInfo')
        endif
        add(built, b)
        rows[len(built)] = {kind: 'pr', pr: pr}
      endfor
    endfor
  endif

  var lines: list<string> = []
  var props: list<list<any>> = []
  var ln = 0
  for b in built
    ln += 1
    add(lines, b.text)
    for p in b.props
      add(props, [ln, p[0], p[1], p[2]])
    endfor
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

# ── actions ──────────────────────────────────────────────────────────────────

def RowAt(lnum: number): dict<any>
  return get(rows, lnum, {})
enddef

def CurrentPR(): dict<any>
  const r = RowAt(line('.'))
  return get(r, 'kind', '') == 'pr' ? r.pr : {}
enddef

def Activate()
  const r = RowAt(line('.'))
  if empty(r)
    return
  endif
  if r.kind == 'section'
    collapsed[r.id] = !get(collapsed, r.id, false)
    Render()
  else
    ShowDetail(r.pr.number)
  endif
enddef

def OnClick()
  const pos = getmousepos()
  if pos.winid != bufwinid(BUFNAME)
    return
  endif
  if pos.line == 1
    for b in buttons
      if pos.column >= b.start && pos.column <= b.end
        execute b.action
        return
      endif
    endfor
    return
  endif
  Activate()
enddef

def NewPR()
  if exists('*git_changes#PullRequest') || !empty(globpath(&rtp, 'autoload/git_changes.vim'))
    explorer#FocusEditor()
    git_changes#PullRequest()
  else
    execute '!gh pr create --web'
  endif
enddef

def Browser()
  const pr = CurrentPR()
  if !empty(pr)
    job_start(['gh', 'pr', 'view', string(pr.number), '--web'], {cwd: root})
  endif
enddef

def Checkout()
  const pr = CurrentPR()
  if empty(pr)
    return
  endif
  if confirm($'Check out #{pr.number} ({pr.headRefName})?', "&Yes\n&No", 2) != 1
    return
  endif
  const out = system('cd ' .. shellescape(root) .. ' && gh pr checkout ' .. pr.number .. ' 2>&1')
  if v:shell_error != 0
    echohl ErrorMsg | echo trim(out) | echohl None
    return
  endif
  echo $'Checked out #{pr.number} ({pr.headRefName})'
  checktime
  Load()
enddef

def Diff()
  const pr = CurrentPR()
  if !empty(pr)
    ShowDiff(pr.number, '')
  endif
enddef

# ── detail + diff buffers in the editor area ─────────────────────────────────

def Scratch(name: string, ft: string)
  explorer#FocusEditor()
  const existing = bufnr(name)
  if existing != -1
    execute 'silent buffer ' .. existing
  else
    execute 'silent enew'
    execute 'silent file ' .. fnameescape(name)
  endif
  setlocal buftype=nofile bufhidden=hide noswapfile modifiable
  execute 'setlocal filetype=' .. ft
  silent :%delete _
enddef

export def ShowDetail(number: number)
  const fields = 'number,title,body,author,headRefName,baseRefName,state,isDraft,mergeable,reviewDecision,statusCheckRollup,files,url,additions,deletions,changedFiles'
  const out = system('cd ' .. shellescape(root) .. ' && gh pr view ' .. number .. ' --json ' .. fields .. ' 2>&1')
  var pr: dict<any>
  try
    pr = json_decode(out)
  catch
    echohl ErrorMsg | echo trim(out) | echohl None
    return
  endtry
  Scratch($'pr://{number}', 'markdown')
  var lines = [
    $'# {pr.title}',
    '',
    $'**#{pr.number}** · {tolower(pr.state)}{pr.isDraft ? " (draft)" : ""} · by {get(pr.author, "login", "")}',
    $'`{pr.headRefName}` → `{pr.baseRefName}` · +{pr.additions} −{pr.deletions} in {pr.changedFiles} files',
    $'Review: {tolower(get(pr, "reviewDecision", "") ?? "") ?? "none"} · Mergeable: {tolower(get(pr, "mergeable", "") ?? "")}',
    '',
    '`c` checkout · `d` diff · `b` browser · `m` merge · `R` refresh · `<CR>` on a file opens its diff',
    '',
  ]
  const runs = get(pr, 'statusCheckRollup', []) ?? []
  if !empty(runs)
    add(lines, '## Checks')
    for r in runs
      const name = get(r, 'name', get(r, 'context', '')) ?? ''
      const c = toupper(get(r, 'conclusion', get(r, 'state', '')) ?? '')
      const mark = c =~ 'SUCCESS' ? '✓' : c =~ 'FAILURE\|ERROR\|CANCELLED\|TIMED_OUT' ? '✗' : c =~ 'SKIPPED\|NEUTRAL' ? '–' : '●'
      add(lines, $'- {mark} {name}')
    endfor
    add(lines, '')
  endif
  add(lines, '## Description')
  add(lines, '')
  lines += split(substitute(get(pr, 'body', '') ?? '', "\r", '', 'g'), "\n", 1)
  add(lines, '')
  add(lines, '## Files')
  add(lines, '')
  for f in get(pr, 'files', []) ?? []
    add(lines, $'- {f.path}  (+{f.additions} −{f.deletions})')
  endfor
  setline(1, lines)
  setlocal nomodifiable
  b:explorer_pr = number
  nnoremap <buffer> <silent> <nowait> c <ScriptCmd>DetailCheckout()<CR>
  nnoremap <buffer> <silent> <nowait> d <ScriptCmd>ShowDiff(b:explorer_pr, '')<CR>
  nnoremap <buffer> <silent> <nowait> b <ScriptCmd>job_start(['gh', 'pr', 'view', string(b:explorer_pr), '--web'], {cwd: root})<CR>
  nnoremap <buffer> <silent> <nowait> m <ScriptCmd>Merge(b:explorer_pr)<CR>
  nnoremap <buffer> <silent> <nowait> R <ScriptCmd>ShowDetail(b:explorer_pr)<CR>
  nnoremap <buffer> <silent> <nowait> <CR> <ScriptCmd>DetailFile()<CR>
  normal! gg
enddef

def DetailCheckout()
  const n = b:explorer_pr
  if confirm($'Check out #{n}?', "&Yes\n&No", 2) != 1
    return
  endif
  const out = system('cd ' .. shellescape(root) .. ' && gh pr checkout ' .. n .. ' 2>&1')
  echo trim(out)
  checktime
enddef

def DetailFile()
  const m = matchlist(getline('.'), '^- \(\S.\{-}\)  (+\d\+ −\d\+)$')
  if !empty(m)
    ShowDiff(b:explorer_pr, m[1])
  endif
enddef

def ShowDiff(number: number, path: string)
  const out = systemlist('cd ' .. shellescape(root) .. ' && gh pr diff ' .. number .. ' --color never 2>&1')
  Scratch($'pr://{number}/diff', 'diff')
  setline(1, out)
  setlocal nomodifiable
  b:explorer_pr = number
  nnoremap <buffer> <silent> <nowait> q <ScriptCmd>ShowDetail(b:explorer_pr)<CR>
  if path != ''
    search('^diff --git a/' .. escape(path, '\.*$^~[]/') .. ' ', 'w')
    normal! zt
  else
    normal! gg
  endif
enddef

def Merge(number: number)
  if confirm($'Merge pull request #{number} into its base branch?', "&Merge\n&Cancel", 2) != 1
    return
  endif
  redraw | echo $'Merging #{number}…'
  const out = system('cd ' .. shellescape(root) .. ' && gh pr merge ' .. number .. ' --merge 2>&1')
  if v:shell_error != 0
    echohl ErrorMsg | echo 'Merge failed: ' .. trim(out) | echohl None
    return
  endif
  echo $'Merged #{number}'
  Load()
  ShowDetail(number)
enddef

def Help()
  const lines = [
    ' Pull Requests',
    '',
    '  <CR> o click   open PR / fold section',
    '  d              show the PR diff',
    '  c              check out the PR branch',
    '  b              open in browser',
    '  n  +           create a PR (vim-git-changes)',
    '  R              refresh',
    '  q              hide the sidebar',
    '',
    ' In a PR: c checkout, d diff, b browser,',
    ' m merge, R refresh, <CR> on a file = its diff',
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
