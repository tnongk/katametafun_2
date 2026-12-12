-- MetaPost 静的検査器の単体試験（日本語識別子のため LuaMetaTeX 専用）
--   luametatex --luaonly tests/test-mpcheck.lua

local スクリプトパス = (arg and arg[0]) or "tests/test-mpcheck.lua"
local スクリプトディレクトリ = スクリプトパス:match("^(.*)/[^/]*$") or "."
package.path = スクリプトディレクトリ .. "/../src/?.lua;" .. package.path
local 検査器 = require("mpcheck")

local 失敗数 = 0
local 合計 = 0

local function 検査ケース(name, source, expected_verdict, precise)
    合計 = 合計 + 1
    local 結果 = 検査器.check(source, { file = name .. ".mp", precise = precise })
    if 結果.verdict ~= expected_verdict then
        失敗数 = 失敗数 + 1
        local 診断 = 結果.diagnostics[1]
        io.stderr:write(string.format(
            "FAIL %s: expected %s, got %s (%s)\n", name, expected_verdict,
            結果.verdict,
            診断 and 検査器.format_diagnostic(診断) or "<no diagnostic>"))
    end
    if 結果.source ~= source then
        失敗数 = 失敗数 + 1
        io.stderr:write("FAIL " .. name .. ": source bytes were not preserved\n")
    end
    return 結果
end

-- 受け入れ試験（計画 §1）
検査ケース("ok-basic",
    "pair A, B, C;\nA := (0, 0);\nB := (10, 10);\nC := (A + B) / 2;\ndraw A -- B -- C;\n", "ok")

検査ケース("error-type-mismatch",
    "pair A; A := \"文字列\";\n", "error")

検査ケース("error-syntax-missing-paren",
    "pair A;\nA := (1, 2;\n", "error")

検査ケース("unknown-macro-text",
    "pair A;\ndraw some_macro(text) A;\n", "unknown")

-- コメント・UTF-8・CRLF を含んでも検査でき、バイト列が保全される
local 改行入力 = "% コメント with $ % \\\r\npair 点, 点二;\r\ndraw 点 -- 点二;\r\n"
local 改行結果 = 検査ケース("ok-crlf-utf8", 改行入力, "ok")
合計 = 合計 + 1
if 改行結果.source ~= 改行入力 then
    失敗数 = 失敗数 + 1
    io.stderr:write("FAIL crlf-bytes: CRLF input was not preserved\n")
end

-- 基本型と演算
検査ケース("ok-numeric-arith",
    "numeric n; n := 1 + 2 * 3 - 4 / 2;\n", "ok")
検査ケース("error-numeric-plus-string",
    "numeric n; n := 1 + \"s\";\n", "error")
検査ケース("error-pair-times-pair",
    "pair A, B, C; C := A * B;\n", "error")
検査ケース("ok-pair-scaled",
    "pair A; A := 2 * (1, 2);\nA := A / 2;\n", "ok")
検査ケース("ok-plain-decl-all",
    "numeric n; string s; boolean b; path p; picture pic; pen pen;\n"
        .. "color ink; cmykcolor plate; transform tr;\n", "ok")
検査ケース("ok-string-assign",
    "string s; s := \"hi\";\n", "ok")
検査ケース("error-bool-assign-numeric",
    "boolean b; b := 1;\n", "error")
検査ケース("ok-comparison",
    "boolean b; numeric n; b := (n < 3) and true;\n", "ok")
検査ケース("ok-transform-postfix",
    "path p; p := fullcircle scaled 30mm rotated 45 shifted (1, 2);\n", "ok")
検査ケース("error-transform-operand",
    "pair A; A := A scaled \"x\";\n", "error")
検査ケース("ok-draw-modifiers",
    "draw fullcircle withpen pencircle scaled 1pt withcolor red;\n", "ok")
検査ケース("error-draw-numeric",
    "draw 5;\n", "error")
検査ケース("ok-cycle",
    "pair A, B; draw A -- B -- cycle;\n", "ok")
検査ケース("error-pair-cycle",
    "pair A; draw A -- cycle;\n", "error")

-- MPLIB が受理する未宣言変数への代入は型を登録して受理する
検査ケース("ok-undeclared-assign",
    "x := 5;\ndraw (x, 0) -- (1, 1);\n", "ok")

-- 対応範囲外は「不明」（健全な原始文を拒否しない）
検査ケース("unknown-undeclared-use",
    "draw nosuchvar -- (1, 1);\n", "unknown")
-- §2: def は「本体を持つ文マクロ」として検査する（単独式の本体は破棄される）
検査ケース("ok-def-expr-body",
    "def foo(expr x) = x enddef;\n", "ok")
検査ケース("ok-if-basic",
    "numeric n; if n > 0: draw (0,0)--(1,1); fi;\n", "ok")
検査ケース("ok-direction-in-path",
    "pair A, B; draw A{dir 90} -- B;\n", "ok")
検査ケース("ok-draw-dashed-evenly",
    "draw fullcircle dashed evenly;\n", "ok")
検査ケース("ok-array-decl-only",
    "pair A[];\n", "ok")
検査ケース("unknown-function-call",
    "pair A; A := len((1,2));\n", "unknown")

-- 診断の位置
合計 = 合計 + 1
local 位置結果 = 検査器.check("pair A;\nA := \"x\";\n", { file = "pos.mp" })
local 診断 = 位置結果.diagnostics[1]
if not 診断 or 診断.line ~= 2 or 診断.kind ~= "type error" then
    失敗数 = 失敗数 + 1
    io.stderr:write("FAIL diagnostic-position: expected line 2 type error, got "
        .. (診断 and 検査器.format_diagnostic(診断) or "<none>") .. "\n")
end

-- §2: マクロの引数型と結果型（本体から関係を推論し、呼出し時に再利用する）
検査ケース("ok-vardef-twice-numeric",
    "vardef twice(expr x) = 2 * x enddef;\nnumeric n; n := twice(21);\n", "ok")
検査ケース("ok-vardef-twice-pair",
    "vardef twice(expr x) = 2 * x enddef;\npair P; P := twice((1, 2));\n", "ok")
検査ケース("error-vardef-twice-string-call",
    "vardef twice(expr x) = 2 * x enddef;\nnumeric n; n := twice(\"s\");\n", "error")
検査ケース("error-vardef-twice-result-type",
    "vardef twice(expr x) = 2 * x enddef;\nnumeric n; pair P; n := twice(P);\n", "error")
検査ケース("error-vardef-twice-arity",
    "vardef twice(expr x) = 2 * x enddef;\nnumeric n; n := twice(1, 2);\n", "error")
検査ケース("error-vardef-twice-no-parens",
    "vardef twice(expr x) = 2 * x enddef;\nnumeric n; n := twice;\n", "error")
検査ケース("ok-vardef-mid-relation",
    "vardef mid(expr a, b) = (a + b) / 2 enddef;\n"
        .. "pair P; P := mid((0, 0), (2, 4));\n", "ok")
