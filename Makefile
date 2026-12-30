# etc.vim: tests, lint, benchmark and demo.  None is needed to use the plugin.
#
#   make test            in Vim
#   make test VIM="nvim --headless"
#   make bench           how often is the first guess right?
#   make lint            needs vint
#   make demo            record the films in demo/; needs vhs, ffmpeg and Neovim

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

# One recording per scene, as frames: vhs would hold a whole film in memory.
SCENES = init block basic golf
STARS  = stars sky
FPS    = 20
LAYER  = -framerate $(FPS) -i build/$*/frame

demo: $(SCENES:%=demo-%) $(STARS:%=demo-%)
	@$(MAKE) -s demo-join

# draws what stars has made, five times slower than shown
demo-sky: demo-stars
demo-sky: FPS = 25

demo-%:
	@cd demo && mkdir -p build && rm -rf build/$* build/$*.log && vhs $*.tape >build/$*.out 2>&1; \
	cat build/$*.log && grep -q '^ok' build/$*.log && \
	ffmpeg -v error -y $(LAYER)-text-%05d.png $(LAYER)-cursor-%05d.png \
	  -lavfi overlay=format=rgb,pad=1200:720:-1:-1:0x1a1b26 -c:v ffv1 -pix_fmt bgr0 build/$*.mkv

demo-join: join-demo join-stars
join-demo:  PARTS = $(SCENES)
join-stars: PARTS = $(STARS)

join-%:
	@cd demo && printf "file '%s.mkv'\n" $(PARTS) >build/$*.list && \
	ffmpeg -v error -y -f concat -i build/$*.list -vf tpad=stop_mode=clone:stop_duration=2.5 \
	  -c:v libwebp_anim -lossless 1 -loop 0 $*.webp

.PHONY: test lint bench demo demo-join
