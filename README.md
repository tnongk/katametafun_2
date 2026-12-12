# かたメタファン其二

型で堅めた MetaFun。
LuaMetaTeX 上の MetaFun に、Lua 前処理による型付き層を追加する企画です。

LuaMetaTeX の Lua で通常の MetaPost 原文に対して構文と既存の値型に実行前に検査します。
前処理で静的に不具合を発見できるため、METAFONT言語をより安全なしくみの中で書くことができます。
ただし、完全に検査するものではありません。

以下、人工知能が書いています。

## 概要

入力には既存の `.mp` を使い、MPLIB で実行する場合は入力のバイト列をそのまま渡します。精密型（Point / Vector 等）は通常の MetaPost の検査が成立した後の任意の拡張として扱います。

計画と段階は [MetaPost 静的検査計画](./書/MetaPost静的検査計画.md) を参照してください。点・向量・長さ・角度などの精密型を検査し、型消去する旧版はこちらです。[旧かたメタファン](https://github.com/tnongk/katametafun_1)

## 判定

| 判定 | CLI 表示 | 終了コード | 意味 |
| --- | --- | --- | --- |
| 適格 | `ok` | 0 | 対応範囲内で、構文と値型の整合性を確認できた |
| 不適格 | `not-ok` | 1 | 構文違反や型の不整合を確定できた |
| 不明 | `unknown` | 2 | マクロ展開・外部定義・対応範囲外構文に依存する |
| 入出力エラー | `io-error` | 3 | ファイルを読めない・引数がない等 |

複数ファイルを渡した場合は「不適格 > 入出力 > 不明 > 適格」の優先順位で終了コードを返します。診断形式は `ファイル:行:列: 種類: メッセージ` です。

## 使い方

```sh
nix-shell --pure --run 'luametatex --luaonly scripts/mpcheck.lua 図形.mp'
```

実装の内部識別子は日本語のため、実行系は LuaMetaTeX に限ります（PUC Lua では動きません）。

Lua からは `src/mpcheck.lua` の API を使います。

```lua
local mpcheck = dofile("src/mpcheck.lua")
local result = mpcheck.check_file("図形.mp")
-- result.verdict: "ok" | "error" | "unknown" | "io-error"
-- result.diagnostics: { { kind, file, line, column, message, token }, ... }
-- result.source: 検査対象のバイト列（変換しない）
```

## 現在の対応範囲（計画 §1）

- 宣言（`numeric`、`pair`、`path`、`picture`、`string`、`boolean`、`pen`、`color`、`cmykcolor`、`transform`）、代入 `:=`、方程式を含む式文
- 優先順位つきの四則・比較・論理演算、pair / color リテラル、経路接続 `--` / `..` と `cycle`
- 後置変換（`scaled`、`shifted`、`rotated`、`transformed`、`xscaled`、`yscaled`、`slanted`）
- `draw` / `fill` / `drawarrow` と `withpen` / `withcolor` / `withopacity` / `dashed evenly|withdots` 修飾、経路の `tension` / `controls`
- 構文断片マクロ: 本体の先頭から分類する描画修飾句（`def redink = withcolor red enddef;`）、経路接続（`def seg = -- (10, 10) enddef;`）、変換後置（`def big = scaled 2 enddef;`）、単項（`def neg = - enddef;`）、方向指定（`def up = {dir 90} enddef;`）、描画開始（`def beginstroke = draw enddef;`、固定対象つきも可）、文終端（`def semi = ; enddef;`）の7種。断片は `Fragment(開始状態, 終了状態)` として表し、前の断片の終了状態と次の開始状態が一致する場合にだけ合成します（例: `beginstroke fullcircle redink semi`）。断片内の式も型検査し、状態の合わない配置は型エラーとして診断します。断片同士の合成もできます
- コメント、文字列、UTF-8（日本語識別子）、ドット付き名、数値 suffix、CRLF

未宣言変数への代入は MPLIB と同じく変数を作成して右辺の型を登録します。単独の pair は1点の path として `draw` や `path` への代入で受理します（MPLIB 対照で確認）。

- `def` / `vardef` と `expr` 引数。注釈なしで本体から「引数型の組 -> 結果型」の関係を推論し、呼出し時に照合します。例: `vardef twice(expr x) = 2 * x enddef;` は Numeric と Pair の両方で呼べます。種類キーワードは先頭の1回だけが後続の引数全部に掛かります（`vardef mid(expr a, b)`。繰り返すと MPLIB が構文エラーにします）。マクロの再定義は新しい定義で置き換えます

- 分岐・反復・名前生成: 文形式・式形式の `if`（両分岐の型が一致する場合だけ結果を伝えます）、範囲・値リスト・`within` の文形式 `for`、式形式 `for`、`forever` / `exitif` / `exitunless`、`forsuffixes`、`begingroup` / `endgroup`、`save`。`suffix` / `text` 引数は呼出し時に字句列へ代入して再解析します（展開の深さ16まで。名前の途中への suffix の埋め込みは対象外です）。分岐・反復内の `def` は「不明」です。数値 suffix を含む宣言名は MPLIB が拒否するため「不適格」になります

組み込み名前空間として、文 `message` / `show` / `errmessage` と関数 `length` / `arclength` / `unitvector` / `angle` / `bbox` / `boundingbox` を受理し、関数の引数型を検査します。

- 優先順位つき引数 `primary` / `secondary` / `tertiary`: 裸形の単独引数（`vardef isdigit primary d = ...`）を定義でき、括弧なし呼出しでは種別の優先順位で引数を読み取ります。括弧形グループ `(expr/suffix/text ...)` の繰り返しと、分割呼出し `f(1)(2)` にも対応します。文字列の順序比較も受理します

- 記号の束縛: `delimiters zz yy;` で追加の括弧ペアを登録し、`zz 2,3 yy` のような式に使えます。閉じ記号は対応する開き記号と照合します。`let` は右辺の現在の意味（定義済みマクロ・区切り記号・`step`/`until`・`relax` の元になる `\`）を左辺へ写します（`vardef` マクロの別名化は「不明」）。`begingroup` 内で `save` した記号の束縛は群の終了時に復元されます

- 中置演算子定義: `primarydef` / `secondarydef` / `tertiarydef` で自作の中置演算子を定義できます（引数2つ、本体1式。空の本体は両辺を捨てる演算子です）。演算子名は数字を含まない記号でなければなりません

- 記号名マクロ: `def ]] = ] ] enddef;` や `def -- = {curl 1}..{curl 1} enddef;` のような記号を名前とするマクロを字句断片として登録し、使用位置で展開します（深さ16まで）

- `for` 範囲の字句展開: `def byone = step 1 until enddef;` のような範囲断片マクロを登録し、範囲の途中で字句列を展開します。`upto` / `downto` は初期の束縛として用意され、別名化や再定義もできます。循環や解決できない断片は「不明」です

- `input` 文の追従: `check_file` ではファイル名（文字列リテラルまたは裸名、拡張子なしは `.mp` を補います）を基底ディレクトリから解決し、取り込んだ内容を同一環境で続けて検査します。診断には取り込んだファイルの名前と行・列を使います。読めないファイルは入出力エラー、循環は「不明」です。インライン文字列の検査では追従しません

対応範囲外（`primarydef` 等の中置演算子定義、`dashpattern(...)` / `withtransparency`、未知のマクロ呼出し、配列、未宣言識別子の参照）は「不明」として、打ち切った位置と理由を報告します。健全な原始文を拒否しないことを優先しています。実物の `.mp` に対する調査では、キーワード生成マクロ等が最初に当たる「不明」の主因でした（[計画 §5・§7・§8・§9・§10](./書/MetaPost静的検査計画.md)）。

推論は本体をシンボリック型で1回解析して制約を解く方式です（引数6つまで、解1000件まで）。前方参照するマクロや再帰マクロも「不明」になります。本体は定義時点で検査するため、呼ばれないマクロでも全引数型で成立しない本体は「不適格」になります。

## 精密型（任意拡張・`--precise`）

既定では通常の MetaPost の型（`pair` / `numeric` 等）で検査します。`--precise` を付けた場合だけ、旧版 `katametafun` の意味型の最小集合を追加で使えます。

```sh
nix-shell --pure --run 'luametatex --luaonly scripts/mpcheck.lua --precise 図形.型.mp'
```

- 宣言語彙に `point` / `vector` / `length` / `angle` / `closedpath` を加えます（`pair` 宣言は Point の別名です）
- 単位つきリテラルは Length（`3mm` 等）・Angle（`45deg`）として検査します
- `point(x, y)` / `vector(x, y)` コンストラクタを使えます。裸の pair は Point になります
- `Point + Point` は拒否し、中点は `A + (B - A) / 2` のように向量経由で書きます。`fill` は ClosedPath だけを受け付けます
- 精密モードは検査側だけの拡張で、型消去は行いません。既定モードでは従来どおり `pair` の中点計算 `(A + B) / 2` が受理されます

## 試験

```sh
bash scripts/test-mpcheck.sh
nix-shell --pure --run 'bash scripts/test-mplib-contrast.sh'
```

単体・CLI 試験は LuaMetaTeX で実行します（内部識別子が日本語のため）。MPLIB 対照試験は ConTeXt の `\startMPcode` 経由で、適格例が PDF を生成し不適格例が MPLIB エラーになることを確認します。同じ試験一式が GitHub Actions でも実行されます。`shell.nix` は nixpkgs の特定リビジョンに固定されています。

試験には MetaPost 配布物の [`plain.mp`](./tests/fixtures/plain.mp)（[冒頭の抜粋](./tests/fixtures/plain_head.mp)を含む）と [`boxes.mp`](./tests/fixtures/boxes.mp) を使用しており、両ファイルの冒頭に `Public domain` と明記されています。

## 開発環境

`shell.nix` が極小 TeX Live（LuaMetaTeX 2.11.07、ConTeXt LMTX 2025.06.12、MPLIB 3.15）を用意します。

```sh
nix-shell --pure
```