検査ケース("error-vardef-mid-mixed-args",
    "vardef mid(expr a, b) = (a + b) / 2 enddef;\n"
        .. "pair P; P := mid(1, (2, 4));\n", "error")
検査ケース("ok-vardef-with-local-decl",
    "vardef offset(expr p) = pair q; q := p + (1, 1); q enddef;\n"
        .. "pair P; P := offset((0, 0));\n", "ok")
検査ケース("error-vardef-bad-body",
    "vardef bad(expr x) = x + \"s\" enddef;\n", "error")
検査ケース("ok-def-statement-macro",
    "def showit(expr p) = draw p; enddef;\n"
        .. "pair A; A := (0, 0); showit(A);\n", "ok")
検査ケース("error-def-statement-macro-arg",
    "def showit(expr p) = draw p; enddef;\nshowit(5);\n", "error")
検査ケース("error-def-macro-as-expression",
    "def showit(expr p) = draw p; enddef;\nnumeric n; n := showit((1, 2));\n",
    "error")
検査ケース("ok-def-zero-arg-vardef",
    "vardef origin2 = (3, 4) enddef;\npair P; P := origin2;\n", "ok")
検査ケース("ok-macro-redefinition",
    "vardef twice(expr x) = 2 * x enddef;\n"
        .. "vardef twice(expr x) = x + x enddef;\nnumeric n; n := twice(3);\n",
    "ok")
検査ケース("error-macro-name-collides-variable",
    "pair f; vardef f = 1 enddef;\n", "error")
検査ケース("error-variable-decl-after-macro",
    "vardef f = 1 enddef;\npair f;\n", "error")
検査ケース("error-assign-to-macro",
    "vardef f = 1 enddef;\nf := 2;\n", "error")
検査ケース("ok-vardef-uses-earlier-global",
    "pair G; G := (5, 5);\nvardef gp(expr x) = x + G enddef;\n"
        .. "pair P; P := gp((1, 1));\n", "ok")
検査ケース("error-vardef-uses-earlier-global-wrong-call",
    "pair G; G := (5, 5);\nvardef gp(expr x) = x + G enddef;\n"
        .. "numeric n; n := gp(1);\n", "error")
検査ケース("ok-vardef-forward-reference-deferred",
    "vardef a(expr x) = b(x) enddef;\n", "ok")
検査ケース("ok-forward-ref-called",
    "vardef a(expr x) = b(x) enddef;\n"
        .. "vardef b(expr x) = 2 * x enddef;\n"
        .. "numeric n; n := a(21);\n", "ok")
検査ケース("unknown-forward-ref-called-unresolved",
    "vardef a(expr x) = nosuchmacro(x) enddef;\n"
        .. "numeric n; n := a(1);\n", "unknown")
検査ケース("ok-vardef-recursion-deferred",
    "vardef f(expr x) = f(x) enddef;\n", "ok")
検査ケース("unknown-vardef-recursion-called",
    "vardef f(expr x) = f(x) enddef;\n"
        .. "numeric n; n := f(1);\n", "unknown")
検査ケース("ok-def-text-param-def",
    "def m(text t) = t enddef;\n", "ok")
検査ケース("ok-def-suffix-param-def",
    "def m(suffix s) = draw s enddef;\n", "ok")
検査ケース("ok-def-nested-never-called",
    "def outer = def inner = 1 enddef; enddef;\n", "ok")
検査ケース("ok-def-nested-called",
    "def outerx = def innerx = 1 enddef; enddef;\nouterx; innerx;\n", "ok")
検査ケース("ok-def-many-params",
    "vardef many(expr a, b, c, d) = a enddef;\n", "ok")
検査ケース("unknown-def-too-many-params",
    "vardef many(expr a, b, c, d, e, f, g) = a enddef;\n", "unknown")
検査ケース("error-def-repeated-expr",
    "vardef s(expr a, expr b) = a + b enddef;\n", "error")
検査ケース("error-def-missing-enddef",
    "vardef f(expr x) = x;\n", "error")

-- §3: 構文断片の型（分類と、断片内の式の値型を併せて検査する）
検査ケース("ok-fragment-redink",
    "def redink = withcolor red enddef;\ndraw fullcircle redink;\n", "ok")
検査ケース("ok-fragment-redink-plus-withpen",
    "def redink = withcolor red enddef;\n"
        .. "draw fullcircle redink withpen pencircle;\n", "ok")
検査ケース("ok-fragment-composed-modifier",
    "def redink = withcolor red enddef;\n"
        .. "def reddash = redink dashed evenly enddef;\n"
        .. "draw fullcircle reddash;\n", "ok")
検査ケース("error-fragment-modifier-body-type",
    "def badink = withcolor 5 enddef;\n", "error")
検査ケース("error-fragment-modifier-as-expression",
    "def redink = withcolor red enddef;\nnumeric n; n := redink;\n", "error")
検査ケース("error-fragment-modifier-as-statement",
    "def redink = withcolor red enddef;\nredink;\n", "error")
検査ケース("ok-fragment-path-join",
    "def seg = -- (10, 10) -- (20, 0) enddef;\n"
        .. "pair A; path P; A := (0, 0); P := A seg; draw P;\n", "ok")
検査ケース("ok-fragment-path-join-in-draw",
    "def seg = -- (10, 10) enddef;\ndraw (0, 0) seg;\n", "ok")
検査ケース("ok-fragment-path-join-with-param",
    "def link(expr p) = -- p enddef;\ndraw (0, 0) link((5, 5));\n", "ok")
検査ケース("error-fragment-path-join-after-numeric",
    "def seg = -- (10, 10) enddef;\nnumeric n; path P; P := n seg;\n", "error")
検査ケース("error-fragment-path-join-standalone",
    "def seg = -- (10, 10) enddef;\npath P; P := seg;\n", "error")
検査ケース("error-fragment-path-join-bad-operand",
    "def badseg = -- \"s\" enddef;\n", "error")
検査ケース("error-fragment-path-join-as-modifier",
    "def seg = -- (10, 10) enddef;\ndraw fullcircle withcolor red seg;\n", "error")
検査ケース("ok-fragment-transform",
    "def big = scaled 2 enddef;\ndraw fullcircle big;\n", "ok")
検査ケース("ok-fragment-transform-chain",
    "def bigshift = scaled 2 shifted (1, 1) enddef;\n"
        .. "path P; P := fullcircle bigshift;\n", "ok")
検査ケース("ok-fragment-transform-composed",
    "def big = scaled 2 enddef;\ndef bigger = big scaled 3 enddef;\n"
        .. "draw fullcircle bigger;\n", "ok")
検査ケース("error-fragment-transform-on-numeric",
    "def big = scaled 2 enddef;\nnumeric n; n := 5 big;\n", "error")
