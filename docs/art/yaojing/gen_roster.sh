#!/bin/bash
# 五只妖精设定阵容图：画在 v3 底身上，参考一 v3 光身画法，不用旧阵容图当参考（会把鞋和脸拉回一样）。
# N 张备选存到 docs/art/yaojing/roster-<序号>.png（上一版全穿高跟、脸差不多，放在 v1/）。在仓库根目录跑：bash docs/art/yaojing/gen_roster.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
CODEX=${CODEX:-codex}
WORK=${TMPDIR:-/tmp}/gen-yaojing
N=${N:-3}
REF1=$ROOT/mobile/prototype/cutout/body_f_v3/source/beauty_ref.png
PROMPT='Character design lineup for a 2D Chinese shadow-puppet (piying) action game: FIVE demon-spirit heroines (yaojing) who have just taken human form and are fighting their way up to heaven to become goddesses. All five share the same BODY from reference 1: warm amber translucent leather skin with soft backlit glow, fine dark-brown outline, small round GOLD rivets with a dark rim at every joint (shoulders, elbows, wrists, hips, knees, ankles), glamorous hourglass figure, long legs, standing on tiptoe like a puppet. Layout: five full-body figures in a row, all facing right in three-quarter profile, evenly spaced, not overlapping, each holding her weapon, on a moonlit dark-blue stage with cold dark background (few elements, dark and calm). Costumes are carved and painted leather cut-outs with pierced filigree patterns, each still visibly ANIMAL / DEMON, not yet divine.
THE FIVE MUST LOOK CLEARLY DIFFERENT FROM EACH OTHER in four things: FACE (shape, eyes, expression, makeup, age feel), HAIR, FOOTWEAR (NOT all high heels: only one of them wears heels), and WHICH BODY PARTS ARE COVERED vs BARE (each shows skin in a different place). Left to right:
1. GREEN SNAKE spirit (qingshe), cold and vengeful. FACE: long narrow sharp face, narrow half-lidded eyes with green slit pupils, thin dark-green lips, no smile, looking down with contempt, green scale makeup at the temples. HAIR: one very long black braid to the knees, small coiled snake hair ornament. COVER: long tight snake-scale sleeves and gloves cover both arms, a high-collared scale bodice; one leg completely bare up to the hip through a very high slit in a long tight wrap skirt, the other leg covered. FEET: barefoot on tiptoe, gold snake anklets coiling up the shins. Colours jade-green and black. Weapon: two thin poison daggers dripping green.
2. FIRE FOX spirit (huohu), teasing and playful. FACE: small round young face, big upturned fox eyes with orange irises, one eye winking, wide cheeky grin showing a tiny fang, flushed cheeks, red eyeliner flicks. HAIR: wild loose orange-red hair, two big fox ears. COVER: bare shoulders, bare back and bare belly, a tiny fur-trimmed tube top, very short flame-shaped skirt, bare legs; fur cuffs on wrists. FEET: short fluffy fur ankle boots, flat, worn on tiptoe. One big orange and deep-red fox tail (no white fur). Colours red-orange and gold. Weapon: fox-fire flames in her palm, short curved claws.
3. SPIDER spirit (zhizhu), slow and calculating, the most mature. FACE: elegant mature oval face, heavy-lidded sleepy eyes with dark purple eyeshadow, beauty mark, dark plum lips in a faint knowing smile. HAIR: tall elaborate updo pierced by eight thin spider-leg hairpins, a short black lace veil over one eye. COVER: covered almost head to toe in a sheer black web-lace bodysuit and long lace gloves, skin visible only THROUGH the lace, plus a deep plunging neckline; a long layered web-pattern skirt. FEET: the ONLY one in high heels: pointed black stiletto heels with straps laced up to the knees. Colours deep violet, black, gold web lines, a dark red hourglass mark on the belt. Weapon: silk spool, fine golden threads from her fingers.
4. CARP spirit (liyu), earnest and naive, dreams of leaping the dragon gate, the youngest-looking. FACE: round soft face, big round innocent eyes, straight blunt bangs, mouth slightly open in eager determination, tiny gold scale dots on the cheeks. HAIR: two short buns with fin-shaped ornaments. COVER: a one-piece scale leotard covering torso and belly, high-cut on the hips; bare arms and bare legs; fin-shaped short half-skirt behind. FEET: flat river sandals with fin-shaped straps, tiptoe. Colours GOLDEN YELLOW and TEAL blue water waves (NOT red, NOT orange). Weapon: round fish-scale shield and a short spear.
5. FLOWER spirit (huayao), soft, timid, afraid of death and desperate to live. FACE: delicate heart-shaped face, big teary eyes looking up, worried raised eyebrows, soft pink lips pressed together, pink blush, petal-shaped tear marks. HAIR: very long soft wavy hair with a peony and petal crown. COVER: a long layered petal dress covering legs to the ankles with a fully bare back and bare arms; front covered by leaves up to the collarbones. FEET: barefoot on tiptoe, green vines wrapping the ankles and toes, small flowers on the feet. Colours peach-pink and leaf-green. Weapon: floating petals around her raised hand.
Rules: landscape 1536x1024, no text, no labels, no Journey-to-the-West characters. Do not use pure white anywhere (use cream or pale amber instead).'
mkdir -p "$WORK"
one() {
  local out=$1 dir=$WORK/$1
  rm -rf "$dir" && mkdir -p "$dir"
  "$CODEX" exec --skip-git-repo-check -C "$dir" -s workspace-write -c model_reasoning_effort='"low"' -i "$REF1" -- \
    "Use your built-in image generation tool to create exactly one image from the prompt below (landscape 1536x1024). The attached image is reference 1; pass it to the image tool as a reference image. Then copy the resulting PNG file into the current working directory as $out.png. Do not do anything else and do not edit any other files.

PROMPT:
$PROMPT" < /dev/null > "$dir/codex.log" 2>&1
  if [[ -f $dir/$out.png ]]; then mv "$dir/$out.png" "$HERE/$out.png" && echo "已出图 $out"; else echo "失败 $out（日志 $dir/codex.log）"; fi
}
for i in $(seq $N); do one roster-$i & done
wait
