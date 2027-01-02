# etc.vim: tests, lint, benchmark and demo.  None is needed to use the plugin.
#
#   make test            in Vim
#   make test VIM="nvim --headless"
#   make bench           how often is the first guess right?
#   make lint            needs vint
#   make demo            record demo/demo.webp; needs vhs, ffmpeg and Neovim
#   make film            record demo/other-sky.webp .gif and .mp4; needs the same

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
SCENES = init block stars sky
FPS    = 20
SIZE   = 1200:720
LAYER  = -framerate $(FPS) -i build/$*/frame

demo: $(SCENES:%=demo-%)
	@$(MAKE) -s demo-join

# draws what stars has made, five times slower than shown
demo-sky: demo-stars
demo-sky: FPS = 25

demo-%:
	@cd demo && mkdir -p build && rm -rf build/$* build/$*.log build/$*.why && vhs $*.tape >build/$*.out 2>&1; \
	cat build/$*.log build/$*.why 2>/dev/null; grep -q '^ok' build/$*.log && \
	ffmpeg -v error -y $(LAYER)-text-%05d.png $(LAYER)-cursor-%05d.png \
	  -lavfi overlay=format=rgb,pad=$(SIZE):-1:-1:0x1a1b26 -c:v ffv1 -pix_fmt bgr0 build/$*.mkv

demo-join:
	@cd demo && printf "file '%s.mkv'\n" $(SCENES) >build/list && \
	ffmpeg -v error -y -f concat -i build/list -c:v libwebp_anim -lossless 1 -loop 0 demo.webp

# The other film: the search behind the g. of the stars scene, drawn from what
# that search wrote down.
FILM = ask inside rise

film: $(FILM:%=demo-%)
	@$(MAKE) -s film-join

demo-inside demo-rise: demo-ask
demo-ask: SIZE = 1800:1080

film-join:
	@cd demo && nvim -l splice.lua && \
	ffmpeg -v error -y -i build/film.mkv -c:v libwebp_anim -lossless 1 -loop 0 other-sky.webp && \
	ffmpeg -v error -y -i build/film.mkv -lavfi 'split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle' -loop 0 other-sky.gif && \
	nvim -l splice.lua hd && \
	ffmpeg -v error -y -i build/film-hd.mkv -vf scale=out_color_matrix=bt709:out_range=tv,format=yuv420p \
	  -c:v libx264 -preset slow -crf 16 -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv \
	  -movflags +faststart other-sky.mp4

.PHONY: test lint bench demo demo-join film film-join