検査ケース("error-fragment-transform-as-atom",
    "def big = scaled 2 enddef;\nnumeric n; n := big;\n", "error")
検査ケース("error-fragment-transform-bad-operand",
    "def badbig = scaled \"x\" enddef;\n", "error")
検査ケース("ok-fragment-unary-minus",
    "def neg = - enddef;\nnumeric n; n := neg 5;\npair P; P := neg (1, 2);\n", "ok")
検査ケース("error-fragment-unary-on-string",
    "def neg = - enddef;\nstring s; s := neg \"x\";\n", "error")
検査ケース("ok-tension-in-path",
    "draw (0, 0) .. tension 1 .. (10, 10);\n", "ok")
検査ケース("ok-controls-in-path",
    "draw (0, 0) .. controls (1, 2) and (3, 4) .. (10, 10);\n", "ok")
検査ケース("error-tension-wrong-type",
    "draw (0, 0) .. tension \"s\" .. (1, 1);\n", "error")
検査ケース("ok-withopacity",
    "draw fullcircle withopacity 0.5;\n", "ok")
検査ケース("ok-fragment-direction-def",
    "def up = {dir 90} enddef;\n", "ok")

-- §4: 構文状態を添字にした断片合成 Fragment(from, to)
検査ケース("ok-fragment-direction-use",
    "def up = {dir 90} enddef;\npair A, B; A := (0, 0); B := (1, 1);\n"
        .. "draw A up -- B;\n", "ok")
検査ケース("error-fragment-direction-standalone",
    "def up = {dir 90} enddef;\npath P; P := up;\n", "error")
検査ケース("error-direction-after-numeric",
    "draw 5{dir 90};\n", "error")
検査ケース("ok-fragment-draw-prefix",
    "def beginstroke = draw enddef;\nbeginstroke fullcircle;\n", "ok")
検査ケース("ok-fragment-draw-prefix-fixed-target",
    "def circ = draw fullcircle enddef;\ncirc withpen pencircle;\n", "ok")
検査ケース("ok-fragment-draw-prefix-with-modifier-in-body",
    "def redcirc = draw fullcircle withcolor red enddef;\n"
        .. "redcirc dashed evenly;\n", "ok")
検査ケース("error-fragment-draw-prefix-bad-fixed-target",
    "def badfill = fill 5 enddef;\n", "error")
検査ケース("error-fragment-draw-prefix-as-expression",
    "def beginstroke = draw enddef;\npath P; P := beginstroke;\n", "error")
検査ケース("error-fragment-draw-prefix-as-modifier",
    "def beginstroke = draw enddef;\ndraw fullcircle beginstroke;\n", "error")
検査ケース("ok-fragment-statement-end",
    "def semi = ; enddef;\ndraw fullcircle semi\n", "ok")
検査ケース("error-fragment-statement-end-as-expression",
    "def semi = ; enddef;\nnumeric n; n := semi;\n", "error")
検査ケース("ok-fragment-full-composition",
    "def beginstroke = draw enddef;\n"
        .. "def redink = withcolor red enddef;\n"
        .. "def semi = ; enddef;\n"
        .. "beginstroke fullcircle redink semi\n", "ok")

-- §5: 分岐・反復・名前生成
検査ケース("ok-if-elseif-else",
    "boolean b; if b: draw fullcircle; elseif b: draw unitsquare; "
        .. "else: draw fullcircle; fi;\n", "ok")
検査ケース("ok-if-all-branches-create-var",
    "boolean b; if b: numeric x; x := 1; else: numeric x; x := 2; fi;\n"
        .. "numeric y; y := x;\n", "ok")
検査ケース("unknown-if-branch-local-after",
    "boolean b; if b: numeric x; x := 1; fi;\nnumeric y; y := x;\n", "unknown")
検査ケース("error-if-condition-nonboolean",
    "if 5: draw fullcircle; fi;\n", "error")
検査ケース("error-if-branch-type-error",
    "boolean b; if b: numeric n; n := \"s\"; fi;\n", "error")
検査ケース("ok-if-expression",
    "boolean b; numeric n; n := if b: 1 else: 2 fi;\n", "ok")
検査ケース("ok-if-expression-pair-path-join",
    "boolean b; path P; P := if b: (1, 2) else: fullcircle fi;\n", "ok")
検査ケース("unknown-if-expression-type-mismatch",
    "boolean b; b := if b: 1 else: \"s\" fi;\n", "unknown")
検査ケース("unknown-if-expression-no-else",
    "boolean b; numeric n; n := if b: 1 fi;\n", "unknown")
検査ケース("error-if-elseif-condition",
    "boolean c; if c: draw fullcircle; elseif 5: draw unitsquare; fi;\n", "error")
検査ケース("ok-def-inside-if-persists",
    "boolean b; if b: def f = 1 enddef; fi; numeric n; n := f;\n", "ok")
検査ケース("ok-for-upto",
    "for i = 1 upto 3: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("ok-for-step-until",
    "for i = 1 step 2 until 9: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("ok-for-value-list",
    "for i = 10, 20, 30: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("error-for-bound-non-numeric",
    "for i = 1 upto \"x\": draw fullcircle; endfor;\n", "error")
検査ケース("ok-for-within-picture",
    "picture P; for x within P: draw x; endfor;\n", "ok")
検査ケース("error-for-within-nonpicture",
    "for x within 5: draw x; endfor;\n", "error")
検査ケース("unknown-for-var-after-loop",
    "for i = 1 upto 2: draw (0, 0) -- (1, 1); endfor;\nnumeric n; n := i;\n",
    "unknown")
検査ケース("ok-forever-exitunless",
    "numeric n; n := 0; forever: n := n + 1; exitunless n < 3; endfor;\n", "ok")
検査ケース("unknown-exit-outside-loop",
    "exitif true;\n", "unknown")
検査ケース("ok-for-expression",
    "path P; P := for i = 1 upto 3: (i, 0) -- endfor (0, 0); draw P;\n", "ok")
検査ケース("ok-for-expression-cycle-tail",
    "path P; P := for i = 1 upto 3: (i, 0) -- endfor cycle;\n", "ok")
検査ケース("error-for-expression-no-join",
    "path P; P := for i = 1 upto 3: (i, 0) endfor (0, 0);\n", "error")
検査ケース("ok-forsuffixes",
    "numeric xa; numeric xb;\nforsuffixes v = xa, xb: v := 5; endfor;\n", "ok")
検査ケース("error-forsuffixes-body-type",
    "numeric xa; string xb;\nforsuffixes v = xa, xb: v := 5; endfor;\n", "error")
検査ケース("ok-forsuffixes-undeclared-target",
    "forsuffixes v = nosuch: draw fullcircle; endfor;\n", "ok")
検査ケース("ok-suffix-param",
    "numeric x; def setx(suffix s) = s := 5 enddef; setx(x);\n", "ok")
検査ケース("error-suffix-param-wrong-target-type",
    "string t; def setx(suffix s) = s := 5 enddef; setx(t);\n", "error")
