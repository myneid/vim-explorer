vim9script

import autoload 'explorer/term.vim'
# File-type icons (Nerd Font v3 / codicons — kitty bundles these glyphs, so no
# font install is needed there) and their colours.

# [glyph, ctermfg, guifg]
const by_name: dict<list<any>> = {
  'package.json':       ["", 113, '#8bc34a'],
  'package-lock.json':  ["", 241, '#6e6e6e'],
  'composer.json':      ["", 179, '#e2c08d'],
  'composer.lock':      ["", 241, '#6e6e6e'],
  'dockerfile':         ["", 39,  '#1d91e6'],
  'docker-compose.yml': ["", 39,  '#1d91e6'],
  'makefile':           ["", 172, '#e37933'],
  'artisan':            ["", 167, '#f05340'],
  '.gitignore':         ["", 166, '#f14e32'],
  '.gitattributes':     ["", 166, '#f14e32'],
  '.gitmodules':        ["", 166, '#f14e32'],
  '.env':               ["", 221, '#faf743'],
  '.editorconfig':      ["", 246, '#9d9d9d'],
  '.vimrc':             ["", 71,  '#019833'],
  'license':            ["", 179, '#d0bf41'],
  'readme.md':          ["", 75,  '#42a5f5'],
}

const by_ext: dict<list<any>> = {
  'vim':   ["", 71,  '#019833'],
  'php':   ["", 104, '#a074c4'],
  'js':    ["", 221, '#cbcb41'],
  'mjs':   ["", 221, '#cbcb41'],
  'cjs':   ["", 221, '#cbcb41'],
  'jsx':   ["", 45,  '#20c2e3'],
  'ts':    ["", 32,  '#519aba'],
  'tsx':   ["", 32,  '#519aba'],
  'json':  ["", 221, '#cbcb41'],
  'md':    ["", 75,  '#519aba'],
  'html':  ["", 166, '#e44d26'],
  'css':   ["", 32,  '#42a5f5'],
  'scss':  ["", 168, '#f55385'],
  'sass':  ["", 168, '#f55385'],
  'less':  ["", 32,  '#563d7c'],
  'py':    ["", 214, '#ffbc03'],
  'go':    ["", 38,  '#00add8'],
  'rb':    ["", 160, '#cc3e44'],
  'rs':    ["", 173, '#dea584'],
  'swift': ["", 202, '#f05138'],
  'kt':    ["", 99,  '#7f52ff'],
  'java':  ["", 167, '#cc3e44'],
  'c':     ["", 32,  '#599eff'],
  'h':     ["", 140, '#a074c4'],
  'cpp':   ["", 32,  '#519aba'],
  'sh':    ["", 113, '#89e051'],
  'bash':  ["", 113, '#89e051'],
  'zsh':   ["", 113, '#89e051'],
  'yml':   ["", 167, '#cb171e'],
  'yaml':  ["", 167, '#cb171e'],
  'toml':  ["", 246, '#9c4221'],
  'xml':   ["", 166, '#e37933'],
  'sql':   ["", 180, '#dad8d8'],
  'lock':  ["", 241, '#6e6e6e'],
  'vue':   ["", 71,  '#41b883'],
  'svelte': ["", 202, '#ff3e00'],
  'txt':   ["", 250, '#89e051'],
  'log':   ["", 241, '#6e6e6e'],
  'pdf':   ["", 160, '#b30b00'],
  'zip':   ["", 179, '#eca517'],
  'gz':    ["", 179, '#eca517'],
  'tar':   ["", 179, '#eca517'],
  'png':   ["", 140, '#a074c4'],
  'jpg':   ["", 140, '#a074c4'],
  'jpeg':  ["", 140, '#a074c4'],
  'gif':   ["", 140, '#a074c4'],
  'webp':  ["", 140, '#a074c4'],
  'bmp':   ["", 140, '#a074c4'],
  'ico':   ["", 221, '#cbcb41'],
  'svg':   ["", 214, '#ffb13b'],
  'env':   ["", 221, '#faf743'],
  'ini':   ["", 246, '#9d9d9d'],
  'conf':  ["", 246, '#9d9d9d'],
}

const default_file = ["\uea7b", 250, '#c5c5c5']

# Glyphs per style. 'nerd' needs Nerd Font v3 symbols (kitty/Ghostty/WezTerm
# ship them); 'unicode' uses plain symbols every macOS font can draw.
const glyphs: dict<dict<string>> = {
  nerd: {
    chevron_right: "\ueab6", chevron_down: "\ueab4",
    folder: "\uea83", folder_open: "\ueaf7",
    search: "\uea6d", new_file: "\uea7f", new_folder: "\uea80",
    refresh: "\ueb37", collapse: "\ueac5", guide: '│', link: '↗',
  },
  unicode: {
    chevron_right: '▸', chevron_down: '▾', folder: '', folder_open: '',
    search: '⌕', new_file: '+', new_folder: '⊞',
    refresh: '↻', collapse: '⊟', guide: '│', link: '↗', file: '●',
  },
  ascii: {
    chevron_right: '>', chevron_down: 'v', folder: '', folder_open: '',
    search: '/', new_file: '+', new_folder: 'd',
    refresh: 'r', collapse: 'c', guide: '|', link: '->', file: '-',
  },
}

var style: string = ''

# 'nerd', 'unicode' or 'ascii', from g:explorer_icons ('auto' by default).
export def Style(): string
  if style == ''
    const opt = get(g:, 'explorer_icons', 'auto')
    if type(opt) == v:t_number
      style = opt ? 'nerd' : 'ascii'
    elseif index(['nerd', 'unicode', 'ascii'], opt) >= 0
      style = opt
    else
      style = term.HasNerdGlyphs() ? 'nerd' : 'unicode'
    endif
  endif
  return style
enddef

export def Glyph(name: string): string
  return get(glyphs[Style()], name, '')
enddef

var defined: dict<bool> = {}

def Group(spec: list<any>): string
  const name = 'ExplorerIcon' .. spec[1]
  if !has_key(defined, name)
    execute $'hi default {name} ctermfg={spec[1]} guifg={spec[2]}'
    defined[name] = true
  endif
  return name
enddef

# Returns [glyph, highlight-group] for a file name. In the unicode/ascii
# styles the glyph is a coloured dot that keeps the filetype colour.
export def ForFile(name: string): list<string>
  const lower = tolower(name)
  var spec: list<any> = []
  if has_key(by_name, lower)
    spec = by_name[lower]
  elseif lower =~ '\.blade\.php$'
    spec = ["\ue73f", 167, '#f05340']
  elseif lower =~ '^\.env'
    spec = by_name['.env']
  else
    spec = get(by_ext, fnamemodify(lower, ':e'), default_file)
  endif
  return [Style() == 'nerd' ? spec[0] : Glyph('file'), Group(spec)]
enddef

export def Folder(open: bool): string
  return Glyph(open ? 'folder_open' : 'folder')
enddef

export def Chevron(open: bool): string
  return Glyph(open ? 'chevron_down' : 'chevron_right')
enddef

# Clear cached group definitions after a :colorscheme wipes them, and pick
# the style again (g:explorer_icons may have changed).
export def Reset()
  defined = {}
  style = ''
enddef
