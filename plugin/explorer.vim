vim9script
# vim-explorer — a VSCode-style file explorer sidebar for Vim 9.
# Part of the (future) myneid vim "studio" bundle.

if exists('g:loaded_explorer')
  finish
endif
g:loaded_explorer = 1

# ── options (set any of these in your vimrc before plug#end) ─────────────────
g:explorer_width          = get(g:, 'explorer_width', 32)
g:explorer_show_hidden    = get(g:, 'explorer_show_hidden', 1)
g:explorer_ignore         = get(g:, 'explorer_ignore', ['.git', '.DS_Store', '.svn', '.hg', '*.sw[po]', '*~'])
g:explorer_icons          = get(g:, 'explorer_icons', 'auto')   # 'auto' | 'nerd' | 'unicode' | 'ascii'
g:explorer_git            = get(g:, 'explorer_git', 1)
g:explorer_follow         = get(g:, 'explorer_follow', 1)
g:explorer_open_on_start  = get(g:, 'explorer_open_on_start', 1)
g:explorer_hijack_netrw   = get(g:, 'explorer_hijack_netrw', 1)
g:explorer_image_preview  = get(g:, 'explorer_image_preview', 1)
g:explorer_finder         = get(g:, 'explorer_finder', 'popup')   # 'popup' or 'fzf'
g:explorer_grep           = get(g:, 'explorer_grep', '')         # '' = auto (Rg > Ag > vimgrep)
g:explorer_activity_bar   = get(g:, 'explorer_activity_bar', 1)  # VSCode-style icon strip at the far left

# ── highlights (all `default`, so colorschemes / your vimrc can override) ────
def Highlights()
  hi default ExplorerNormal      ctermfg=252 ctermbg=234 guifg=#cccccc guibg=#181818
  hi default ExplorerTitle       cterm=bold ctermfg=250 ctermbg=234 gui=bold guifg=#bbbbbb guibg=#181818
  hi default ExplorerButton      ctermfg=246 guifg=#9d9d9d
  hi default ExplorerSearch      ctermfg=244 ctermbg=237 guifg=#8b8b8b guibg=#313131
  hi default ExplorerSearchIcon  ctermfg=75 ctermbg=237 guifg=#3794ff guibg=#313131
  hi default ExplorerSearchKey   ctermfg=241 ctermbg=237 guifg=#6e6e6e guibg=#313131
  hi default ExplorerIndent      ctermfg=237 guifg=#3a3a3a
  hi default ExplorerChevron     ctermfg=245 guifg=#8a8a8a
  hi default ExplorerFolder      ctermfg=179 guifg=#dcb67a
  hi default ExplorerDir         ctermfg=252 guifg=#cccccc
  hi default ExplorerFile        ctermfg=250 guifg=#c5c5c5
  hi default ExplorerCursor      ctermbg=237 guibg=#2a2d2e
  hi default ExplorerActive      cterm=bold ctermfg=255 ctermbg=24 gui=bold guifg=#ffffff guibg=#04395e
  hi default ExplorerGitModified ctermfg=179 guifg=#e2c08d
  hi default ExplorerGitAdded    ctermfg=114 guifg=#81b88b
  hi default ExplorerGitUntracked ctermfg=114 guifg=#73c991
  hi default ExplorerGitDeleted  ctermfg=167 guifg=#c74e39
  hi default ExplorerGitConflict ctermfg=167 guifg=#e4676b
  hi default ExplorerGitRenamed  ctermfg=114 guifg=#73c991
  hi default ExplorerStatus      cterm=bold ctermfg=245 ctermbg=234 gui=bold guifg=#8a8a8a guibg=#181818
  hi default ExplorerSplit       ctermfg=236 ctermbg=NONE guifg=#2b2b2b

  hi default ExplorerActivity       ctermfg=243 ctermbg=233 guifg=#858585 guibg=#181818
  hi default ExplorerActivityIcon   ctermfg=244 guifg=#858585
  hi default ExplorerActivityActive ctermfg=255 guifg=#ffffff
  hi default ExplorerActivityMarker ctermfg=33 guifg=#0078d4
  hi default ExplorerActivityBadge  cterm=bold ctermfg=231 ctermbg=25 gui=bold guifg=#ffffff guibg=#0078d4

  hi default ExplorerFinderNormal ctermfg=252 ctermbg=235 guifg=#cccccc guibg=#252526
  hi default ExplorerFinderBorder ctermfg=240 ctermbg=235 guifg=#454545 guibg=#252526
  hi default ExplorerFinderPrompt ctermfg=75 ctermbg=235 guifg=#3794ff guibg=#252526
  hi default ExplorerFinderInput  ctermfg=255 ctermbg=237 guifg=#ffffff guibg=#3c3c3c
  hi default ExplorerFinderMatch  cterm=bold ctermfg=75 gui=bold guifg=#2aaaff
  hi default ExplorerFinderDir    ctermfg=243 guifg=#8b8b8b
  hi default ExplorerFinderSel    ctermbg=24 guibg=#04395e
  hi default ExplorerFinderInfo   ctermfg=241 guifg=#6e6e6e

  # Image previews: the placeholder's foreground colour *is* the image id
  # (42), so this one is not `default` and must not be changed.
  hi ExplorerImageId ctermfg=42 ctermbg=NONE guifg=#00002a guibg=NONE

  # Without a colorscheme Vim draws window splits as a solid reverse-video
  # bar; make it a thin dim line like VSCode's. Skipped when you use a
  # colorscheme or set g:explorer_style_splits = 0.
  if get(g:, 'explorer_style_splits', 1) && !exists('g:colors_name')
    hi VertSplit cterm=NONE ctermfg=238 ctermbg=NONE gui=NONE guifg=#2b2b2b guibg=NONE
    set fillchars+=vert:│
  endif
enddef
Highlights()

# ── commands ─────────────────────────────────────────────────────────────────
command! -nargs=? -complete=dir Explorer       explorer#Open(<q-args>)
command!                        ExplorerToggle explorer#Toggle()
command!                        ExplorerClose  explorer#Close()
command!                        ExplorerFocus  explorer#Focus()
command!                        ExplorerReveal explorer#Reveal()
command! -nargs=?               ExplorerFind   explorer#finder#Open(<q-args>)
command!                        ExplorerGrep   explorer#Grep()
command! -nargs=? -complete=customlist,explorer#DockViews Dock explorer#dock#Show(<q-args>)
command!                        DockToggle     explorer#dock#Toggle()

nnoremap <silent> <Plug>(ExplorerToggle) <ScriptCmd>explorer#Toggle()<CR>
nnoremap <silent> <Plug>(ExplorerFind)   <ScriptCmd>explorer#finder#Open()<CR>
nnoremap <silent> <Plug>(ExplorerReveal) <ScriptCmd>explorer#Reveal()<CR>

augroup ExplorerPlugin
  autocmd!
  autocmd ColorScheme * Highlights() | explorer#icons#Reset()
  autocmd VimEnter * ++nested explorer#OnVimEnter()
  autocmd QuitPre * explorer#OnQuitPre()
augroup END