検査ケース("unknown-suffix-param-nonstatic-arg",
    "numeric x; def setx(suffix s) = s := 5 enddef; setx((x));\n", "unknown")
検査ケース("ok-text-param-statement",
    "def show(text t) = draw t enddef; show(fullcircle);\n", "ok")
検査ケース("ok-text-param-expression-numeric",
    "vardef twice2(text t) = t + t enddef;\nnumeric n; n := twice2(21);\n", "ok")
検査ケース("ok-text-param-expression-pair",
    "vardef pair2(text t) = t + t enddef;\npair P; P := pair2((1, 2));\n", "ok")
検査ケース("error-text-param-body-type",
    "def show(text t) = draw t enddef; show(5);\n", "error")
検査ケース("unknown-dynamic-recursion",
    "def r(text t) = r(t) enddef; r(1);\n", "unknown")
検査ケース("ok-begingroup",
    "begingroup numeric x; x := 1; endgroup; draw fullcircle;\n", "ok")
検査ケース("unknown-begingroup-var-after",
    "begingroup numeric x; x := 1; endgroup;\nnumeric y; y := x;\n", "unknown")
検査ケース("ok-save-statement",
    "numeric x; save x; x := 5;\n", "ok")

検査ケース("error-decl-numeric-suffix",
    "numeric x1;\n", "error")
検査ケース("ok-decl-dotted-name",
    "pair a.b; a.b := (1, 2);\n", "ok")

-- §6: 精密型（任意拡張。既定モードでは無効）
検査ケース("ok-precise-midpoint-via-vector",
    "point A, B, C; A := (0, 0); B := (2, 2); C := A + (B - A) / 2;\n", "ok", true)
検査ケース("error-precise-point-plus-point",
    "point A, B, C; C := A + B;\n", "error", true)
検査ケース("error-precise-midpoint-form",
    "point A, B, C; C := (A + B) / 2;\n", "error", true)
検査ケース("ok-precise-length-angle",
    "length L; angle T; L := 3mm + 4mm; T := 45deg; length M; M := L * 2;\n",
    "ok", true)
検査ケース("error-precise-length-plus-angle",
    "length L; angle T; numeric n; n := L + T;\n", "error", true)
検査ケース("error-precise-length-assign-numeric",
    "length L; L := 5;\n", "error", true)
検査ケース("ok-precise-closedpath-fill",
    "closedpath C; C := fullcircle; fill C;\n", "ok", true)
検査ケース("error-precise-fill-open-path",
    "path P; P := fullcircle; fill P;\n", "error", true)
検査ケース("ok-precise-vardef-inference",
    "vardef addv(expr a, b) = a + b enddef;\n"
        .. "point P; P := addv((1, 1), vector(1, 0));\n"
        .. "length L; L := addv(1mm, 2mm);\n", "ok", true)
検査ケース("error-precise-rotated-numeric",
    "path P; P := fullcircle rotated 30;\n", "error", true)
検査ケース("ok-precise-rotated-angle",
    "path P; P := fullcircle rotated 30deg;\n", "ok", true)
検査ケース("ok-precise-shifted-vector",
    "point A; A := (0, 0); A := A shifted vector(1, 1);\n", "ok", true)
検査ケース("error-precise-shifted-pair-literal",
    "point A; A := (0, 0); A := A shifted (1, 1);\n", "error", true)
検査ケース("error-precise-negative-point",
    "point A, B; B := -A;\n", "error", true)
検査ケース("ok-precise-cycle-closedpath",
    "point A, B; closedpath C; C := A -- B -- cycle;\n", "ok", true)
検査ケース("unknown-plain-point-decl",
    "point A;\n", "unknown")
検査ケース("ok-default-midpoint-unchanged",
    "pair A, B, C; A := (0, 0); B := (10, 10); C := (A + B) / 2;\n", "ok")

-- §7: 組み込み名前空間
検査ケース("ok-builtin-message",
    "message \"hello\"; draw fullcircle;\n", "ok")
検査ケース("ok-builtin-message-paren",
    "message(\"hello\"); draw fullcircle;\n", "ok")
検査ケース("ok-builtin-show",
    "numeric n; n := 5; show n; show \"hi\"; draw fullcircle;\n", "ok")
検査ケース("ok-builtin-errmessage-statement",
    "errmessage \"oops\"; draw fullcircle;\n", "ok")
検査ケース("ok-builtin-length-arclength",
    "numeric n; n := length(fullcircle); n := arclength(fullcircle);\n", "ok")
検査ケース("ok-builtin-unitvector-angle-bbox",
    "pair P; P := unitvector((3, 4)); numeric a; a := angle(P);\n"
        .. "path Q; Q := bbox(fullcircle);\n", "ok")
検査ケース("ok-builtin-length-string-arg",
    "numeric n; n := length(\"s\");\n", "ok")
検査ケース("error-builtin-angle-string-arg",
    "numeric n; n := angle(\"s\");\n", "error")
検査ケース("error-builtin-arity",
    "numeric n; n := angle((1, 0), (2, 2));\n", "error")
検査ケース("ok-builtin-precise-signatures",
    "angle A; A := angle(vector(1, 0)); length L; L := arclength(fullcircle);\n"
        .. "path P; P := bbox(fullcircle);\n", "ok", true)
検査ケース("error-builtin-precise-unitvector-point",
    "point P; vector V; V := unitvector(P);\n", "error", true)

-- §8: 優先順位つき引数（primary/secondary/tertiary）と引数リストの形
検査ケース("ok-bare-primary-isdigit",
    "vardef isdigit primary d = (\"0\" <= d) and (d <= \"9\") enddef;\n"
        .. "boolean b; b := isdigit \"5\";\n", "ok")
検査ケース("ok-bare-primary-paren-call",
    "vardef f primary x = x + 1 enddef;\nnumeric n; n := f(5);\n", "ok")
検査ケース("ok-bare-secondary",
    "vardef f secondary x = x + 1 enddef;\nnumeric n; n := f 1 + 2;\n", "ok")
検査ケース("ok-bare-tertiary",
    "vardef f tertiary x = x * 2 enddef;\nnumeric n; n := f 1 + 2;\n", "ok")
検査ケース("ok-bare-expr",
    "vardef f expr x = x + 1 enddef;\nnumeric n; n := f 5;\n", "ok")
検査ケース("ok-two-groups-expr-text",
    "vardef f(expr a)(text b) = a enddef;\nnumeric n; n := f(1)(2);\n", "ok")
検査ケース("ok-groups-split-call",
    "vardef f(expr a, b) = a + b enddef;\nnumeric n; n := f(1)(2);\n", "ok")
検査ケース("error-expr-group-noparen-call",
    "vardef f(expr x) = x + 1 enddef;\nnumeric n; n := f 5;\n", "error")
検査ケース("error-primary-in-parens",
    "vardef f(primary x) = x enddef;\n", "error")
