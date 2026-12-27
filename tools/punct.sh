#!/bin/sh
# 句読点を足す道具を入れる（任意）。Python 3 が要る。約 200MB。消すのは ~/.local/share/almanote-punct を削除するだけ
set -e
dir=${XDG_DATA_HOME:-$HOME/.local/share}/almanote-punct
base=https://huggingface.co/oboroge0/hayamimi-punct-ja-4class/resolve/main
mkdir -p "$dir"
python3 -m venv "$dir/venv" || { echo 'almanote: python3 -m venv が使えません（Debian なら: sudo apt install python3-venv）' >&2; exit 1; }
"$dir/venv/bin/pip" install -q 'onnxruntime==1.22.*' 'tokenizers==0.22.*' numpy
curl -fL "$base/quantized_ort/punct_4class.int8.onnx" -o "$dir/model.part"
curl -fL "$base/hf/tokenizer.json" -o "$dir/tokenizer.part"
printf '%s  %s\n' 8295f79d0e6c9b2ea8dd2276813a6e5fe121799aaf9a80def45456f28be41461 "$dir/model.part" \
  368d21a3ac020cf7795d4ebe1c7b66ab661fbded97c007250a828253905a803c "$dir/tokenizer.part" | sha256sum -c -
mv "$dir/model.part" "$dir/model.onnx"
mv "$dir/tokenizer.part" "$dir/tokenizer.json"
echo 'almanote: 入れました。ジャーナルに句読点の無い長い文を貼ると、、。と改行を足します'
