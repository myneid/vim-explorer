vim9script
# What terminal are we really in? Looks through tmux, which replaces
# $TERM_PROGRAM with "tmux", by asking tmux for the outer terminal's value.

var cached: string = ''

export def InTmux(): bool
  return $TMUX != ''
enddef

# Lower-case terminal name: 'wink', 'kitty', 'ghostty', 'iterm.app', ...
export def Program(): string
  if cached != ''
    return cached
  endif
  var p = $TERM_PROGRAM
  if $KITTY_WINDOW_ID != '' || $TERM == 'xterm-kitty'
    p = 'kitty'
  elseif InTmux() && (p == '' || p ==? 'tmux') && executable('tmux')
    for scope in ['', '-g']
      const out = systemlist('tmux show-environment ' .. scope .. ' TERM_PROGRAM 2>/dev/null')
      if v:shell_error == 0 && !empty(out) && out[0] =~ '^TERM_PROGRAM='
        p = matchstr(out[0], '=\zs.*')
        break
      endif
    endfor
  endif
  cached = tolower(p ?? 'unknown')
  return cached
enddef

# Terminals that draw kitty-protocol images.
export def HasGraphics(): bool
  return index(['wink', 'kitty', 'ghostty'], Program()) >= 0
enddef

# Terminals that ship Nerd Font symbol glyphs built in (Wink since 0.10.5), so icons work with
# any font. Elsewhere you need a patched font (set g:explorer_icons = 'nerd').
export def HasNerdGlyphs(): bool
  return index(['kitty', 'ghostty', 'wezterm', 'wink', 'blink', 'blinkshell'], Program()) >= 0
enddef

# Wrap an escape sequence so tmux forwards it to the outer terminal
# (needs `set -g allow-passthrough on` in tmux.conf).
export def Wrap(seq: string): string
  if !InTmux()
    return seq
  endif
  return "\ePtmux;" .. substitute(seq, "\e", "\e\e", 'g') .. "\e\\"
enddef