検査ケース("ok-bare-suffix-stmt-noparen",
    "numeric q; def setq suffix s = s := 5 enddef; setq q;\n", "ok")
検査ケース("ok-bare-text-stmt-noparen",
    "def showit text t = draw t enddef; showit fullcircle;\n", "ok")
検査ケース("ok-string-comparison",
    "boolean b; b := (\"a\" < \"b\");\n", "ok")
検査ケース("error-bare-primary-arg-type",
    "vardef f primary x = x + 1 enddef;\nnumeric n; n := f \"s\";\n", "error")

-- §9: 制約推論による引数型の推論（列挙に代わる方式）
検査ケース("ok-solver-sum5",
    "vardef sum5(expr a, b, c, d, e) = a + b + c + d + e enddef;\n"
        .. "numeric n; n := sum5(1, 2, 3, 4, 5);\n"
        .. "pair P; P := sum5((0, 0), (1, 1), (2, 2), (3, 3), (4, 4));\n", "ok")
検査ケース("error-solver-sum5-mixed",
    "vardef sum5(expr a, b, c, d, e) = a + b + c + d + e enddef;\n"
        .. "numeric n; n := sum5(1, 2, 3, 4, (5, 5));\n", "error")
検査ケース("ok-solver-unused-params",
    "vardef first(expr a, b, c) = a enddef;\n"
        .. "numeric n; n := first(1, \"s\", fullcircle);\n", "ok")
検査ケース("ok-solver-spring-like",
    "vardef spring(expr a, b, w, h, n) = (a -- b) scaled w enddef;\n"
        .. "path P; P := spring((0, 0), (1, 1), 2, 3, 4);\n", "ok")
検査ケース("error-solver-unsatisfiable",
    "vardef bad(expr x) = x + \"s\" enddef;\n", "error")

-- §10: input 文の追従
検査ケース("unknown-input-inline",
    "input \"x.mp\";\n", "unknown")
do
    local 対象列 = {
        { "ok-input-follow", "tests/fixtures/input_main.mp", "ok" },
        { "ok-input-bare", "tests/fixtures/input_bare.mp", "ok" },
        { "unknown-input-cycle", "tests/fixtures/input_cycle_a.mp", "unknown" },
        { "io-input-missing", "tests/fixtures/input_missing.mp", "io-error" },
        { "ok-library-load", "tests/fixtures/libload.mp", "ok" },
        { "unknown-library-call", "tests/fixtures/boxcall.mp", "unknown" },
    }
    for _, 項目 in ipairs(対象列) do
        合計 = 合計 + 1
        local 結果 = 検査器.check_file(項目[2])
        if 結果.verdict ~= 項目[3] then
            失敗数 = 失敗数 + 1
            local 診断 = 結果.diagnostics[1]
            io.stderr:write(string.format(
                "FAIL %s: expected %s, got %s (%s)\n", 項目[1], 項目[3],
                結果.verdict,
                診断 and 検査器.format_diagnostic(診断) or "<no diagnostic>"))
        end
    end
end

-- §11.1: 記号の束縛（delimiters / let / save）
検査ケース("ok-delimiters-pair",
    "delimiters zz yy; pair P; P := zz 2,3 yy;\n", "ok")
検査ケース("ok-delimiters-standard",
    "delimiters (); pair P; P := (1,2);\n", "ok")
検査ケース("error-delimiters-wrong-close",
    "delimiters zz yy; pair P; P := zz 2,3 );\n", "error")
検査ケース("ok-let-macro-alias",
    "def drawsq(expr p) = draw p; enddef; let dsq = drawsq;\n"
        .. "pair A; dsq(A);\n", "ok")
検査ケース("unknown-let-vardef-alias",
    "vardef twice(expr x) = 2 * x enddef; let double = twice;\n", "unknown")
検査ケース("ok-let-ww-close",
    "delimiters zz yy; let ww = yy; pair P; P := zz 2,3 ww;\n", "ok")
検査ケース("error-let-ww-open",
    "delimiters zz yy; let ww = zz; pair P; P := ww 2,3 yy;\n", "error")
検査ケース("ok-let-relax",
    "let relax = \\; relax; numeric n; n := relax 7;\n", "ok")
検査ケース("unknown-let-variable",
    "numeric a; let b = a;\n", "unknown")
検査ケース("unknown-let-inside-if",
    "boolean b; if b: let relax = \\; fi;\n", "unknown")
検査ケース("unknown-let-coloneq-vardef-alias",
    "vardef twice(expr x) = 2 * x enddef; let double := twice;\n", "unknown")
検査ケース("ok-group-save-let-restores",
    "def f(expr p) = draw p; enddef; def g(expr p) = fill p; enddef;\n"
        .. "begingroup save f; let f = g; endgroup;\n"
        .. "picture P; f(P);\n", "ok")
検査ケース("error-group-let-persists-unsaved",
    "def f(expr p) = draw p; enddef; def g(expr p) = fill p; enddef;\n"
        .. "begingroup let f = g; endgroup;\n"
        .. "picture P; f(P);\n", "error")

-- §11.2: for 範囲の字句展開
検査ケース("ok-for-byone",
    "def byone = step 1 until enddef;\n"
        .. "for i = 1 byone 3: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("ok-for-downto-initial",
    "for i = 3 downto 1: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("ok-for-expression-byone",
    "def byone = step 1 until enddef;\n"
        .. "path P; P := for i = 1 byone 3: (i, 0) -- endfor (0, 0);\n", "ok")
検査ケース("ok-for-alias-upto",
    "let myup = upto;\nfor i = 1 myup 3: draw fullcircle; endfor;\n", "ok")
検査ケース("ok-for-redefine-upto",
    "def upto = step 2 until enddef;\n"
        .. "for i = 1 upto 6: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("ok-for-until-fragment",
    "def myuntil = until enddef;\n"
        .. "for i = 1 step 2 myuntil 9: draw (i, 0) -- (1, 1); endfor;\n", "ok")
検査ケース("error-for-range-interval-type",
    "def badstep = step \"x\" until enddef;\n"
        .. "for i = 1 badstep 3: draw fullcircle; endfor;\n", "error")
検査ケース("unknown-for-range-cycle",
    "def aa = step 1 until enddef; def bb = aa enddef; def aa = bb enddef;\n"
        .. "for i = 1 bb 3: draw fullcircle; endfor;\n", "unknown")
検査ケース("unknown-for-range-unresolved",
    "for i = 1 nosuchfrag 3: draw fullcircle; endfor;\n", "unknown")
検査ケース("unknown-keyword-fragment-with-params",
    "def f(expr x) = step x until enddef;\n", "unknown")
検査ケース("ok-exitunless-def",
    "def exitunless2 expr c = exitif not c enddef;\n"
        .. "boolean b; b := true;\n"
        .. "for i = 1 upto 2: exitunless2 b; endfor;\n", "ok")

