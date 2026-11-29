#!/bin/zsh
# 出 v3 底身拆件图（皮影美型）：参考一是 v2 的部件排布，参考二是选定的画法。N 张备选存到 source/parts-<序号>.png
set -u
HERE=${0:A:h}
CODEX=${CODEX:-/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex}
WORK=${TMPDIR:-/tmp}/gen-cutout/body_f_v3
N=${N:-3}
PROMPT='Use case: production sprite sheet of the BARE BASE BODY for a 2D cutout shadow-puppet rig in a side-scrolling mobile game (each piece is later cut out and rotated at its rivets).
Reference 1 is the exact LAYOUT and PIECE LIST to follow: the same 15 separate pieces in the same arrangement and orientation: top centre the head with a short neck stalk ending in a rivet disc; the torso (bust + waist + pelvis with briefs in one piece) with five rivets (neck, two shoulders, two hips); left and right columns: upper arm, forearm, open hand, and one closed fist (fist only on the left column); centre: two thighs, two shins, two tiptoe feet. Long limb pieces are smooth rounded leather strips with one rivet near each end.
Reference 2 is the RENDERING STYLE and BODY TYPE: the shadow-puppet beauty style. Warm amber translucent leather skin with a soft backlit glow and a fine dark-brown outline, small round GOLD rivets with a dark rim at every joint (clearly visible, one per joint end). Glamorous fan-service body: voluptuous hourglass, large full bust, very narrow waist, wide hips, long slender legs. The head is a beautiful face in right-facing three-quarter profile with long lashes, red lips and a confident look, black hair in a simple high bun with NO hair ornaments (crowns are added later per character). Underwear: a simple deep crimson bandeau top and crimson briefs painted on the torso (never white or pale pink).
Technical rules: portrait 1024x1536, every piece fully separate with generous gaps, pieces never touch or overlap each other, no labels, no text, no assembled figure, no shadows, no extra objects. TRANSPARENT background (PNG with alpha). Do not paint any white or near-white colour anywhere.'
mkdir -p $WORK
one() {
  local out=$1 dir=$WORK/$1
  rm -rf $dir && mkdir -p $dir
  $CODEX exec --skip-git-repo-check -C $dir -s workspace-write -c model_reasoning_effort='"low"' -i $HERE/v2-parts-layout.png -i $HERE/beauty_ref.png -- \
    "Use your built-in image generation tool to create exactly one image from the prompt below (portrait 1024x1536, transparent background). The two attached images are reference 1 and reference 2; pass them to the image tool as reference images. Then copy the resulting PNG file into the current working directory as $out.png. Do not do anything else and do not edit any other files.

PROMPT:
$PROMPT" < /dev/null > $dir/codex.log 2>&1
  if [[ -f $dir/$out.png ]]; then mv $dir/$out.png $HERE/$out.png && echo "已出图 $out"; else echo "失败 $out（日志 $dir/codex.log）"; fi
}
for i in $(seq $N); do one parts-$i & done
wait
