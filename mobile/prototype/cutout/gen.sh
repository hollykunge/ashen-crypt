#!/bin/bash
# 皮影小样出图：用 codex 自带的出图工具，按 <角色>/prompts.json 出拆件图，存到 <角色>/source/<种类>-<序号>.png。
#
#   bash prototype/cutout/gen.sh body_f_v3 dress_huohu     # 出 N 张备选（默认 3 张）
#
# 竖图：SIZE='portrait 1024x1536' bash gen.sh ...
# Mac 和 Windows（Git Bash）都能跑：codex 在 PATH 里就用它，否则用 ChatGPT 桌面版自带的；设 CODEX 可另指。
# 拆件图里每个部件分开摆、互不相碰，之后由 cut.py / fit_gear.py 按连通块切开。

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
CODEX=${CODEX:-$(command -v codex || echo /Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex)}
WHO=$HERE/$1
KIND=$2
OUT=$WHO/source
WORK=${TMPDIR:-/tmp}/gen-cutout/$1
N=${N:-3}
PY=$(command -v python3 || command -v python)
export PYTHONUTF8=1
mkdir -p "$OUT" "$WORK"

field() { "$PY" -c "import json,sys;d=json.load(open(sys.argv[3]));p=d[sys.argv[1]];print('\n'.join(p.get('refs') or [p['ref']]) if sys.argv[2]=='ref' else p['prompt']+'\n'+d[p.get('style','style')])" "$KIND" "$1" "$WHO/prompts.json"; }
ref_args=()
while IFS= read -r ref; do ref=${ref%$'\r'}; ref_args+=(-i "$WHO/$ref"); done < <(field ref)
PROMPT=$(field prompt)

one() {
  local out=$1
  local dir=$WORK/$out
  rm -rf "$dir" && mkdir -p "$dir"
  "$CODEX" exec --skip-git-repo-check -C "$dir" -s workspace-write -c model_reasoning_effort='"low"' "${ref_args[@]}" -- \
    "Use your built-in image generation tool to create exactly one image from the prompt below (${SIZE:-landscape 1536x1024}). The attached images are the references the prompt talks about, in order (reference 1, reference 2, ...); pass them to the image tool as reference images. Then copy the resulting PNG file into the current working directory as $out.png. Do not do anything else and do not edit any other files.

PROMPT:
$PROMPT" < /dev/null > "$dir/codex.log" 2>&1
  if [[ -f $dir/$out.png ]]; then mv "$dir/$out.png" "$OUT/$out.png" && echo "已出图 $out"; else echo "失败 $out（日志 $dir/codex.log）"; fi
}

for i in $(seq "$N"); do one "$KIND-$i" & done
wait