-- §11.3: 記号名マクロ（字句器の角括弧切り出しと記号断片の展開）
検査ケース("ok-symbol-def-brackets",
    "def ]] = ] ] enddef; draw fullcircle;\n", "ok")
検査ケース("ok-symbol-def-dashdash",
    "def -- = {curl 1}..{curl 1} enddef;\n"
        .. "pair A, B; A := (0, 0); B := (1, 1); draw A -- B;\n", "ok")
検査ケース("ok-symbol-def-triple-dash",
    "def --- = .. tension 1 .. enddef;\n"
        .. "pair A, B; A := (0, 0); B := (1, 1); draw A --- B;\n", "ok")
検査ケース("unknown-symbol-expand-cycle",
    "def ]] = ]] enddef; ]];\n", "unknown")
検査ケース("ok-eqeq-as-equals",
    "boolean b; numeric n; n := 5; b := (n == 5);\n", "ok")

-- §12: 中置演算子定義（primarydef / secondarydef / tertiarydef）
検査ケース("ok-primarydef-empty-discard",
    "def gobble primary g = enddef;\n"
        .. "primarydef g gobbled gg = enddef;\n"
        .. "numeric n; n := 5 gobbled 6 + 7;\n", "ok")
検査ケース("error-operator-name-digit",
    "primarydef a plus2 b = a + b enddef;\n", "error")
検査ケース("ok-primarydef-arithmetic",
    "primarydef a plusx b = a + b enddef;\n"
        .. "numeric n; n := 1 plusx 2;\n", "ok")
検査ケース("ok-secondarydef",
    "secondarydef a mulx b = a * b enddef;\n"
        .. "numeric n; n := 2 * 3 mulx 4;\n", "ok")
検査ケース("ok-tertiarydef",
    "tertiarydef a plusy b = a + b enddef;\n"
        .. "numeric n; n := 1 + 2 plusy 3;\n", "ok")
検査ケース("error-primarydef-arg-type",
    "primarydef a plusx b = a + b enddef;\n"
        .. "numeric n; n := 1 plusx \"s\";\n", "error")
検査ケース("ok-operator-in-macro-body",
    "primarydef a plusx b = a + b enddef;\n"
        .. "vardef twice2(expr x) = x plusx x enddef;\n"
        .. "numeric n; n := twice2(3);\n", "ok")
検査ケース("ok-symbol-operator",
    "primarydef a == b = a enddef;\n", "ok")
検査ケース("ok-symbol-operator-power",
    "primarydef x**y = if y=2: x*x else: takepower y of x fi enddef;\n"
        .. "numeric n; n := 2**3;\n", "ok")

検査ケース("ok-newinternal-decl",
    "newinternal eps, infinity; eps := .00049; infinity := 4095.99998;\n", "ok")

検査ケース("ok-pair-equality",
    "pair a, b; boolean f; f := (a = b);\n", "ok")
検査ケース("error-pair-neq",
    "pair a, b; boolean f; f := (a <> b);\n", "error")
検査ケース("ok-chained-equation",
    "pair up, down; up = -down = (0, 1);\n", "ok")

検査ケース("ok-prefix-makepath",
    "path P; P := makepath pencircle;\n", "ok")
検査ケース("ok-prefix-point-of",
    "pair P; P := point 0.5 of fullcircle;\n", "ok")
検査ケース("ok-prefix-subpath-of",
    "path P; P := subpath (0, 2) of fullcircle;\n", "ok")
検査ケース("ok-prefix-xpart",
    "numeric n; n := xpart (3, 4);\n", "ok")
検査ケース("ok-prefix-length-noparen",
    "numeric n; n := length fullcircle;\n", "ok")
検査ケース("error-prefix-point-of-nonnumeric",
    "pair P; P := point \"s\" of fullcircle;\n", "error")
検査ケース("ok-equation-color",
    "color c; c = (0, 0, 0);\n", "ok")
検査ケース("ok-equation-path-constants",
    "path fc; fc = (0,0)--(1,0)--(1,1)--(0,1)--cycle;\n", "ok")

検査ケース("ok-for-value-list-pairs",
    "for z = origin, (1, 0), (0, 1): draw z -- (1, 1); endfor;\n", "ok")
検査ケース("error-for-value-list-mixed",
    "for v = 1, \"s\": draw fullcircle; endfor;\n", "error")

検査ケース("ok-implicit-decl-equation",
    "w = 0; draw (w, 0) -- (1, 1);\n", "ok")
検査ケース("ok-readstring-builtin",
    "string s; s := readstring;\n", "ok")
検査ケース("ok-hide-idiom",
    "def hide(text t) = exitif numeric begingroup t;endgroup; enddef;\n"
        .. "hide(show 7);\n", "ok")

検査ケース("ok-implicit-multiplication",
    "numeric join_radius; numeric n; n := 2join_radius;\n", "ok")

検査ケース("ok-array-1d",
    "pair pts[]; pts[1] := (1, 2); draw pts[1] -- (0, 0);\n", "ok")
検査ケース("ok-array-2d",
    "numeric grid[][]; grid[1][2] := 5;\n", "ok")
検査ケース("error-array-subscript-type",
    "pair pts[]; pts[\"s\"] := (1, 2);\n", "error")
検査ケース("error-array-dims",
    "numeric grid[][]; grid[1] := 5;\n", "error")
検査ケース("error-array-element-type",
    "pair pts[]; pts[1] := 5;\n", "error")

検査ケース("ok-suffix-param-macro",
    "pair laboff.top, laboff.bot; laboff.top := (1, 2); laboff.bot := (3, 4);\n"
        .. "vardef choose@#(expr p) = p + laboff@# enddef;\n"
        .. "pair P; P := choose.top((10, 10));\n", "ok")
検査ケース("unknown-suffix-param-missing-var",
    "pair laboff.top; laboff.top := (1, 2);\n"
        .. "vardef choose@#(expr p) = p + laboff@# enddef;\n"
        .. "pair P; P := choose.left((10, 10));\n", "unknown")

検査ケース("ok-typetest-secondary-def",
    "def choose secondary q = if numeric q: q else: 0 fi enddef;\n"
        .. "numeric n; n := choose 5;\n", "ok")

検査ケース("ok-if-fragment-pickup-like",
    "def numeric_pickup_ primary q = show q; enddef;\n"
        .. "def pen_pickup_ primary q = show q; enddef;\n"
        .. "def pickup2 primary q =\n"
        .. "  if numeric q: numeric_pickup_ else: pen_pickup_ fi q enddef;\n"
        .. "pen currentpen; pickup2 pencircle;\n", "ok")
検査ケース("unknown-if-fragment-missing-operand",
    "def g primary q = show q; enddef;\n"
        .. "def f2 = if true: g else: g fi enddef;\n"
        .. "numeric n; n := f2;\n", "unknown")

検査ケース("ok-array-implicit",
    "arr[1] := (1, 2); pair P; P := arr[1];\n", "ok")
