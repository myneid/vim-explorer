# vim-explorer

A VSCode-style file explorer sidebar for Vim 9 (Vim9script, no Neovim needed).
It is the first piece of a planned bundle of plugins that bring VSCode's everyday features to Vim.

```
 MY-PROJECT          󰈞     
    Search files…        ^P      ← click: fuzzy "Go to File" palette

   app                     ●     ← folders show a dot if anything inside changed
 │    Http
 │ │    UserController.php  M
   resources
    package.json              
    README.md               U
```

## Features

- **Activity bar**: a slim strip of icons at the far left, as in VSCode, for **Explorer**, **Search**, **Source Control** and **Pull Requests**. Click one to swap the sidebar; click the active one to hide the sidebar and keep just the bar. Source Control shows the number of changed files under its icon. Source Control is [vim-git-changes](https://github.com/myneid/vim-git-changes), if you have it installed. Below a gap, an **AI Agent** button opens your [vim-popup-agent](https://github.com/myneid/vim-popup-agent) window; click it again to close it.
- **Pull Requests view**: open PRs from `gh`, grouped into *This branch*, *Waiting for my review*, *Created by me* and *All open*, with check (✓ ✗ ●) and review status. Open a PR to see its description, checks and files, then `d` for the diff, `<CR>` on a file to jump to its diff, `c` to check out the branch, `b` to open it in the browser or `m` to merge (each asks first where it changes something).

- **Sidebar**: Nerd Font / codicon icons in per-filetype colours, indent guides, chevrons, a VSCode-like background, and a highlighted current file that follows the buffer you're editing.
- **Mouse**: click a folder to toggle it or a file to open it. The toolbar buttons are search in files, new file, new folder, refresh and collapse all. The **Search files…** box opens the finder.
- **Go to File palette** (`:ExplorerFind`, `<C-p>`): a popup with live fuzzy matching (Vim's `matchfuzzypos`), file icons, highlighted matches, and recently opened files first. Indexing runs asynchronously with `rg`, falling back to `fd`, then `git`, then `find`. Click a result or use `<CR>` / `<C-v>` / `<C-x>` / `<C-t>`. Set `g:explorer_finder = 'fzf'` to use fzf.vim's `:Files` instead.
- **Git status**: runs `git status` asynchronously and shows M / U / A / D / R / conflict badges, coloured like VSCode.
- **Image preview**: in Wink, kitty and Ghostty (including inside tmux), resting the cursor on an image shows it in a popup next to the tree, using the kitty graphics protocol. JPG, HEIC and other formats are converted with macOS `sips`.
- **File operations**: new file or folder, rename or move (open buffers follow the file), delete to the macOS Trash, copy path, reveal in Finder.
- **Plays nicely**: other buffers can't take over the tree window, `:q` in the last editor window quits Vim, and `vim somedir` opens the tree instead of netrw.
- **Buffer tabs**: your open files as VSCode-style tabs across the top, drawn in Vim's own tabline (no extra window, so it can't upset your layout like minibufexpl-style bars). Each tab has the file's icon, its name (plus its folder when two files share a name) and a `×` to close it, which turns into `●` while the file has unsaved changes. Click a tab to open it in the editor (even from the sidebar), middle-click to close it. Tabs start above the editor, past the sidebar, and scroll to keep the current one in view. Needs Vim 9.2's clickable tabline for the mouse; the keys work anywhere.

## Install (vim-plug)

```vim
Plug 'myneid/vim-explorer'

nnoremap <silent> <C-n> :ExplorerToggle<CR>
nnoremap <silent> <C-p> :ExplorerFind<CR>
nnoremap <silent> <leader>e :ExplorerReveal<CR>
```

Icons pick a style automatically. In Blink builds with bundled Nerd Font symbols, Wink (0.10.5 and later), kitty, Ghostty and WezTerm, which ship Nerd Font symbols built in, you get full file-type icons. In iTerm and Terminal you get a set built from plain Unicode symbols (`▸ ▾ ● ⌕ ↻`) that any font can draw, with a coloured dot for each file type. If your font is Nerd-patched, set `g:explorer_icons = 'nerd'` to force full icons.

Image previews use kitty's Unicode placeholders, so they also work inside tmux. They need `set -g allow-passthrough on` in your tmux.conf, and the outer terminal is detected through `tmux show-environment TERM_PROGRAM`.

## Activity bar

| | |
|---|---|
| `:Dock explorer`, `:Dock git`, `:Dock prs` | show that view |
| `:DockToggle` (`:ExplorerToggle`, `<C-n>`) | hide or show the bar and sidebar together |
| `q` in a view | hide the sidebar, keep the bar |
| `:Dock agent` or the ✦ button | show or hide the AI agent popup (needs vim-popup-agent) |

Set `g:explorer_activity_bar = 0` to get the plain explorer sidebar without the bar.

## Buffer tabs

| | |
|---|---|
| click / middle-click / click `×` | open / close / close |
| `]b` `[b` (`:BufferNext`, `:BufferPrev`) | next / previous tab |
| `<leader>1` … `<leader>9` (`:BufferGo N`) | jump to tab N |
| `<leader>x` (`:BufferClose [name]`) | close the tab; its windows show the next tab, and it asks before dropping unsaved changes |

Set `g:explorer_tabs = 0` to keep your own tabline, or `g:explorer_tabs_no_maps = 1` to skip the default keys. If you use airline, turn its tabline off: `let g:airline#extensions#tabline#enabled = 0`.

## Keys in the tree

| key | action |
|---|---|
| `<CR>` `o` click | open file / toggle folder |
| `l` / `h` | expand / collapse (h on a file collapses its parent) |
| `s` `i` `t` | open in vsplit / split / tab |
| `p` | preview (keep focus in tree) |
| `a` / `A` | new file (end with `/` for a folder) / new folder |
| `r` | rename / move |
| `D` | delete (Trash) |
| `yy` / `yr` | copy absolute / relative path |
| `f` `<C-p>` | Go to File |
| `S` | search in files (`:Rg`, `:Ag` or vimgrep) |
| `R` `H` `W` | refresh / toggle hidden / collapse all |
| `P` `u` `C` | go to parent / root up / set root here |
| `O` | reveal in Finder |
| `q` `?` | close / help |

## Options

| option | default | |
|---|---|---|
| `g:explorer_width` | `32` | sidebar width |
| `g:explorer_show_hidden` | `1` | show dotfiles |
| `g:explorer_ignore` | `['.git', '.DS_Store', '.svn', '.hg', '*.sw[po]', '*~']` | globs to hide |
| `g:explorer_icons` | `'auto'` | `'nerd'`, `'unicode'` or `'ascii'` |
| `g:explorer_style_splits` | `1` | thin dim split line when no colorscheme is set |
| `g:explorer_git` | `1` | git status badges |
| `g:explorer_follow` | `1` | reveal the current buffer in the tree |
| `g:explorer_open_on_start` | `1` | open when Vim starts with no file or a directory |
| `g:explorer_hijack_netrw` | `1` | open directories in the tree instead of netrw |
| `g:explorer_image_preview` | `1` | image preview over the kitty graphics protocol |
| `g:explorer_cell_px` | `[10, 20]` | terminal cell size in pixels, used to size image previews |
| `g:explorer_finder` | `'popup'` | `'popup'` or `'fzf'` |
| `g:explorer_activity_bar` | `1` | VSCode-style activity bar |
| `g:explorer_tabs` | `1` | buffer tabs in the tabline |
| `g:explorer_prs_width` | `36` | Pull Requests sidebar width |
| `g:explorer_grep` | `''` | command for the grep button (auto: Rg > Ag > vimgrep) |

All colours are `Explorer*` highlight groups defined with `hi default`, so you can override any of them, for example `hi ExplorerNormal ctermbg=235`.
