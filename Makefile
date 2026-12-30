# etc.vim: tests, lint, benchmark and demo.  None is needed to use the plugin.
#
#   make test            in Vim
#   make test VIM="nvim --headless"
#   make bench           how often is the first guess right?
#   make lint            needs vint
#   make demo            record demo/demo.gif; needs vhs, ffmpeg and Neovim

# Vim reads $VIM as well and would look for its files there.
unexport VIM
VIM   = vim
FLAGS = -Nu NONE -i NONE -n -es
OUT   = $(or $(TMPDIR),/tmp)/etc-vim-$(shell id -u)
SETS  = corpus second heldout

test:
	@ETC_OUT=$(OUT).test $(VIM) $(FLAGS) -S test/run.vim </dev/null >/dev/null 2>&1; \
	s=$$?; cat $(OUT).test; rm -f $(OUT).test; exit $$s

lint:
	@vint --style-problem plugin autoload

bench: $(SETS:%=bench-%)

bench-%:
	@ETC_SET=$* ETC_OUT=$(OUT).$* $(VIM) $(FLAGS) -S test/bench.vim </dev/null; \
	echo "$*"; sed -n 's/^== \([0-9]\) \([0-9]*\) \([0-9]*\) \([0-9]*\) \([0-9]*\) .*/  \1 example(s): first guess right \2 of \4, offered at all \3 of \4/p' $(OUT).$*; \
	rm -f $(OUT).$*

# One recording per scene: vhs keeps all frames in memory, over 1 GB for the longest.
SCENES = init block basic big golf logo
JOIN   = ffmpeg -v error -y -f concat -i list

demo: $(SCENES:%=demo-%)
	@$(MAKE) -s demo-join

demo-join:
	@cd demo/build && printf "file '%s.gif'\n" $(SCENES) >list && \
	$(JOIN) -vf palettegen palette.png && \
	$(JOIN) -i palette.png -lavfi paletteuse=dither=none:diff_mode=rectangle ../demo.gif

demo-%:
	@mkdir -p demo/build; cd demo && touch build/$*.start && vhs $*.tape >build/$*.out 2>&1 && \
	cat build/$*.log && test build/$*.log -nt build/$*.start && grep -q '^ok' build/$*.log

.PHONY: test lint bench demo demo-join