検査ケース("unknown-array-implicit-index",
    "arr[\"s\"] := (1, 2);\n", "unknown")

検査ケース("ok-if-typetest-pruning",
    "pair pts[]; pts[1] := (1, 2);\n"
        .. "def useidx primary q = if numeric q: numpart else: pairpart fi q enddef;\n"
        .. "def numpart primary q = pts[q] enddef;\n"
        .. "def pairpart primary q = (0, 0) enddef;\n"
        .. "pair P; P := useidx((1, 2));\n", "ok")

検査ケース("ok-dump-statement",
    "draw fullcircle; dump\n", "ok")
検査ケース("ok-let-in-macro-body",
    "tertiarydef p onx d = p shifted (d, 0) enddef;\n"
        .. "vardef dashlike(text t) = save w; let on = onx; w = 0; "
        .. "nullpicture t enddef;\n"
        .. "picture P; P := dashlike(on 3);\n", "ok")

検査ケース("ok-chained-assign",
    "numeric a, b; a := b := 3bp;\n", "ok")
検査ケース("ok-unknown-guard-decl",
    "if unknown Mzero: newinternal Mzero; Mzero := -16384; fi;\n"
        .. "numeric n; n := Mzero;\n", "ok")

検査ケース("ok-exitmacro-in-loop",
    "def myexit(expr c) = exitif c enddef;\n"
        .. "for i = 1 upto 3: myexit(i > 2); endfor;\n", "ok")
検査ケース("error-exitmacro-outside-loop",
    "def myexit(expr c) = exitif c enddef;\n"
        .. "myexit(true);\n", "error")
検査ケース("ok-exitmacro-wrapper-in-loop",
    "def myexit(expr c) = exitif c enddef;\n"
        .. "def wrapit = myexit(true) enddef;\n"
        .. "for i = 1 upto 3: wrapit; endfor;\n", "ok")
検査ケース("error-exitmacro-wrapper-outside-loop",
    "def myexit(expr c) = exitif c enddef;\n"
        .. "def wrapit = myexit(true) enddef;\n"
        .. "wrapit;\n", "error")
検査ケース("error-deferred-exitmacro-outside-loop",
    "def myexit2(expr c) = exitif c; later1(c) enddef;\n"
        .. "def later1(expr x) = show x; enddef;\n"
        .. "myexit2(true);\n", "error")

検査ケース("error-implicit-array-plus-string",
    "show qq[1] + \"text\";\n", "error")
検査ケース("ok-scantokens-literal",
    "numeric abc; abc := 5; show scantokens \"abc\";\n", "ok")
検査ケース("ok-scantokens-str",
    "numeric demo; demo := 7; show scantokens str demo;\n", "ok")
検査ケース("ok-scantokens-var",
    "string s; s := \"abc\"; numeric abc; abc := 9; show scantokens s;\n", "ok")
検査ケース("ok-scantokens-concat",
    "string s; s := \"ab\" & \"c\"; numeric abc; abc := 1; show scantokens s;\n", "ok")
検査ケース("unknown-scantokens-var-unassigned",
    "string s; show scantokens s;\n", "unknown")
検査ケース("error-scantokens-numeric",
    "numeric n; show scantokens n;\n", "error")
検査ケース("ok-forsuffixes-scantokens-stmt",
    "numeric demo; string s; s := \"demo\";\n"
        .. "forsuffixes $ = scantokens s: $ := 5; endfor; show demo;\n", "ok")
検査ケース("ok-forsuffixes-expr-scantokens",
    "pair demo; string s; s := \"demo\";\n"
        .. "if forsuffixes $ = scantokens s: not pair $ endfor:\n"
        .. "  pair e; else: pair f; fi\n", "ok")
検査ケース("ok-for-single-value",
    "for i = 5: show i; endfor; for s = \"x\": show s; endfor;\n", "ok")
検査ケース("ok-dotted-text-param-declares",
    "def gdmac_ text _n = pair _n.off enddef; gdmac_ demo;\n"
        .. "numeric n; n := xpart demo.off;\n", "ok")
検査ケース("ok-scantokens-text-arg",
    "string _n_, _n_gen_; _n_ := \"demo\"; _n_gen_ := _n_;\n"
        .. "def gdmac_ text _n = pair _n.off enddef;\n"
        .. "expandafter gdmac_ scantokens _n_gen_;\n"
        .. "numeric n; n := xpart demo.off;\n", "ok")
検査ケース("unknown-pair-literal-implicit-elem",
    "pair P; P := (qq[1], 2);\n", "unknown")
検査ケース("error-pair-literal-string-coord",
    "pair P; P := (\"s\", 2);\n", "error")
検査ケース("ok-deferred-forsuffixes-counter-restored",
    "def -- = {curl 1}..{curl 1} enddef;\n"
        .. "vardef bad_ =\n"
        .. "  forsuffixes $ = a: nosuchvar endfor\n"
        .. "enddef;\n"
        .. "path P; P = origin--(1,0);\n", "ok")
検査ケース("ok-static-eval-string-macro",
    "vardef twice_str(expr s) = s & s enddef;\n"
        .. "numeric abab; string t; t := twice_str(\"ab\");\n"
        .. "show scantokens t;\n", "ok")
検査ケース("ok-static-eval-writeback",
    "string g; def setg(expr s) = g := s enddef; setg(\"demo\");\n"
        .. "numeric demo; show scantokens g;\n", "ok")
検査ケース("ok-forsuffixes-decl-persists",
    "numeric a; forsuffixes $ = a: numeric b; endfor;\n"
        .. "numeric n; n := b;\n", "ok")
検査ケース("ok-not-typetest-if-decl",
    "pair demo; if not pair demo.off: pair demo.off; fi\n"
        .. "numeric n; n := xpart demo.off;\n", "ok")
検査ケース("ok-let-plus-binary",
    "let plus = +; numeric n; n := 1 plus 5;\n", "ok")
検査ケース("ok-let-plus-unary",
    "let plus = +; numeric n; n := plus 5;\n", "ok")
検査ケース("ok-let-minus-binary-unary",
    "let m = -; numeric n; n := 10 m 3; numeric q; q := m 5;\n", "ok")
検査ケース("error-let-plus-pair-numeric",
    "let plus = +; pair P; P := (1,2) plus 3;\n", "error")
検査ケース("error-let-chain-add-keeps-plus",
    "let add = +; let plus = -; pair P; P := (1,2) add 3;\n", "error")
検査ケース("ok-let-chain-minus",
    "let add = +; let plus = -; numeric n; n := 10 plus 3;\n", "ok")
検査ケース("error-let-star-precedence",
    "let t = *; pair P; P := (1,2) t 3 + 4;\n", "error")
検査ケース("error-custom-infix-unary",
    "tertiarydef a plus b = a+b enddef; numeric n; n := plus 5;\n", "error")
