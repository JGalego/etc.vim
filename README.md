<p align="center"><img src="banner.svg" alt="etc.vim: you do the first one, Vim does the rest" width="100%" align="top"><img src="demo/demo.webp" alt="Edits made by hand on one line, which g. repeats on the others. The last one turns a catalogue of 9,096 stars into a script that draws the night sky" width="100%" align="top"><img src="footer.svg" alt="" width="100%" align="top"></p>

## What is it

One new operator. Edit a line by hand, any way you like. Then type `g.` and a motion: etc.vim works out what you did, and does it to those lines too.

```
name                            self.name = name
age             ----->          self.age = age
zip_code                        self.zip_code = zip_code
```

There is nothing to record and nothing to plan ahead. The answer is a plain Vim macro. You can read it, edit it, keep it in a register, and use it on a machine that has never heard of this plugin.

## Install

You need Vim 8.2 or later with `+job` and `+persistent_undo`, or Neovim 0.9.5 or later. There are no other dependencies.

```sh
# Vim
git clone --depth 1 https://github.com/JGalego/etc.vim ~/.vim/pack/etc/start/etc

# Neovim
git clone --depth 1 https://github.com/JGalego/etc.vim ~/.local/share/nvim/site/pack/etc/start/etc

# Pathogen
git clone --depth 1 https://github.com/JGalego/etc.vim ~/.vim/bundle/etc
```

Then, inside Vim:

```vim
:helptags ALL
:help etc
```

## Getting started

Type the three names above into an empty buffer, one to a line. Put the cursor on the first one and make the edit:

```
yiwIself.<Esc>A = <C-R>"<Esc>
```

Now type `g.ip` ("do likewise, in this paragraph"). You see the file as it would be. Then:

| Key | |
| --- | --- |
| `<CR>` | do it |
| `<Esc>` | leave everything alone |
| `<Tab>` | you meant something else |
| `]c` `[c` | next, previous change |
| `n` `N` | next, previous line where its ideas differ |
| `s` | settle which idea is right |
| `x` | not this idea, now or later |
| `-` | leave this line alone |
| `c` | correct this line, and learn from it |
| `e` | edit the program, and look again |
| `<Space>` | play the program on this line, step by step |
| `?` | explain the program |
| `"q` | keep it as macro q |

If one example is not enough to go by, correct a line with `c`, or edit a second one and ask again.

## Usage

| Command | |
| --- | --- |
| `g.{motion}` | do to these lines what I just did |
| `{Visual}g.` | the same for the selected lines |
| `g..` | the same for this line, or `[count]` lines |
| `"qg.{motion}` | and keep the macro in register q, ready for `99@q` |
| `.` | once more, over here |
| `:[range]Etc [q]` | the same as a command; without a range, the paragraph |
| `:[range]Etc!` | do not ask, just do it |
| `:[range]Etc /pattern/` | only the lines that match |
| `:[range]Etc&` | the same as last time, also in another file: `:argdo %Etc& \| update` |
| `:Etc>` | the same from a shell, with `sed` or a plain Vim |
| `:Etc?` | how could I have made that last edit with fewer keys? |

## Setup

None needed. To use another key:

```vim
nmap <Leader>.  <Plug>(etc)
nmap <Leader>.. <Plug>(etc-line)
xmap <Leader>.  <Plug>(etc)
```

The rest is in `:help etc-settings`.

## How it works

Your undo history already holds the text before and after your edit. On `g.` a copy of the buffer and of that history goes to a second Vim, which looks for the keys that turn the one into the other. It does not guess what a command would do: it presses the keys and looks. Every program you are shown has been run and gives exactly your edit. Of those, it prefers the ones that are short, that do not beep on your other lines, and that treat them the way you treated the first.

<img src="demo/other-sky.webp" alt="A hidden copy of Vim tries keys until they give exactly your edit" width="100%">

Until you ask, nothing runs: no autocommands, no timers, no key logging. Nothing leaves your machine. The copies are deleted when the search ends.

## FAQ

> What if it guesses wrong?

Press `<Tab>` for its other ideas. Or go to a line that is wrong and correct it with `c`: that counts as a second example. On 25 chores it was not tuned on, the first guess was right 22 times after one example, and every time after two.

> Does it get along with surround.vim and repeat.vim?

Yes. It looks at what your edit did to the text, not at how you made it, so a change made with `ysiw"` is as good an example as any. `.` works with or without repeat.vim.

> Is there an AI in there?

No. It is a search, it runs on your machine, and it works offline.

> Is there anything else like it?

There are relatives. [dmacro.vim](https://github.com/tani/dmacro.vim) replays keys that you typed twice in a row. [nextedit.nvim](https://github.com/zenodea/nextedit.nvim) has a language model predict your next edit. [exform](https://github.com/ingrid-owusu/exform) learns from before and after examples on the command line. [SMARTedit](https://homes.cs.washington.edu/~pedrod/papers/ywimc.html) was a research editor that learned from demonstrations. If you know of another, please [open an issue](https://github.com/JGalego/etc.vim/issues).

> Why does it not learn from `dd`?

It compares a line before and after your edit. With `dd` there is no line after.

> Why does it refuse my encrypted file?

It would have to write the text to a temporary file, unencrypted.

## License

Copyright (c) 2026 João Galego. Distributed under the same terms as Vim itself, see `:help license`. Vim is charityware, see `:help uganda`.

In memory of Bram Moolenaar (1961-2023), who wrote that you should look for things you do inefficiently, find a quicker way, and make it a habit.
