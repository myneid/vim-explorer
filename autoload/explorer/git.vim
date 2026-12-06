vim9script
# Async `git status` → map of absolute path → status letter, with folders
# inheriting the most important status of anything inside them.

var job: job = null_job
var chunks: list<string> = []
var status: dict<string> = {}
var change_count: number = 0
var toplevel_cache: dict<string> = {}

# Higher wins when a folder contains several kinds of change.
const rank: dict<number> = {'!': 5, 'D': 4, 'M': 3, 'R': 2, 'A': 2, 'U': 1}

export const groups: dict<string> = {
  'M': 'ExplorerGitModified',
  'A': 'ExplorerGitAdded',
  'U': 'ExplorerGitUntracked',
  'D': 'ExplorerGitDeleted',
  'R': 'ExplorerGitRenamed',
  '!': 'ExplorerGitConflict',
}

export def Get(path: string): string
  return get(status, path, '')
enddef

# Number of changed paths (files, or whole untracked folders), for badges.
export def Count(): number
  return change_count
enddef

def Toplevel(root: string): string
  if !has_key(toplevel_cache, root)
    const out = systemlist('git -C ' .. shellescape(root) .. ' rev-parse --show-toplevel 2>/dev/null')
    toplevel_cache[root] = v:shell_error == 0 && !empty(out) ? out[0] : ''
  endif
  return toplevel_cache[root]
enddef

def Letter(xy: string): string
  const x = xy[0]
  const y = xy[1]
  if xy == '??'
    return 'U'
  elseif x == 'U' || y == 'U' || xy == 'AA' || xy == 'DD'
    return '!'
  elseif x == 'D' || y == 'D'
    return 'D'
  elseif x == 'R'
    return 'R'
  elseif x == 'A'
    return 'A'
  endif
  return 'M'
enddef

def Mark(path: string, letter: string, top: string)
  status[path] = letter
  var dir = fnamemodify(path, ':h')
  while len(dir) >= len(top) && dir != '/'
    const cur = get(status, dir, '')
    if cur == '' || get(rank, letter, 0) > get(rank, cur, 0)
      status[dir] = letter
    endif
    if dir == top
      break
    endif
    dir = fnamemodify(dir, ':h')
  endwhile
enddef

def Parse(top: string, OnDone: func())
  status = {}
  change_count = 0
  const entries = split(join(chunks, ''), "\n", 1)
  var i = 0
  while i < len(entries)
    const e = entries[i]
    i += 1
    if len(e) < 4
      continue
    endif
    const xy = e[0 : 1]
    if xy[0] == 'R' || xy[0] == 'C'
      i += 1   # skip the "from" path of a rename/copy
    endif
    var rel = e[3 :]
    if rel[-1 : ] == '/'
      rel = rel[: -2]
    endif
    Mark(top .. '/' .. rel, Letter(xy), top)
    change_count += 1
  endwhile
  OnDone()
enddef

# Refresh asynchronously; OnDone runs (on the main loop) once status is ready.
export def Refresh(root: string, OnDone: func())
  if !g:explorer_git || !executable('git')
    return
  endif
  const top = Toplevel(root)
  if top == ''
    status = {}
    return
  endif
  if job_status(job) == 'run'
    job_stop(job)
  endif
  chunks = []
  # -z output: NUL-separated; Vim delivers NUL as "\n" in raw mode.
  job = job_start(['git', '-C', top, 'status', '--porcelain=v1', '-z'], {
    out_mode: 'raw',
    out_cb: (_, msg) => {
      add(chunks, msg)
    },
    close_cb: (_) => {
      timer_start(0, (_) => Parse(top, OnDone))
    },
    err_io: 'null',
  })
enddef