検査ケース("error-let-star-unary",
    "let t = *; numeric n; n := t 5;\n", "error")
検査ケース("error-let-plus-unary-string",
    "let p = +; string s; s := p \"x\";\n", "error")
検査ケース("ok-let-coloneq-operator",
    "let plus := +; numeric n; n := 1 plus 5;\n", "ok")
検査ケース("ok-let-of-custom-recv",
    "tertiarydef a cat b = a&b enddef; let join = cat;\n"
        .. "tertiarydef a cat b = a+b enddef;\n"
        .. "string s; s := \"x\" join \"y\";\n", "ok")
検査ケース("ok-decl-overrides-custom-infix",
    "tertiarydef a plus b = a+b enddef; numeric plus[]; plus5 := 7;\n"
        .. "numeric n; n := 1plus5;\n", "ok")
検査ケース("ok-group-save-let-operator-restores",
    "numeric plus[]; plus5 := 7;\n"
        .. "begingroup; save plus; let plus = +; show 1 plus 5; endgroup;\n"
        .. "numeric n; n := 1plus5;\n", "ok")
検査ケース("ok-group-let-operator-persists",
    "numeric plus[]; plus5 := 7;\n"
        .. "begingroup; let plus = +; endgroup;\n"
        .. "numeric n; n := 1 plus 5;\n", "ok")
検査ケース("ok-let-and",
    "boolean b; b := true; let alt = and; boolean c; c := b alt false;\n", "ok")
検査ケース("ok-let-amp",
    "let c = &; string s; s := \"a\" c \"b\";\n", "ok")
検査ケース("unknown-let-primitive-rebind",
    "let += -; show 1 + 5;\n", "unknown")
検査ケース("error-binding-change-recheck",
    "tertiarydef a plus b = a&b enddef;\n"
        .. "vardef calc = \"x\" plus \"y\" enddef;\n"
        .. "tertiarydef a plus b = a+b enddef;\n"
        .. "string s; s := calc;\n", "error")
検査ケース("ok-calc-before-let-pair",
    "pair plus[]; plus5 := (3,4); vardef calc = 1plus5 enddef;\n"
        .. "pair P; P := calc;\n", "ok")
検査ケース("ok-calc-after-let-numeric",
    "pair plus[]; plus5 := (3,4); vardef calc = 1plus5 enddef;\n"
        .. "let plus = +; numeric n; n := calc;\n", "ok")
検査ケース("error-calc-after-let-pair",
    "pair plus[]; plus5 := (3,4); vardef calc = 1plus5 enddef;\n"
        .. "let plus = +; pair P; P := calc;\n", "error")
検査ケース("error-calc-via-wrapper-after-let",
    "pair plus[]; plus5 := (3,4); vardef calc = 1plus5 enddef;\n"
        .. "vardef wrap = calc enddef;\n"
        .. "let plus = +; pair P; P := wrap;\n", "error")
検査ケース("ok-calc-via-wrapper-numeric",
    "pair plus[]; plus5 := (3,4); vardef calc = 1plus5 enddef;\n"
        .. "vardef wrap = calc enddef;\n"
        .. "let plus = +; numeric n; n := wrap;\n", "ok")
検査ケース("ok-nospace-array-before-let",
    "pair plus[]; plus5 := (3,4); pair P; P := 1plus5;\n", "ok")
検査ケース("error-nospace-after-let-plus",
    "pair plus[]; plus5 := (3,4); let plus = +; pair P; P := 1plus5;\n",
    "error")
検査ケース("ok-ws-array-space-subscript",
    "pair plus[]; plus5 := (3,4); pair P; P := 2 plus 5;\n", "ok")
検査ケース("ok-let-bp-nospace",
    "let bp = +; numeric n; n := 2bp5;\n", "ok")
検査ケース("ok-let-bp-nospace-precise",
    "let bp = +; numeric n; n := 2bp5;\n", "ok", true)
検査ケース("ok-unit-space",
    "numeric n; n := 2 bp;\n", "ok")
検査ケース("ok-unit-var-overrides",
    "pair bp; bp := (1,2); pair P; P := 2 bp;\n", "ok")
検査ケース("ok-dot-bound-component",
    "numeric km; km := 10; let a = +; numeric n; n := km.a5;\n", "ok")
検査ケース("error-let-assign-bound-prefix",
    "let plus = +; plus5 := 7;\n", "error")
検査ケース("ok-assign-space-subscript",
    "numeric plus[]; plus 5 := 7; numeric n; n := plus5;\n", "ok")
検査ケース("ok-unary-bound-nospace",
    "numeric plus[]; plus5 := 7; let plus = +; numeric n; n := plus5;\n",
    "ok")
検査ケース("error-vardef-redef-via-caller",
    "vardef f = 1 enddef; vardef usef = f enddef;\n"
        .. "vardef f = (1,2) enddef; numeric n; n := usef;\n", "error")
検査ケース("ok-vardef-redef-via-caller-pair",
    "vardef f = 1 enddef; vardef usef = f enddef;\n"
        .. "vardef f = (1,2) enddef; pair P; P := usef;\n", "ok")
検査ケース("error-infix-redef-via-infix",
    "tertiarydef a plus b = a+b enddef;\n"
        .. "tertiarydef a mid b = a plus b enddef;\n"
        .. "tertiarydef a plus b = (a,b) enddef;\n"
        .. "numeric n; n := 1 mid 2;\n", "error")
検査ケース("error-let-digit-lhs",
    "let plus5 = +; show 1 plus5 2;\n", "error")
検査ケース("error-let-operator-to-def-bare",
    "let plus = +; def dbl(expr x) = x; enddef; let plus = dbl;\n"
        .. "show plus 5;\n", "error")
検査ケース("ok-save-clears-operator-in-group",
    "let plus = +; begingroup; save plus; plus5 := 7;\n"
        .. "show 1plus5; endgroup;\n", "ok")
検査ケース("ok-save-restores-operator-after-group",
    "let plus = +; begingroup; save plus; plus5 := 7; endgroup;\n"
        .. "numeric n; n := 1 plus 5;\n", "ok")
検査ケース("unknown-implicit-array-plus-numeric",
    "numeric n; n := qq[1] + 5;\n", "unknown")
検査ケース("unknown-implicit-array-negate",
    "numeric n; n := -qq[1];\n", "unknown")

-- 入出力エラーは区別できる
合計 = 合計 + 1
local 入出力結果 = 検査器.check_file("tests/fixtures/does-not-exist.mp")
if 入出力結果.verdict ~= "io-error" then
    失敗数 = 失敗数 + 1
    io.stderr:write("FAIL io-error: expected io-error, got "
        .. 入出力結果.verdict .. "\n")
end

if 失敗数 > 0 then
    io.stderr:write(string.format("%d/%d checks failed\n", 失敗数, 合計))
    os.exit(1)
end
print(string.format("ok: %d MetaPost checker checks passed", 合計))
