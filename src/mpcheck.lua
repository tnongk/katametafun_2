-- MetaPost 静的検査器（通常の .mp 用、最小範囲）
--
-- Lua で通常の MetaPost 原始文を実行前に検査し、次の三つの判定を返す。
--   適格 (ok)      対応範囲内で構文と値型の整合性を確認できた
--   不適格 (error)  構文違反や型の不整合を確定できた
--   不明 (unknown) マクロ展開・外部定義・対応範囲外構文・上限に依存する
--
-- 既定の値型は MetaPost 本来の numeric / pair / path / picture / string /
-- boolean / pen / color / cmykcolor / transform である。精密型
-- （Point/Vector、Length/Angle、ClosedPath）は選択肢 precise のときだけ
-- 有効になる任意拡張（§6）。
-- 内部識別子は日本語（LuaMetaTeX 専用）、内部フィールドはエスペラント
-- x-system 表記、公開面のキーは ASCII とする（§8）。
--
-- 字句境界（文字クラス、UTF-8、ドット付き名、数値 suffix）は旧版
-- ../katametafun の t-katametafun.lua を再利用し、LuaMetaTeX MPLIB の
-- mp_get_next / mp_do_initialize と照合済みの規則に合わせている。
-- 入力バイト列は一切変換せず、検査結果の source にそのまま保持する。

local モジュール = {}

-- ---------------------------------------------------------------------------
-- 診断（不適格・不明を投げる）
-- ---------------------------------------------------------------------------

local function 送出(verdict, 種類, 字句, message)
    error({
        modulo = true,
        verdict = verdict,
        kind = 種類,
        token = 字句,
        message = message,
    }, 0)
end

local function 構文誤り(字句, message)
    送出("error", "syntax error", 字句, message)
end

local function 型誤り(字句, message)
    送出("error", "type error", 字句, message)
end

local function 不明送出(字句, 理由)
    送出("unknown", "unknown", 字句, 理由)
end

-- ---------------------------------------------------------------------------
-- 字句解析器
-- ---------------------------------------------------------------------------

local 字句器 = {}
字句器.__index = 字句器

local function 文字長(原始文, 位置)
    local バイト = 原始文:byte(位置)
    if not バイト or バイト < 0x80 then
        return 1
    elseif バイト < 0xE0 then
        return 2
    elseif バイト < 0xF0 then
        return 3
    end
    return 4
end

local function 文字取得(原始文, 位置)
    if 位置 > #原始文 then
        return ""
    end
    local 長さ = 文字長(原始文, 位置)
    return 原始文:sub(位置, 位置 + 長さ - 1)
end

-- LuaMetaTeX's MPLIB assigns ASCII letters and underscore to mp_letter_class.
-- In utf8_mode it assigns every byte from 127 through 255 to that same class.
-- mp_get_next joins adjacent bytes only while their class stays equal.
local function 文字分類(文字)
    local バイト = 文字:byte()
    if not バイト then
        return nil
    elseif バイト >= 127 or 文字:match("[A-Za-z_]") then
        return "letter"
    elseif 文字:match("[0-9]") then
        return "digit"
    elseif 文字 == "." then
        return "period"
    elseif 文字 == " " or 文字 == "\t" or 文字 == "\r"
            or 文字 == "\n" or 文字 == "\f" then
        return "space"
    elseif 文字 == "%" then
        return "percent"
    elseif 文字 == '"' or 文字 == "'" then
        return "string"
    elseif 文字 == "," then
        return "comma"
    elseif 文字 == ";" then
        return "semicolon"
    elseif 文字 == "(" then
        return "left_parenthesis"
    elseif 文字 == ")" then
        return "right_parenthesis"
    elseif 文字:match("[<=>:|]") then
        return "relation"
    elseif 文字 == "`" then
        return "backtick"
    elseif 文字:match("[+-]") then
        return "additive"
    elseif 文字 == "*" or 文字 == "/" or 文字 == "\\" then
        return "multiplicative"
    elseif 文字:match("[!?]") then
        return "question"
    elseif 文字:match("[#&@$]") then
        return "suffix"
    elseif 文字:match("[~^]") then
        return "caret"
    elseif 文字 == "[" then
        return "left_bracket"
    elseif 文字 == "]" then
        return "right_bracket"
    elseif 文字 == "{" or 文字 == "}" then
        return "brace"
    end
    return "invalid"
end

function 字句器.new(原始文)
    return setmetatable({
        fonto = 原始文,
        longo = #原始文,
        indekso = 1,
        line = 1,
        column = 1,
    }, 字句器)
end

function 字句器:先見(ずれ)
    ずれ = ずれ or 0
    local 位置 = self.indekso + ずれ
    if 位置 > self.longo then
        return ""
    end
    return self.fonto:sub(位置, 位置)
end

function 字句器:先見文字()
    return 文字取得(self.fonto, self.indekso)
end

function 字句器:前進()
    local 文字 = self:先見文字()
    if 文字 == "" then
        return ""
    end
    self.indekso = self.indekso + #文字
    if 文字 == "\n" then
        self.line = self.line + 1
        self.column = 1
    else
        self.column = self.column + 1
    end
    return 文字
end

function 字句器:字句生成(種類, 開始位置, 開始行, 開始列)
    return {
        kind = 種類,
        text = self.fonto:sub(開始位置, self.indekso - 1),
        first = 開始位置,
        last = self.indekso - 1,
        line = 開始行,
        column = 開始列,
    }
end

function 字句器:空白飛ばし()
    while true do
        local 文字 = self:先見()
        if 文字 == " " or 文字 == "\t" or 文字 == "\r"
                or 文字 == "\n" or 文字 == "\f" then
            self:前進()
        elseif 文字 == "%" then
            while self:先見() ~= "" and self:先見() ~= "\n" do
                self:前進()
            end
        else
            return
        end
    end
end

function 字句器:字母走査()
    while 文字分類(self:先見文字()) == "letter" do
        self:前進()
    end
end

-- 数値 suffix とドット付き名前を識別子へ結合する（旧版 0.40/0.42 と同じ）。
-- `.` の直後が数字なら数値リテラル、`..` はパス接続のままである。
function 字句器:接尾走査()
    while true do
        local 数字消費 = false
        while self:先見():match("[0-9]") do
            self:前進()
            数字消費 = true
        end
        local 点後文字 = 文字取得(self.fonto, self.indekso + 1)
        if self:先見() == "." and 文字分類(点後文字) == "letter" then
            self:前進()
            self:字母走査()
        elseif 数字消費
                and 文字分類(self:先見文字()) == "letter" then
            self:字母走査()
        else
            return
        end
    end
end

local 記号表 = {
    [","] = "COMMA",
    [";"] = "SEMICOLON",
    ["("] = "LPAREN",
    [")"] = "RPAREN",
    ["{"] = "LBRACE",
    ["}"] = "RBRACE",
    ["["] = "LBRACKET",
    ["]"] = "RBRACKET",
    ["+"] = "PLUS",
    ["-"] = "MINUS",
    ["*"] = "STAR",
    ["/"] = "SLASH",
    ["&"] = "AMPERSAND",
    ["="] = "EQUALS",
    ["=="] = "EQUALS",
    ["<"] = "LESS",
    ["<="] = "LESS_EQUAL",
    [">"] = "GREATER",
    [">="] = "GREATER_EQUAL",
    ["<>"] = "NOT_EQUAL",
    [":"] = "COLON",
    [":="] = "ASSIGN",
    ["--"] = "PATHJOIN",
    [".."] = "PATHJOIN",
}

function 字句器:次字句()
    self:空白飛ばし()

    local 開始位置 = self.indekso
    local 開始行 = self.line
    local 開始列 = self.column
    local 文字 = self:先見()

    if 文字 == "" then
        return {
            kind = "EOF",
            text = "",
            first = self.indekso,
            last = self.indekso,
            line = self.line,
            column = self.column,
        }
    end

    if 文字分類(self:先見文字()) == "letter" then
        self:前進()
        self:字母走査()
        self:接尾走査()
        return self:字句生成("IDENT", 開始位置, 開始行, 開始列)
    end

    if 文字:match("[0-9]") or (文字 == "." and self:先見(1):match("[0-9]")) then
        if 文字 == "." then
            self:前進()
            while self:先見():match("[0-9]") do
                self:前進()
            end
        else
            while self:先見():match("[0-9]") do
                self:前進()
            end
            if self:先見() == "." and self:先見(1) ~= "." then
                self:前進()
                while self:先見():match("[0-9]") do
                    self:前進()
                end
            end
        end
        -- 単位 suffix (pt, bp, mm, cm, in, deg) は通常の MetaPost の数値
        -- リテラルの一部として消費する。既定では値型は常に numeric だが、
        -- 精密型モードでは token.unit に Length/Angle を記録する（§6）。
        local 単位列 = { "deg", "pt", "bp", "mm", "cm", "in" }
        local 単位型 = nil
        for _, 単位名 in ipairs(単位列) do
            local 単位終端 = self.indekso + #単位名 - 1
            local 後 = 文字取得(self.fonto, 単位終端 + 1)
            if self.fonto:sub(self.indekso, 単位終端) == 単位名
                    and 文字分類(後) ~= "letter" then
                単位型 = 単位名 == "deg" and "Angle" or "Length"
                for _ = 1, #単位名 do
                    self:前進()
                end
                break
            end
        end
        local 数値字句 = self:字句生成("NUMBER",
            開始位置, 開始行, 開始列)
        数値字句.unuo = 単位型
        return 数値字句
    end

    -- mp_get_next discards a lone period before a higher character class.
    -- Attached dotted names are consumed in scan_identifier_suffixes;
    -- this branch still skips a stray period that is not part of a name.
    if 文字 == "." then
        local 次分類 = 文字分類(
            文字取得(self.fonto, self.indekso + 1))
        if 次分類 ~= "digit" and 次分類 ~= "period" then
            self:前進()
            return self:次字句()
        end
    end

    if 文字 == '"' then
        self:前進()
        while true do
            local 次文字 = self:先見文字()
            if 次文字 == "" or 次文字 == "\n" then
                構文誤り(
                    self:字句生成("STRING", 開始位置, 開始行, 開始列),
                    "unterminated string")
            end
            self:前進()
            if 次文字 == '"' then
                if self:先見() == '"' then
                    self:前進()
                else
                    break
                end
            end
        end
        return self:字句生成("STRING", 開始位置, 開始行, 開始列)
    end

    local 分類 = 文字分類(self:先見文字())
    -- MPLIB 対照: 括弧類と波括弧は1文字ずつ、角括弧の同類連続は1字句
    -- （`]]` / `[[` は一つの記号字句として切り出される）。
    local 孤立 = 分類 == "comma" or 分類 == "semicolon"
        or 分類 == "left_parenthesis" or 分類 == "right_parenthesis"
        or 分類 == "brace"
    self:前進()
    if not 孤立 then
        while 文字分類(self:先見文字()) == 分類 do
            self:前進()
        end
    end
    local 字句 = self:字句生成("SYMBOL", 開始位置, 開始行, 開始列)
    字句.kind = 記号表[字句.text] or "SYMBOL"
    return 字句
end

モジュール.Lexer = 字句器

-- ---------------------------------------------------------------------------
-- 構文解析器（最小範囲）
--
-- 式の結果は { ty = <値型>, cat = <構文分類> } で表す。構文分類は
-- "expression"（比較レベル）/ "tertiary"（+-）/ "secondary"（*/）/
-- "primary"（transform 後置・単項）/ "atom" とし、MetaPost の
-- primary / secondary / tertiary / expression の分類に対応する。
-- ---------------------------------------------------------------------------

local 解析器 = {}
解析器.__index = 解析器

local 宣言型表 = {
    numeric = "Numeric",
    pair = "Pair",
    path = "Path",
    picture = "Picture",
    string = "String",
    boolean = "Boolean",
    pen = "Pen",
    color = "Color",
    cmykcolor = "CmykColor",
    transform = "Transform",
}

-- plain MetaPost / MetaFun 基底に定義済みの名前と値型
local 組込値表 = {
    origin = "Pair",
    fullcircle = "Path",
    unitsquare = "Path",
    pencircle = "Pen",
    nullpicture = "Picture",
    identity = "Transform",
    readstring = "String",
    troffmode = "Numeric",
    prologues = "Numeric",
    red = "Color",
    green = "Color",
    blue = "Color",
    cyan = "Color",
    magenta = "Color",
    yellow = "Color",
    black = "Color",
    white = "Color",
    darkred = "Color",
    darkgreen = "Color",
    darkblue = "Color",
}

local 変換演算子表 = {
    scaled = "Numeric",
    xscaled = "Numeric",
    yscaled = "Numeric",
    slanted = "Numeric",
    shifted = "Pair",
    rotated = "Numeric",
    transformed = "Transform",
}

local 未対応文表 = {
    beginfig = true, endfig = true,
    ["end"] = true, stop = true, etex = true,
}

-- 値型の全集合（マクロ本体から型関係を求める際の列挙範囲）
local 全値型 = {
    "Numeric", "Pair", "Path", "Picture", "String",
    "Boolean", "Pen", "Color", "CmykColor", "Transform",
}

-- 制約推論の上限: 引数は6つまで、解集合は1000件まで（§9）。
local 最大推論引数 = 6
local 最大推論試行数 = 1000

local 修飾語表 = {
    withpen = true, withcolor = true, withtransparency = true,
    withopacity = true, dashed = true,
}

-- 精密型モード（§6、既定では無効）の宣言語彙・値型・変換演算。
-- 既定モードでは pair/path のまま検査し、中点計算 `(A + B) / 2` 等が受理される。
-- 精密モードでは Point/Vector、Length/Angle、ClosedPath を区別する。
local 精密宣言型表 = {
    numeric = "Numeric",
    point = "Point",
    vector = "Vector",
    path = "Path",
    closedpath = "ClosedPath",
    picture = "Picture",
    string = "String",
    boolean = "Boolean",
    pen = "Pen",
    color = "Color",
    cmykcolor = "CmykColor",
    transform = "Transform",
    length = "Length",
    angle = "Angle",
    pair = "Point",
}

local 精密組込値表 = {}
for 名前, 型 in pairs(組込値表) do
    精密組込値表[名前] = 型
end
精密組込値表.origin = "Point"
精密組込値表.fullcircle = "ClosedPath"
精密組込値表.unitsquare = "ClosedPath"

local 精密変換演算子表 = {
    scaled = "Numeric",
    xscaled = "Numeric",
    yscaled = "Numeric",
    slanted = "Numeric",
    shifted = "Vector",
    rotated = "Angle",
    transformed = "Transform",
}

local 精密値型 = {
    "Numeric", "Length", "Angle", "Point", "Vector", "Path", "ClosedPath",
    "Picture", "String", "Boolean", "Pen", "Color", "CmykColor", "Transform",
}

-- 組み込み関数（plain MetaPost 基底）のシグネチャ。MPLIB 対照で
-- 受理される呼出し形に合わせた最小範囲である。
local 組込関数表 = {
    length = {
        { parametroj = { "Path" }, rezulto = "Numeric" },
        { parametroj = { "Numeric" }, rezulto = "Numeric" },
        { parametroj = { "String" }, rezulto = "Numeric" },
    },
    arclength = { { parametroj = { "Path" }, rezulto = "Numeric" } },
    unitvector = { { parametroj = { "Pair" }, rezulto = "Pair" } },
    makepen = { { parametroj = { "Path" }, rezulto = "Pen" } },
    angle = { { parametroj = { "Pair" }, rezulto = "Numeric" } },
    bbox = { { parametroj = { "Path" }, rezulto = "Path" } },
    boundingbox = { { parametroj = { "Path" }, rezulto = "Path" } },
    ASCII = { { parametroj = { "String" }, rezulto = "Numeric" } },
    colormodel = {
        { parametroj = { "Color" }, rezulto = "Numeric" },
        { parametroj = { "CmykColor" }, rezulto = "Numeric" },
    },
    greypart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    redpart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    greenpart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    bluepart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    chr = { { parametroj = { "Numeric" }, rezulto = "String" } },
    cyanpart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    magentapart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    yellowpart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    blackpart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    cyanpart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    magentapart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    yellowpart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
    blackpart = { { parametroj = { "CmykColor" }, rezulto = "Numeric" } },
}

local 精密組込関数表 = {
    length = {
        { parametroj = { "ClosedPath" }, rezulto = "Numeric" },
        { parametroj = { "Path" }, rezulto = "Numeric" },
        { parametroj = { "Vector" }, rezulto = "Numeric" },
        { parametroj = { "Numeric" }, rezulto = "Numeric" },
        { parametroj = { "String" }, rezulto = "Numeric" },
    },
    arclength = {
        { parametroj = { "ClosedPath" }, rezulto = "Length" },
        { parametroj = { "Path" }, rezulto = "Length" },
    },
    unitvector = { { parametroj = { "Vector" }, rezulto = "Vector" } },
    makepen = {
        { parametroj = { "ClosedPath" }, rezulto = "Pen" },
        { parametroj = { "Path" }, rezulto = "Pen" },
    },
    angle = { { parametroj = { "Vector" }, rezulto = "Angle" } },
    bbox = {
        { parametroj = { "ClosedPath" }, rezulto = "ClosedPath" },
        { parametroj = { "Path" }, rezulto = "ClosedPath" },
        { parametroj = { "Picture" }, rezulto = "ClosedPath" },
    },
    boundingbox = {
        { parametroj = { "ClosedPath" }, rezulto = "ClosedPath" },
        { parametroj = { "Path" }, rezulto = "ClosedPath" },
        { parametroj = { "Picture" }, rezulto = "ClosedPath" },
    },
    ASCII = { { parametroj = { "String" }, rezulto = "Numeric" } },
    colormodel = {
        { parametroj = { "Color" }, rezulto = "Numeric" },
        { parametroj = { "CmykColor" }, rezulto = "Numeric" },
    },
    greypart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    redpart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    greenpart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    bluepart = { { parametroj = { "Color" }, rezulto = "Numeric" } },
    chr = { { parametroj = { "Numeric" }, rezulto = "String" } },
}

function 解析器.new(原始文, 精密, 選択肢)
    -- 本体を複数回再解析できるよう、字句列を先に全部読む。
    local 字句器実例 = 字句器.new(原始文)
    local 字句列 = {}
    while true do
        local 字句 = 字句器実例:次字句()
        字句列[#字句列 + 1] = 字句
        if 字句.kind == "EOF" then
            break
        end
    end
    local 実例 = setmetatable({
        jxetonoj = 字句列,
        pozicio = 1,
        medio = {},
        makroj = {},
        en_korpo = false,
        sen_and = false,
        sen_def_profundo = 0,
        ciklo_profundo = 0,
        dinamika_profundo = 0,
        precise = 精密 or false,
        deklar_tipoj = 精密 and 精密宣言型表 or 宣言型表,
        enkonstruitaj_valoroj = 精密 and 精密組込値表 or 組込値表,
        transformaj_operatoroj = 精密 and 精密変換演算子表
            or 変換演算子表,
        valor_tipoj = 精密 and 精密値型 or 全値型,
        enkonstruitaj_funkcioj = 精密 and 精密組込関数表
            or 組込関数表,
        制約 = {},
        動的本体中 = false,
        本体exitif要否 = false,
        型テスト中 = 0,
        方程式文脈 = false,
        範囲展開深さ = 0,
        範囲展開総数 = 0,
        開き束縛 = { ["("] = ")" },
        閉じ束縛 = { [")"] = "(" },
        別名束縛 = {},
        演算子束縛 = {},
        束縛世代 = 0,
        束縛変更記録 = {},
        読み飛ばし記号 = { ["\\"] = true },
        群枠組み = {},
        基底ディレクトリ = 選択肢 and 選択肢.base_dir or nil,
        追従入力 = 選択肢 and 選択肢.follow_input or false,
        入力訪問済み = {},
        入力数 = 0,
        forsuffixes本体中 = 0,
        文字列値 = {},
        scantokens深さ = 0,
    }, 解析器)
    local function 簡易字句(種類, 文字)
        return { kind = 種類, text = 文字, line = 0, column = 0,
            first = 0, last = 0 }
    end
    実例.makroj.upto = {
        kind = "keyword-fragment",
        parametroj = {},
        formo = "none",
        solvoj = { { parametroj = {}, rezulto = "Fragment" } },
        korpaj_jxetonoj = {
            簡易字句("IDENT", "step"), 簡易字句("NUMBER", "1"),
            簡易字句("IDENT", "until"),
        },
    }
    実例.makroj.downto = {
        kind = "keyword-fragment",
        parametroj = {},
        formo = "none",
        solvoj = { { parametroj = {}, rezulto = "Fragment" } },
        korpaj_jxetonoj = {
            簡易字句("IDENT", "step"), 簡易字句("MINUS", "-"),
            簡易字句("NUMBER", "1"), 簡易字句("IDENT", "until"),
        },
    }
    return 実例
end

function 解析器:現在字句()
    return self.jxetonoj[self.pozicio] or self.jxetonoj[#self.jxetonoj]
end

function 解析器:次の次()
    return self.jxetonoj[self.pozicio + 1] or self.jxetonoj[#self.jxetonoj]
end

function 解析器:前進()
    local 字句 = self:現在字句()
    if self.pozicio < #self.jxetonoj then
        self.pozicio = self.pozicio + 1
    end
    return 字句
end

function 解析器:期待(種類, message)
    if self:現在字句().kind ~= 種類 then
        構文誤り(self:現在字句(),
            message or ("expected " .. 種類 .. ", got "
                .. string.format("%q", self:現在字句().text)))
    end
    return self:前進()
end

-- 対応範囲外の記号字句は、健全な原始文を拒否しないよう「不明」とする。
function 解析器:範囲外拒否(字句, 対象名)
    if 字句.kind == "SYMBOL" then
        不明送出(字句, "unsupported token " .. string.format("%q", 字句.text)
            .. " in " .. 対象名)
    end
    構文誤り(字句, "unexpected " .. string.format("%q", 字句.text)
        .. " in " .. 対象名)
end

local function 式値(型, 分類, 値)
    return { tipo = 型, kategorio = 分類, valoro = 値 }
end

-- 文字列リテラル字句から静的な文字列値を取り出す（"" は " の転義）。
local function 文字列字句値(字句)
    local 文 = 字句.text
    if 文:sub(1, 1) == '"' then
        文 = 文:sub(2)
    end
    if 文:sub(-1) == '"' then
        文 = 文:sub(1, -2)
    end
    return (文:gsub('""', '"'))
end

-- 静的に確定した文字列を字句列にする。診断位置は基準字句に合わせる。
local function 字句列を生成(文字列, 基準字句)
    local 器 = 字句器.new(文字列)
    local 列 = {}
    while true do
        local 字句 = 器:次字句()
        if 字句.kind == "EOF" then
            break
        end
        字句.file = 基準字句.file
        字句.line = 基準字句.line
        字句.column = 基準字句.column
        列[#列 + 1] = 字句
    end
    return 列
end

-- 代入可能性。等しい型に加え、MPLIB が受理する Pair -> Path の変換を認める
-- （単独の pair は1点の path として扱われる）。精密モードでは
-- ClosedPath -> Path の部分型関係も認める。
local function 代入可能(源型, 対象型, 精密)
    if 源型 == "UnknownElem" or 対象型 == "UnknownElem" then
        return true
    end
    if 源型 == 対象型 then
        return true
    end
    if 源型 == "Pair" and 対象型 == "Path" then
        return true
    end
    if 精密 and 源型 == "ClosedPath" and 対象型 == "Path" then
        return true
    end
    return false
end

-- シンボリック型（制約推論中の引数変数とその派生）は表で表す。
local function 型はシンボル(型)
    return type(型) == "table"
end

-- 二項演算の結果型を返す。確定できない組合せは nil。
-- 既知の型同士で定義されない組合せは呼び出し側で型エラーにする
-- （MPLIB 対照で確認した範囲に限る）。
local function 二項結果(演算子, 左型, 右型, 精密)
    if 左型 == "UnknownElem" or 右型 == "UnknownElem" then
        if 左型 == "UnknownElem" and 右型 == "UnknownElem" then
            return "UnknownElem"
        end
        return 左型 == "UnknownElem" and 右型 or 左型
    end
    if 精密 then
        local 鍵 = 左型 .. " " .. 演算子 .. " " .. 右型
        local 精密結果表 = {
            ["Numeric + Numeric"] = "Numeric",
            ["Length + Length"] = "Length",
            ["Angle + Angle"] = "Angle",
            ["Point + Vector"] = "Point",
            ["Vector + Point"] = "Point",
            ["Vector + Vector"] = "Vector",
            ["Numeric - Numeric"] = "Numeric",
            ["Length - Length"] = "Length",
            ["Angle - Angle"] = "Angle",
            ["Point - Point"] = "Vector",
            ["Point - Vector"] = "Point",
            ["Vector - Vector"] = "Vector",
            ["Numeric * Numeric"] = "Numeric",
            ["Numeric * Length"] = "Length",
            ["Length * Numeric"] = "Length",
            ["Numeric * Angle"] = "Angle",
            ["Angle * Numeric"] = "Angle",
            ["Numeric / Numeric"] = "Numeric",
            ["Length / Numeric"] = "Length",
            ["Length / Length"] = "Numeric",
            ["Angle / Numeric"] = "Angle",
            ["Angle / Angle"] = "Numeric",
            ["Vector / Numeric"] = "Vector",
            ["String & String"] = "String",
        }
        return 精密結果表[鍵]
    end
    if 演算子 == "+" or 演算子 == "-" then
        if 左型 == "Numeric" and 右型 == "Numeric" then
            return "Numeric"
        end
        if 左型 == "Pair" and 右型 == "Pair" then
            return "Pair"
        end
    elseif 演算子 == "*" then
        if 左型 == "Numeric" and 右型 == "Numeric" then
            return "Numeric"
        end
        if (左型 == "Pair" and 右型 == "Numeric")
                or (左型 == "Numeric" and 右型 == "Pair") then
            return "Pair"
        end
    elseif 演算子 == "/" then
        if 左型 == "Numeric" and 右型 == "Numeric" then
            return "Numeric"
        end
        if 左型 == "Pair" and 右型 == "Numeric" then
            return "Pair"
        end
    elseif 演算子 == "&" then
        if 左型 == "String" and 右型 == "String" then
            return "String"
        end
    end
    return nil
end

-- 構文断片は Fragment{from, to} として表す（§4）。前の断片の終了状態と
-- 次の断片の開始状態が一致する場合にだけ合成できる。
local function 断片生成(from, to)
    return { de = from, al = to }
end

local function 断片合成(状態, 断片, 字句, 対象名)
    if 断片.de ~= 状態 then
        型誤り(字句, 対象名 .. " expects state " .. 断片.de
            .. ", but the current state is " .. 状態)
    end
    return 断片.al
end

function 解析器:全体解析()
    while self:現在字句().kind ~= "EOF" do
        self:文解析()
    end
end

function 解析器:終端まで飛ばす(終端語)
    while self:現在字句().kind ~= "EOF"
            and self:現在字句().text ~= 終端語 do
        self:前進()
    end
    if self:現在字句().text == 終端語 then
        self:前進()
        return true
    end
    return false
end

function 解析器:文解析()
    local 字句 = self:現在字句()
    while self.読み飛ばし記号[字句.text]
            or (字句.text == "expandafter" and not self.makroj["expandafter"]
                and not self.medio["expandafter"]) do
        self:前進()
        字句 = self:現在字句()
    end
    if self:記号断片を展開() then
        字句 = self:現在字句()
    end

    if 字句.kind == "SEMICOLON" then
        self:前進()
        return
    end

    if 字句.kind == "NUMBER" or 字句.kind == "STRING"
            or 字句.kind == "LPAREN" or 字句.kind == "MINUS" then
        local 保存文脈2 = self.方程式文脈
        self.方程式文脈 = true
        self:式解析()
        self.方程式文脈 = 保存文脈2
        self:文終端期待()
        return
    end

    if 字句.kind == "SYMBOL" then
        self:範囲外拒否(字句, "statement")
    end

    if 字句.kind ~= "IDENT" then
        構文誤り(字句, "unexpected "
            .. string.format("%q", 字句.text) .. " at statement start")
    end

    local 語 = 字句.text

    -- 宣言: numeric/pair/... の直後に識別子が続く場合だけ
    if self.deklar_tipoj[語] and self:次の次().kind == "IDENT" then
        self:宣言解析()
        return
    end

    if 語 == "draw" or 語 == "fill" or 語 == "drawarrow" then
        self:描画解析(語)
        return
    end

    if 語 == "def" or 語 == "vardef" then
        if self.en_korpo and not self.動的本体中 then
            不明送出(字句, "nested " .. 語
                .. " inside a macro body is outside the checked subset")
        end
        self:定義解析(語 == "vardef")
        return
    end

    if 語 == "if" then
        self:文if解析()
        return
    end
    if 語 == "for" then
        self:文for解析()
        return
    end
    if 語 == "forever" then
        self:forever解析()
        return
    end
    if 語 == "forsuffixes" then
        self:forsuffixes解析()
        return
    end
    if 語 == "exitif" or 語 == "exitunless" then
        self:離脱解析(語)
        return
    end
    if 語 == "begingroup" then
        self:群解析()
        return
    end
    if 語 == "interim" then
        self:前進()
        self:文解析()
        return
    end

    if 語 == "newinternal" then
        self:前進()
        while self:現在字句().kind == "IDENT" do
            local 名前字句 = self:前進()
            if self.makroj[名前字句.text] then
                型誤り(名前字句, 名前字句.text
                    .. " is already defined as a macro")
            end
            local 既存 = self.medio[名前字句.text]
            if 既存 and 型はシンボル(既存) then
                self:制約追加({ sym = "assign", src = "Numeric", dst = 既存 })
            end
            self.medio[名前字句.text] = "Numeric"
            if self:現在字句().kind == "COMMA" then
                self:前進()
            else
                break
            end
        end
        self:文終端期待()
        return
    end

    if 語 == "save" then
        self:save解析()
        return
    end

    if 語 == "primarydef" or 語 == "secondarydef"
            or 語 == "tertiarydef" then
        if self.en_korpo and not self.動的本体中 then
            不明送出(字句, 語
                .. " inside a macro body is outside the checked subset")
        end
        self:演算子定義解析(語)
        return
    end

    if 未対応文表[語] then
        不明送出(字句, "unsupported statement: " .. 語
            .. " (outside the minimal checked subset)")
    end

    -- 代入: identifier :=
    if self:次の次().kind == "ASSIGN" then
        self:代入解析()
        return
    end

    -- 組み込み文: message / show / errmessage（引数の型は MPLIB が変換するため不問）
    if (語 == "message" or 語 == "show" or 語 == "errmessage")
            and not self.makroj[語] then
        self:前進()
        self:式解析()
        self:文終端期待()
        return
    end

    if 語 == "dump" and not self.makroj[語] then
        self:前進()
        self:文終端期待()
        return
    end

    if 語 == "pickup" and not self.makroj[語] then
        local 字句 = self:前進()
        local 対象 = self:式解析()
        if 型はシンボル(対象.tipo) then
            self:制約追加({ sym = "require", ty = 対象.tipo,
                allowed = { "Pen" } })
        elseif 対象.tipo ~= "Pen" then
            型誤り(字句, "pickup requires Pen, got " .. 対象.tipo)
        end
        self:文終端期待()
        return
    end

    if 語 == "end" or 語 == "outer" then
        self:前進()
        while self:現在字句().kind ~= "SEMICOLON"
                and self:現在字句().kind ~= "EOF" do
            self:前進()
        end
        self:文終端期待()
        return
    end

    if 語 == "shipout" and not self.makroj[語] then
        self:前進()
        local 対象 = self:式解析()
        if 型はシンボル(対象.tipo) then
            self:制約追加({ sym = "require", ty = 対象.tipo,
                allowed = { "Picture" } })
        elseif 対象.tipo ~= "Picture" then
            型誤り(字句, "shipout requires Picture, got " .. 対象.tipo)
        end
        self:文終端期待()
        return
    end

    if (語 == "btex" or 語 == "verbatimtex") and not self.makroj[語] then
        local 字句 = self:前進()
        if not self:終端まで飛ばす("etex") then
            構文誤り(字句, "expected etex to close " .. 語)
        end
        self:任意文終端()
        return
    end

    if 語 == "input" and not self.makroj[語] then
        self:入力解析()
        return
    end

    if 語 == "addto" and not self.makroj[語] then
        local 字句 = self:前進()
        local 対象字句 = self:現在字句()
        if 対象字句.kind ~= "IDENT" then
            構文誤り(対象字句, "expected a picture variable after addto")
        end
        self:前進()
        local 対象型 = self.medio[対象字句.text]
        if 対象型 == nil then
            不明送出(対象字句, "undeclared identifier " .. 対象字句.text)
        elseif 型はシンボル(対象型) then
            self:制約追加({ sym = "require", ty = 対象型,
                allowed = { "Picture" } })
        elseif 対象型 ~= "Picture" then
            型誤り(対象字句, "addto requires a Picture variable, got "
                .. 対象型)
        end
        if self:現在字句().text == "doublepath"
                or self:現在字句().text == "also"
                or self:現在字句().text == "contour" then
            self:前進()
        end
        local 内容 = self:式解析()
        if 型はシンボル(内容.tipo) then
            self:制約追加({ sym = "require", ty = 内容.tipo,
                allowed = { "Path", "ClosedPath", "Picture" } })
        elseif 内容.tipo ~= "Path" and 内容.tipo ~= "ClosedPath"
                and 内容.tipo ~= "Picture" then
            型誤り(字句, "addto requires a path or picture, got " .. 内容.tipo)
        end
        while self:現在字句().kind == "IDENT" do
            local 修飾語 = self:現在字句().text
            local 方式 = self.makroj[修飾語]
            if 方式 and 方式.kind == "fragment"
                    and 方式.fragmento == "draw-modifier" then
                local 断片字句 = self:前進()
                local 引数型列 = self:呼出し引数解析(修飾語, 断片字句, 方式)
                self:呼出し照合(修飾語, 断片字句, 引数型列)
            elseif 修飾語表[修飾語] then
                self:修飾解析()
            else
                break
            end
        end
        self:文終端期待()
        return
    end

    if 語 == "delimiters" then
        self:区切り解析()
        return
    end

    if 語 == "let" then
        self:Let解析()
        return
    end

    -- 既知マクロの呼出し（文位置）
    local 検索方式, 検索接尾 = self:方式を検索(語)
    if 検索方式 then
        local 方式 = 検索方式
        if 方式.kind == "fragment" and 方式.fragmento == "draw-prefix" then
            local 字句 = self:前進()
            if 方式.havas_dinamikan then
                local 型列, 字句引数, 接尾引数 = self:呼出し引数解析(
                    語, 字句, 方式)
                self:動的呼出し(語, 字句, 方式, 型列, 字句引数, 接尾引数,
                    検索接尾)
                self:文終端期待()
                return
            end
            local 引数型列 = self:呼出し引数解析(語, 字句, 方式)
            self:呼出し照合(語, 字句, 引数型列)
            local 状態 = 断片合成("stmt", 方式, 字句, 語)
            -- 解ごとに固定対象の型が異なる場合は、型検証済みの印として Path を渡す
            local 固定対象 = 方式.fiksa_celtipo
                or (方式.havas_fiksitan_celon and "Path" or nil)
            self:描画続き解析(方式.desegna_komando, 字句, 状態, 固定対象)
            return
        end
        self:文呼出し解析()
        return
    end

    -- 配列要素への代入（未宣言名への添字代入は配列を暗黙に宣言する）
    local 配列型 = self.medio[語]
    local 暗黙配列 = 配列型 == nil and not self.makroj[語]
    if (type(配列型) == "string" and 配列型:match("^Array%d+:")
            or 暗黙配列)
            and (self:次の次().kind == "LBRACKET"
                or (type(配列型) == "string"
                    and 配列型:match("^Array%d+:")
                    and self:次の次().kind == "NUMBER")) then
        local 名前字句 = self:前進()
        local 要素型, 次数
        if self:現在字句().kind == "NUMBER" then
            要素型 = 配列型:match("^Array%d+:(.*)$")
            次数 = tonumber(配列型:match("^Array(%d+):"))
            self:前進()
            if 次数 ~= 1 then
                型誤り(名前字句, 語 .. " expects " .. 次数
                    .. " subscript(s), got 1")
            end
        else
            要素型, 次数 = self:添字を読む(名前字句, 配列型)
        end
        if self:現在字句().kind ~= "ASSIGN"
                and self:現在字句().kind ~= "EQUALS" then
            構文誤り(self:現在字句(), "expected ':=' after array subscript")
        end
        self:前進()
        local 値 = self:式解析()
        if 型はシンボル(値.tipo) then
            self:制約追加({ sym = "assign", src = 値.tipo, dst = 要素型 })
        elseif not 代入可能(値.tipo, 要素型 or "UnknownElem", self.precise) then
            型誤り(名前字句, "cannot assign " .. 値.tipo .. " to "
                .. 語 .. " element (" .. (要素型 or "UnknownElem") .. ")")
        end
        if 暗黙配列 then
            local 要素登録型 = type(値.tipo) == "string" and 値.tipo
                or "UnknownElem"
            self.medio[語] = "Array" .. 次数 .. ":" .. 要素登録型
        elseif 要素型 == "UnknownElem" and type(値.tipo) == "string" then
            self.medio[語] = "Array" .. 次数 .. ":" .. 値.tipo
        end
        self:文終端期待()
        return
    end

    -- それ以外は式文（方程式を含む）。マクロ呼出し等は式解析で不明になる。
    -- 未宣言識別子で始まる方程式は、その識別子を右辺の型で宣言する。
    local 暗黙名 = nil
    if not self.medio[語] and not self.makroj[語]
            and not self.enkonstruitaj_valoroj[語]
            and self:次の次().kind == "EQUALS" then
        暗黙名 = 語
        self:前進()
        self:前進()
    end
    local 保存文脈 = self.方程式文脈
    self.方程式文脈 = true
    local 式結果 = self:式解析()
    self.方程式文脈 = 保存文脈
    if 暗黙名 then
        self.medio[暗黙名] = 式結果.tipo
    end
    self:文終端期待()
end

function 解析器:文終端期待()
    if self:現在字句().kind == "SEMICOLON" then
        self:前進()
    elseif self:現在字句().kind == "EOF" then
        -- 最終文のセミコロン省略は MPLIB でも受理される場合があるため認める
    elseif self.en_korpo and self:現在字句().text == "enddef" then
        -- マクロ本体の末尾では `;` なしでも文を閉じる
    elseif self:現在字句().text == "elseif" or self:現在字句().text == "else"
            or self:現在字句().text == "fi"
            or self:現在字句().text == "endfor"
            or self:現在字句().text == "endgroup" then
        -- 分岐・反復・群の終端キーワードも文を閉じる
    elseif self:現在字句().kind == "IDENT" and self.makroj[self:現在字句().text]
            and self.makroj[self:現在字句().text].kind == "fragment"
            and self.makroj[self:現在字句().text].fragmento == "statement-end" then
        local 字句 = self:現在字句()
        local 方式 = self.makroj[字句.text]
        断片合成("stmt-unfinished", 方式, 字句, 字句.text)
        self:前進()
        local 引数型列 = self:呼出し引数解析(字句.text, 字句, 方式)
        self:呼出し照合(字句.text, 字句, 引数型列)
    else
        構文誤り(self:現在字句(), "expected ';', got "
            .. string.format("%q", self:現在字句().text))
    end
end

-- endfor / fi の直後はセミコロンが省略できる（plain.mp の実例で MPLIB 対照済み）。
function 解析器:任意文終端()
    if self:現在字句().kind == "SEMICOLON" then
        self:前進()
    end
end

function 解析器:宣言解析()
    local 型字句 = self:前進()
    local 型 = self.deklar_tipoj[型字句.text]
    while true do
        local 名前字句 = self:現在字句()
        if 名前字句.kind ~= "IDENT" then
            構文誤り(名前字句, "expected identifier in declaration, got "
                .. string.format("%q", 名前字句.text))
        end
        self:前進()
        -- MPLIB は数値 suffix を含む宣言名を拒否する（ドット付き名は受理）。
        if 名前字句.text:match("[0-9]") then
            型誤り(名前字句, "declared variable name " .. 名前字句.text
                .. " contains a numeric suffix, which MPLIB declarations reject")
        end
        local 次数 = 0
        while self:現在字句().kind == "LBRACKET" do
            self:前進()
            if self:現在字句().kind ~= "RBRACKET" then
                構文誤り(self:現在字句(), "expected ']' in array declaration of "
                    .. 名前字句.text)
            end
            self:前進()
            次数 = 次数 + 1
            if 次数 > 2 then
                不明送出(名前字句, "array declaration of " .. 名前字句.text
                    .. " has more than two dimensions")
            end
        end
        local 登録型 = 次数 > 0 and ("Array" .. 次数 .. ":" .. 型) or 型
        local 既存方式 = self.makroj[名前字句.text]
        if 既存方式 and 既存方式.kind == "infix-operator" then
            -- 宣言は中置演算子の束縛を上書きする（MPLIB 対照済み）
            self.makroj[名前字句.text] = nil
            self:束縛変更を記録(名前字句.text)
        elseif 既存方式 then
            型誤り(名前字句, 名前字句.text
                .. " is already defined as a macro, cannot redeclare as " .. 型)
        end
        if self.演算子束縛[名前字句.text] then
            self.演算子束縛[名前字句.text] = nil
            self:束縛変更を記録(名前字句.text)
        end
        local 既存 = self.medio[名前字句.text]
        if 既存 and 型はシンボル(既存) then
            self:制約追加({ sym = "assign", src = 登録型, dst = 既存 })
        end
        -- MPLIB では異なる型での再宣言も受理される（型を置き換える）
        self.medio[名前字句.text] = 登録型
        self.文字列値[名前字句.text] = nil
        if self:現在字句().kind == "COMMA" then
            self:前進()
        else
            break
        end
    end
    self:文終端期待()
end

function 解析器:代入解析()
    if self:束縛接頭辞情報(self:現在字句()) then
        型誤り(self:現在字句(), "assignment target begins with "
            .. "an operator-bound name")
    end
    local 名前列 = {}
    while true do
        local 名前字句 = self:前進() -- identifier
        if self:現在字句().kind ~= "ASSIGN" then
            構文誤り(self:現在字句(), "expected ':=' in assignment")
        end
        self:前進() -- :=
        名前列[#名前列 + 1] = 名前字句
        if not (self:現在字句().kind == "IDENT"
                and self:次の次().kind == "ASSIGN") then
            break
        end
    end
    local 値 = self:式解析()
    self:文終端期待()
    for _, 名前字句 in ipairs(名前列) do
        if self.makroj[名前字句.text] then
            型誤り(名前字句, "cannot assign to macro " .. 名前字句.text)
        end
        if 値.tipo == "Cycle" then
            型誤り(名前字句, "cycle cannot be assigned to " .. 名前字句.text)
        end
        local 既存 = self.medio[名前字句.text]
        if 既存 then
            if 型はシンボル(値.tipo) or 型はシンボル(既存) then
                self:制約追加({ sym = "assign", src = 値.tipo, dst = 既存 })
            elseif not 代入可能(値.tipo, 既存, self.precise) then
                型誤り(名前字句, "cannot assign " .. 値.tipo .. " to "
                    .. 名前字句.text .. " (" .. 既存 .. ")")
            end
        else
            -- MPLIB は未宣言変数への代入で変数を作成する。その型を登録する。
            self.medio[名前字句.text] = 値.tipo
        end
        if 値.tipo == "String" and 値.valoro ~= nil then
            self.文字列値[名前字句.text] = 値.valoro
        else
            self.文字列値[名前字句.text] = nil
        end
    end
end

local function 表複製(原始文)
    local 結果 = {}
    for 鍵, 値 in pairs(原始文) do
        結果[鍵] = 値
    end
    return 結果
end

local function 署名文字列(引数型列, 結果型)
    local 表示列 = {}
    for i, 型 in ipairs(引数型列) do
        表示列[i] = 型 or "?"
    end
    return "(" .. table.concat(表示列, ", ") .. ") -> " .. 結果型
end

-- 登録済みマクロの呼出しを、推論済みの型関係と照合する。
-- arg_tys は実引数の値型の列。結果型（文マクロは "Void"）を返す。
function 解析器:呼出し照合(名前, 字句, 引数型列, 字句引数, 接尾引数, 接尾辞)
    local 方式 = self.makroj[名前]
    if #引数型列 ~= #方式.parametroj then
        型誤り(字句, 名前 .. " expects " .. #方式.parametroj
            .. " argument(s), got " .. #引数型列)
    end
    if 方式.要ループ and not 方式.havas_dinamikan
            and self.ciklo_profundo == 0 then
        if self.en_korpo and not self.動的本体中 then
            self.本体exitif要否 = true
        else
            型誤り(字句, 名前 .. " requires a loop context "
                .. "(its body contains exitif outside a loop)")
        end
    end
    if 方式.havas_dinamikan then
        return self:動的呼出し(名前, 字句, 方式, 引数型列,
            字句引数 or self.最後字句引数 or {},
            接尾引数 or self.最後接尾引数 or {}, 接尾辞)
    end
    -- 定義後に依存する記号の束縛が変わった場合は本体を読み直す（§3）
    if 方式.生成 ~= nil and 方式.生成 ~= self.束縛世代
            and 方式.korpaj_jxetonoj then
        local 要再検査 = false
        for _, 変更 in ipairs(self.束縛変更記録) do
            if 変更.世代 > 方式.生成
                    and 方式.依存名 and 方式.依存名[変更.名前] then
                要再検査 = true
                break
            end
        end
        if 要再検査 then
            return self:動的呼出し(名前, 字句, 方式, 引数型列,
                字句引数 or self.最後字句引数 or {},
                接尾引数 or self.最後接尾引数 or {}, 接尾辞)
        end
    end
    local 有シンボル = false
    for i, 引数型 in ipairs(引数型列) do
        if 型はシンボル(引数型) then
            有シンボル = true
            self:制約追加({ sym = "callarg", scheme = 方式, index = i, node = 引数型 })
        end
    end
    if 有シンボル then
        return { sym = "callresult", scheme = 方式, args = 引数型列 }
    end
    local 一致列 = {}
    for _, 解 in ipairs(方式.solvoj) do
        local 成功 = true
        for i = 1, #引数型列 do
            if 解.parametroj[i] ~= nil
                    and not 代入可能(引数型列[i], 解.parametroj[i], self.precise) then
                成功 = false
                break
            end
        end
        if 成功 then
            一致列[#一致列 + 1] = 解
        end
    end
    if #一致列 == 0 then
        local 既見 = {}
        local 署名列 = {}
        for _, 解 in ipairs(方式.solvoj) do
            local 文字列値 = 署名文字列(解.parametroj, 解.rezulto)
            if not 既見[文字列値] then
                既見[文字列値] = true
                署名列[#署名列 + 1] = 文字列値
            end
        end
        if #署名列 > 6 then
            local 切捨て = {}
            for i = 1, 6 do
                切捨て[i] = 署名列[i]
            end
            切捨て[#切捨て + 1] = "..."
            署名列 = 切捨て
        end
        型誤り(字句, 名前 .. "(" .. table.concat(引数型列, ", ")
            .. ") matches no inferred signature of " .. 名前
            .. ": " .. table.concat(署名列, "; "))
    end
    if 方式.korpaj_deklaroj then
        for 名前, 型値 in pairs(方式.korpaj_deklaroj) do
            if self.medio[名前] == nil then
                self.medio[名前] = 型値
            end
        end
    end
    local 結果型 = 一致列[1].rezulto
    for _, 解 in ipairs(一致列) do
        if 解.rezulto ~= 結果型 then
            不明送出(字句, "result type of " .. 名前
                .. " cannot be determined from the given argument types")
        end
    end
    return 結果型
end

function 解析器:引数解析()
    self:期待("LPAREN", "expected '(' before macro arguments")
    local 引数型列 = {}
    if self:現在字句().kind ~= "RPAREN" then
        while true do
            local 引数式 = self:式解析()
            引数型列[#引数型列 + 1] = 引数式.tipo
            if self:現在字句().kind == "COMMA" then
                self:前進()
            else
                break
            end
        end
    end
    self:期待("RPAREN", "expected ')' after macro arguments")
    return 引数型列
end

-- 分岐の型環境を合流させる。分岐前にあった名前は残し、新規の名前は
-- 全分岐で同じ型のときにだけ合流後の環境へ入れる。
local function 分岐合流(前環境, 分岐環境列)
    local 合流環境 = 表複製(前環境)
    local 名前列 = {}
    for _, 環境 in ipairs(分岐環境列) do
        for 名前 in pairs(環境) do
            if not 前環境[名前] then
                名前列[名前] = true
            end
        end
    end
    for 名前 in pairs(名前列) do
        local 型 = 分岐環境列[1][名前]
        local 全同一 = 型 ~= nil
        if 全同一 then
            for i = 2, #分岐環境列 do
                if 分岐環境列[i][名前] ~= 型 then
                    全同一 = false
                    break
                end
            end
        end
        if 全同一 then
            合流環境[名前] = 型
        end
    end
    return 合流環境
end

function 解析器:条件解析(文脈字句, 対象名)
    local 条件 = self:式解析()
    if 型はシンボル(条件.tipo) then
        self:制約追加({ sym = "notop", ty = 条件.tipo })
        return 条件
    end
    if 条件.tipo ~= "Boolean" then
        型誤り(文脈字句, 対象名 .. " requires Boolean condition, got "
            .. 条件.tipo)
    end
    return 条件
end

-- 条件の真偽を静的に評価できる場合は true/false、できなければ nil。
function 解析器:条件真偽(型値)
    if type(型値) ~= "table" then
        return nil
    end
    if 型値.sym == "typetest" then
        if type(型値.ty) ~= "string" then
            return nil
        end
        if 型値.test == "__unknown__" then
            return 型値.ty == "UnknownElem"
        end
        if 型値.test == "__known__" then
            return 型値.ty ~= "UnknownElem"
        end
        return 型値.ty == 型値.test
    elseif 型値.sym == "notop" then
        local 内部 = self:条件真偽(型値.ty)
        if 内部 == nil then
            return nil
        end
        return not 内部
    elseif 型値.sym == "boolop" then
        local 左 = self:条件真偽(型値.l)
        local 右 = self:条件真偽(型値.r)
        if 左 ~= nil and 右 ~= nil then
            -- boolop 節には演算子の区別がないため、両方真のときだけ確定する
            if 左 and 右 then
                return true
            end
        end
        return nil
    end
    return nil
end

-- 条件式の真偽。静的値が分かればそれを、型だけなら型テストの確定を使う。
function 解析器:条件真偽値(条件)
    if type(条件.valoro) == "boolean" then
        return 条件.valoro
    end
    return self:条件真偽(条件.tipo)
end

-- 枝解析の失敗時に、終端語まで字句を読み飛ばす（枝刈り用）。
function 解析器:枝を読み飛ばす(開始位置)
    local 括弧深 = 0
    local 枝深 = 0
    for i = 開始位置, #self.jxetonoj do
        local 対象 = self.jxetonoj[i]
        if 対象.kind == "LPAREN" or 対象.kind == "LBRACKET"
                or 対象.kind == "LBRACE" then
            括弧深 = 括弧深 + 1
        elseif 対象.kind == "RPAREN" or 対象.kind == "RBRACKET"
                or 対象.kind == "RBRACE" then
            括弧深 = 括弧深 - 1
        elseif 対象.text == "if" then
            枝深 = 枝深 + 1
        elseif 対象.text == "fi" then
            if 枝深 == 0 and 括弧深 <= 0 then
                self.pozicio = i
                return
            end
            枝深 = 枝深 - 1
        elseif (対象.text == "elseif" or 対象.text == "else")
                and 枝深 == 0 and 括弧深 <= 0 then
            self.pozicio = i
            return
        end
    end
    self.pozicio = #self.jxetonoj
end

function 解析器:文列解析(語列, 文脈字句)
    while true do
        local 字句 = self:現在字句()
        if 字句.kind == "EOF" then
            構文誤り(文脈字句, "missing terminator ("
                .. table.concat(語列, "/") .. ")")
        end
        if 字句.kind == "IDENT" then
            for _, 語 in ipairs(語列) do
                if 字句.text == 語 then
                    return
                end
            end
        end
        self:文解析()
    end
end

function 解析器:文if解析()
    local if字句 = self:前進() -- if
    local ガード名 = nil
    if self:現在字句().text == "unknown"
            and self:次の次().kind == "IDENT"
            and self.jxetonoj[self.pozicio + 2]
            and self.jxetonoj[self.pozicio + 2].kind == "COLON" then
        ガード名 = self:次の次().text
    end
    local 前環境 = self.medio
    local 前文字列 = 表複製(self.文字列値)
    local 分岐環境列 = {}
    local 分岐文字列列 = {}

    local 繰越 = true
    local 最初真偽 = nil
    local function 分岐解析(真偽)
        if 最初真偽 == nil and #分岐環境列 == 0 then
            最初真偽 = 真偽
        end
        local 到達 = 繰越 ~= false and not (繰越 == true and 真偽 == false)
        if 繰越 == true and 真偽 == true then
            繰越 = false
        elseif 繰越 == true and 真偽 == nil then
            繰越 = nil
        end
        self.medio = 表複製(前環境)
        self.文字列値 = 表複製(前文字列)
        if 到達 then
            self.sen_def_profundo = self.sen_def_profundo + 1
            self:文列解析({ "elseif", "else", "fi" }, if字句)
            self.sen_def_profundo = self.sen_def_profundo - 1
        else
            self:枝を読み飛ばす(self.pozicio)
        end
        分岐環境列[#分岐環境列 + 1] = self.medio
        分岐文字列列[#分岐文字列列 + 1] = 表複製(self.文字列値)
    end

    local 条件 = self:条件解析(if字句, "if")
    self:期待("COLON", "expected ':' after if condition")
    分岐解析(self:条件真偽値(条件))
    while self:現在字句().text == "elseif" do
        self:前進()
        条件 = self:条件解析(if字句, "elseif")
        self:期待("COLON", "expected ':' after elseif condition")
        分岐解析(self:条件真偽値(条件))
    end
    if self:現在字句().text == "else" then
        self:前進()
        self:期待("COLON", "expected ':' after else")
        分岐解析(nil)
    else
        分岐環境列[#分岐環境列 + 1] = 表複製(前環境)
        分岐文字列列[#分岐文字列列 + 1] = 表複製(前文字列)
    end
    if self:現在字句().text ~= "fi" then
        構文誤り(self:現在字句(), "expected 'fi' to close if statement")
    end
    self:前進() -- fi
    self:任意文終端()
    self.文字列値 = 表複製(前文字列)
    if 最初真偽 == true and 分岐文字列列[1] then
        self.文字列値 = 表複製(分岐文字列列[1])
    end
    for _, 分岐文字列 in ipairs(分岐文字列列) do
        for 名前, 値 in pairs(分岐文字列) do
            local 全一致 = true
            for _, 他分岐 in ipairs(分岐文字列列) do
                if 他分岐[名前] ~= 値 then
                    全一致 = false
                end
            end
            if 全一致 then
                self.文字列値[名前] = 値
            end
        end
    end
    if 最初真偽 == true and 分岐環境列[1] then
        self.medio = 表複製(分岐環境列[1])
    else
        self.medio = 分岐合流(前環境, 分岐環境列)
    end
    if ガード名 and 分岐環境列[1] and 分岐環境列[1][ガード名] then
        self.medio[ガード名] = 分岐環境列[1][ガード名]
    end
end

function 解析器:式if解析(if字句)
    -- if の字句は呼出し側（parse_atom）で消費済み
    local 結果型 = nil
    local else有無 = false
    local function 合流型(現在型, 分岐型)
        if 現在型 == 分岐型 then
            return 現在型
        end
        local 点型表 = { Pair = true, Point = true }
        local 経路型表 = { Path = true, ClosedPath = true }
        if (点型表[現在型] or 経路型表[現在型])
                and (点型表[分岐型] or 経路型表[分岐型]) then
            return "Path"
        end
        return nil
    end
    local function 分岐吸収(分岐型)
        if not 結果型 then
            結果型 = 分岐型
            return
        end
        if 型はシンボル(結果型) or 型はシンボル(分岐型) then
            結果型 = { sym = "ifjoin", a = 結果型, b = 分岐型 }
            return
        end
        local 合流型値 = 合流型(結果型, 分岐型)
        if not 合流型値 then
            不明送出(if字句, "if branches have differing types "
                .. 結果型 .. " and " .. 分岐型
                .. " (result type cannot be determined)")
        end
        結果型 = 合流型値
    end
    local 繰越 = true
    while true do
        local 条件 = self:条件解析(if字句, "if")
        self:期待("COLON", "expected ':' after if condition")
        local 真偽 = self:条件真偽値(条件)
        local 到達 = 繰越 ~= false and not (繰越 == true and 真偽 == false)
        if 到達 then
            分岐吸収(self:式解析().tipo)
            if self:現在字句().kind == "COMMA" then
                -- カンマで終わる断片分岐: 残りの字句を終端まで読み飛ばす
                self:前進()
                self:枝を読み飛ばす(self.pozicio)
                else有無 = true
            end
        else
            self:枝を読み飛ばす(self.pozicio)
        end
        if 繰越 == true and 真偽 == true then
            繰越 = false
        elseif 繰越 == true and 真偽 == nil then
            繰越 = nil
        end
        local 語 = self:現在字句().text
        if 語 == "elseif" then
            self:前進()
        elseif 語 == "else" then
            self:前進()
            self:期待("COLON", "expected ':' after else")
            if 繰越 ~= false then
                分岐吸収(self:式解析().tipo)
                if self:現在字句().kind == "COMMA" then
                    self:前進()
                    self:枝を読み飛ばす(self.pozicio)
                end
            else
                self:枝を読み飛ばす(self.pozicio)
            end
            else有無 = true
            break
        elseif 語 == "fi" then
            break
        else
            構文誤り(self:現在字句(), "expected 'elseif', 'else' or 'fi'")
        end
    end
    if self:現在字句().text ~= "fi" then
        構文誤り(self:現在字句(), "expected 'fi' to close if expression")
    end
    self:前進() -- fi
    if not else有無 then
        不明送出(if字句, "if expression without else has no determined result type")
    end
    local function 保留方式を探す(型値)
        if type(型値) ~= "table" then
            return nil
        end
        if 型値.sym == "pendingcall" then
            return 型値.scheme
        end
        for _, 子 in pairs(型値) do
            local 発見 = 保留方式を探す(子)
            if 発見 then
                return 発見
            end
        end
        return nil
    end
    local 保留方式 = 保留方式を探す(結果型)
    if 保留方式 then
        local 引数種類 = 保留方式.parametroj[1] and 保留方式.parametroj[1].kind
            or "primary"
        local 対象型 = self:型付引数解析(引数種類)
        local function 置換保留(型値)
            if type(型値) ~= "table" then
                return 型値
            end
            if 型値.sym == "pendingcall" then
                if 型値.scheme.havas_dinamikan then
                    return self:動的呼出し(型値.name, if字句, 型値.scheme,
                        { 対象型 }, {}, {})
                end
                return self:呼出し照合(型値.name, if字句, { 対象型 })
            end
            local 新節 = {}
            for 鍵, 子 in pairs(型値) do
                if type(子) == "table" then
                    新節[鍵] = 置換保留(子)
                else
                    新節[鍵] = 子
                end
            end
            return 新節
        end
        結果型 = 置換保留(結果型)
    end
    return 式値(結果型, "atom")
end

function 解析器:記号断片を展開()
    local 展開済み = false
    local 深さ = 0
    local 総数 = 0
    while true do
        local 字句 = self:現在字句()
        local 方式 = self.makroj[字句.text]
        if not 方式 or 方式.kind ~= "token-fragment" then
            return 展開済み
        end
        if self.forsuffixes本体中 > 0 then
            不明送出(字句,
                "symbol fragment expansion inside a forsuffixes body is outside "
                    .. "the checked subset")
        end
        深さ = 深さ + 1
        if 深さ > 16 then
            不明送出(字句, "symbol fragment expansion depth exceeded at "
                .. 字句.text)
        end
        総数 = 総数 + #方式.korpaj_jxetonoj
        if 総数 > 64 then
            不明送出(字句, "symbol fragment expansion generated too many "
                .. "tokens at " .. 字句.text)
        end
        self:前進()
        for i = #方式.korpaj_jxetonoj, 1, -1 do
            table.insert(self.jxetonoj, self.pozicio, 方式.korpaj_jxetonoj[i])
        end
        展開済み = true
    end
end

function 解析器:範囲断片を展開()
    while true do
        local 字句 = self:現在字句()
        if 字句.kind ~= "IDENT" then
            return
        end
        local 方式 = self.makroj[字句.text]
        if not 方式 or 方式.kind ~= "keyword-fragment" then
            return
        end
        if self.forsuffixes本体中 > 0 then
            不明送出(字句,
                "range fragment expansion inside a forsuffixes body is outside "
                    .. "the checked subset")
        end
        if self.範囲展開深さ >= 16 then
            不明送出(字句, "range fragment expansion depth exceeded at "
                .. 字句.text)
        end
        self.範囲展開総数 = self.範囲展開総数 + #方式.korpaj_jxetonoj
        if self.範囲展開総数 > 64 then
            不明送出(字句, "range fragment expansion generated too many "
                .. "tokens at " .. 字句.text)
        end
        self.範囲展開深さ = self.範囲展開深さ + 1
        self:前進()
        for i = #方式.korpaj_jxetonoj, 1, -1 do
            table.insert(self.jxetonoj, self.pozicio, 方式.korpaj_jxetonoj[i])
        end
    end
end

function 解析器:範囲解析(文脈字句)
    local function 値境界()
        return self:式解析().tipo
    end
    local function 数値境界()
        local 境界型 = 値境界()
        if 型はシンボル(境界型) then
            self:制約追加({ sym = "require", ty = 境界型, allowed = { "Numeric" } })
            return
        end
        if 境界型 ~= "Numeric" then
            型誤り(文脈字句, "for bound requires Numeric, got " .. 境界型)
        end
    end
    local 保存深さ = self.範囲展開深さ
    local 保存総数 = self.範囲展開総数
    self.範囲展開深さ = 0
    self.範囲展開総数 = 0
    local 字句 = self:現在字句()
    -- 値リストの形だけ先読みでは区別できないため、先行する数値境界を
    -- 一旦通常の式として読み、後続の区切りに応じて型を決める。
    -- ここでは数値境界として読む代わりに、値の型を保持する。
    local 先行型 = 値境界()
    self:範囲断片を展開()
    字句 = self:現在字句()
    local 正準 = 字句.kind == "IDENT"
        and (self.別名束縛[字句.text] or 字句.text) or nil
    local 変数型 = "Numeric"
    if 正準 == "step" then
        if 型はシンボル(先行型) then
            self:制約追加({ sym = "require", ty = 先行型, allowed = { "Numeric" } })
        elseif 先行型 ~= "Numeric" then
            型誤り(文脈字句, "for bound requires Numeric, got " .. 先行型)
        end
        self:前進()
        数値境界()
        self:範囲断片を展開()
        local 次字句 = self:現在字句()
        local 次正準 = 次字句.kind == "IDENT"
            and (self.別名束縛[次字句.text] or 次字句.text) or nil
        if 次正準 ~= "until" then
            if 次字句.kind == "IDENT" then
                不明送出(次字句, "unresolved range fragment " .. 次字句.text)
            end
            構文誤り(次字句, "expected 'until' in for statement")
        end
        self:前進()
        数値境界()
    elseif 字句.kind == "COMMA" then
        変数型 = 先行型
        while self:現在字句().kind == "COMMA" do
            self:前進()
            local 値型 = 値境界()
            if 型はシンボル(変数型) or 型はシンボル(値型) then
                self:制約追加({ sym = "compare", op = "=",
                    l = 変数型, r = 値型 })
            elseif 変数型 ~= 値型
                    and not 代入可能(変数型, 値型, self.precise)
                    and not 代入可能(値型, 変数型, self.precise) then
                型誤り(文脈字句, "for value list requires matching types, got "
                    .. 変数型 .. " and " .. 値型)
            end
        end
    elseif 字句.kind == "COLON" then
        -- 単一値の値リスト（for i=5: / for s="x":）
        変数型 = 先行型
    elseif 字句.kind == "IDENT" then
        不明送出(字句, "unresolved range fragment " .. 字句.text)
    else
        構文誤り(字句, "expected a range fragment, 'step' or ',' in for")
    end
    self.範囲展開深さ = 保存深さ
    self.範囲展開総数 = 保存総数
    return 変数型
end

function 解析器:反復本体解析(文脈字句)
    self.sen_def_profundo = self.sen_def_profundo + 1
    self.ciklo_profundo = self.ciklo_profundo + 1
    self:文列解析({ "endfor" }, 文脈字句)
    self.sen_def_profundo = self.sen_def_profundo - 1
    self.ciklo_profundo = self.ciklo_profundo - 1
end

function 解析器:文for解析()
    local for字句 = self:前進() -- for
    local 変数字句 = self:現在字句()
    if 変数字句.kind ~= "IDENT" then
        構文誤り(変数字句, "expected loop variable after 'for'")
    end
    self:前進()
    local 変数型
    if self:現在字句().kind == "IDENT" and self:現在字句().text == "within" then
        self:前進()
        local 原始文 = self:式解析()
        if 型はシンボル(原始文.tipo) then
            self:制約追加({ sym = "require", ty = 原始文.tipo,
                allowed = { "Picture" } })
        elseif 原始文.tipo ~= "Picture" then
            型誤り(for字句, "for within requires Picture, got " .. 原始文.tipo)
        end
        変数型 = "Picture"
    else
        self:期待("EQUALS", "expected '=' after for loop variable")
        変数型 = self:範囲解析(for字句)
    end
    self:期待("COLON", "expected ':' after for")
    local 基底環境 = self.medio
    self.medio = 表複製(基底環境)
    self.medio[変数字句.text] = 変数型
    self:反復本体解析(for字句)
    self.medio = 基底環境
    self:前進() -- endfor
    self:任意文終端()
end

function 解析器:forever解析()
    local 字句 = self:前進() -- forever
    self:期待("COLON", "expected ':' after forever")
    local 基底環境 = self.medio
    self.medio = 表複製(基底環境)
    self:反復本体解析(字句)
    self.medio = 基底環境
    self:前進() -- endfor
    self:任意文終端()
end

-- scantokens のオペランド（直前に scantokens 字句を消費済み）を解析し、
-- 静的に確定できる場合だけ字句列を返す。文字列リテラル、str <suffix>、
-- 静的な文字列値を持つ変数とその連結が対象で、それ以外は「不明」。
function 解析器:scantokens字句列(scantokens字句)
    if self.scantokens深さ >= 32 then
        不明送出(scantokens字句, "scantokens nesting is too deep")
    end
    self.scantokens深さ = self.scantokens深さ + 1
    local 成功, 結果 = pcall(function()
        return self:単項解析()
    end)
    self.scantokens深さ = self.scantokens深さ - 1
    if not 成功 then
        error(結果, 0)
    end
    local 対象 = 結果
    if 型はシンボル(対象.tipo) then
        不明送出(scantokens字句,
            "scantokens operand is not statically known")
    end
    if 対象.tipo ~= "String" and 対象.tipo ~= "UnknownElem" then
        型誤り(scantokens字句, "scantokens requires String, got "
            .. 対象.tipo)
    end
    if 対象.valoro == nil then
        不明送出(scantokens字句,
            "scantokens operand string is not statically known")
    end
    return 字句列を生成(対象.valoro, scantokens字句)
end

-- forsuffixes の対象列を解析する。静的識別子と、静的文字列から
-- scantokens で生成される suffix 列の双方に対応する。
function 解析器:forsuffixes対象を解析(forsuffixes字句)
    local 対象列 = {}
    while true do
        local 現在 = self:現在字句()
        if 現在.text == "scantokens" and not self.makroj["scantokens"]
                and not self.medio["scantokens"] then
            self:前進()
            local 字句列 = self:scantokens字句列(現在)
            local 位置 = 1
            local 生成数 = 0
            while 位置 <= #字句列 do
                local 項目 = 字句列[位置]
                if 項目.kind ~= "IDENT" then
                    不明送出(現在,
                        "scantokens in forsuffixes must yield "
                        .. "a static suffix list")
                end
                対象列[#対象列 + 1] = {
                    kind = "IDENT", text = 項目.text,
                    line = 現在.line, column = 現在.column,
                    file = 現在.file, first = 現在.first, last = 現在.last,
                }
                生成数 = 生成数 + 1
                位置 = 位置 + 1
                if 字句列[位置] and 字句列[位置].kind == "COMMA" then
                    位置 = 位置 + 1
                elseif 位置 <= #字句列 then
                    不明送出(現在,
                        "scantokens in forsuffixes must yield "
                        .. "a comma-separated suffix list")
                end
            end
            if 生成数 == 0 then
                不明送出(現在,
                    "scantokens in forsuffixes yielded no suffix")
            end
        elseif 現在.kind == "IDENT" then
            対象列[#対象列 + 1] = 現在
            self:前進()
        else
            不明送出(現在,
                "forsuffixes target must be a static identifier")
        end
        if self:現在字句().kind == "COMMA" then
            self:前進()
        else
            break
        end
    end
    return 対象列
end

-- 対応する endfor の位置を探す（入れ子の for/forsuffixes/forever を数える）。
function 解析器:forsuffixes終端を検索(字句, 本体開始)
    local 深さ = 0
    for i = 本体開始, #self.jxetonoj do
        local 対象字句 = self.jxetonoj[i]
        if 対象字句.text == "for" or 対象字句.text == "forsuffixes"
                or 対象字句.text == "forever" then
            深さ = 深さ + 1
        elseif 対象字句.text == "endfor" then
            if 深さ == 0 then
                return i
            end
            深さ = 深さ - 1
        end
    end
    構文誤り(字句, "missing endfor for forsuffixes")
end

-- 本体区間内のループ変数を対象名で置き換えた字句列を作る。
-- 対象の直後の変数（xx$）、変数そのもの、変数で始まるドット付き名
-- （_n.off の _n）に対応する。
local function forsuffixes置換字句列(元字句列, 本体開始, 終端位置, 変数名, 対象名)
    local 置換字句列 = {}
    local i = 1
    while i <= #元字句列 do
        local 字句2 = 元字句列[i]
        local 次字句 = 元字句列[i + 1]
        local 範囲内 = i >= 本体開始 and i < 終端位置
        if 範囲内 and 字句2.kind == "IDENT" and 次字句
                and 次字句.text == 変数名
                and 次字句.first == 字句2.last + 1 then
            置換字句列[#置換字句列 + 1] = {
                kind = "IDENT",
                text = 字句2.text .. "." .. 対象名,
                line = 字句2.line, column = 字句2.column,
                file = 字句2.file,
                first = 字句2.first, last = 字句2.last,
            }
            i = i + 2
        elseif 範囲内 and 字句2.kind == "IDENT"
                and 字句2.text:sub(1, #変数名 + 1) == 変数名 .. "."
                and #字句2.text > #変数名 + 1 then
            置換字句列[#置換字句列 + 1] = {
                kind = "IDENT",
                text = 対象名 .. 字句2.text:sub(#変数名 + 1),
                line = 字句2.line, column = 字句2.column,
                file = 字句2.file,
                first = 字句2.first, last = 字句2.last,
            }
            i = i + 1
        elseif 範囲内 and 字句2.text == 変数名 then
            置換字句列[#置換字句列 + 1] = {
                kind = "IDENT",
                text = 対象名,
                line = 字句2.line, column = 字句2.column,
                file = 字句2.file,
                first = 字句2.first, last = 字句2.last,
            }
            i = i + 1
        else
            置換字句列[#置換字句列 + 1] = 字句2
            i = i + 1
        end
    end
    return 置換字句列
end

-- 式位置の forsuffixes: 本体式を各対象で解析し最後の結果を返す。
function 解析器:forsuffixes式解析()
    local 字句 = self:前進() -- forsuffixes
    local 変数字句 = self:現在字句()
    if 変数字句.kind ~= "IDENT" and 変数字句.kind ~= "SYMBOL" then
        構文誤り(変数字句, "expected suffix variable after 'forsuffixes'")
    end
    self:前進()
    self:期待("EQUALS", "expected '=' after forsuffixes variable")
    local 対象列 = self:forsuffixes対象を解析(字句)
    self:期待("COLON", "expected ':' after forsuffixes")
    local 基底環境 = self.medio
    local 基底文字列 = 表複製(self.文字列値)
    local 本体開始 = self.pozicio
    local 元字句列 = self.jxetonoj
    local 終端位置 = self:forsuffixes終端を検索(字句, 本体開始)
    local 結果 = nil
    for _, 対象 in ipairs(対象列) do
        local 型 = 基底環境[対象.text] or self.enkonstruitaj_valoroj[対象.text]
        if not 型 then
            型 = "UnknownElem"
            基底環境[対象.text] = "UnknownElem"
        end
        self.jxetonoj = forsuffixes置換字句列(元字句列, 本体開始, 終端位置,
            変数字句.text, 対象.text)
        self.medio = 表複製(基底環境)
        self.medio[変数字句.text] = 型
        self.文字列値 = 表複製(基底文字列)
        self.pozicio = 本体開始
        self.forsuffixes本体中 = self.forsuffixes本体中 + 1
        self.ciklo_profundo = self.ciklo_profundo + 1
        結果 = self:式解析()
        self.ciklo_profundo = self.ciklo_profundo - 1
        self.forsuffixes本体中 = self.forsuffixes本体中 - 1
        if self:現在字句().text ~= "endfor" then
            構文誤り(self:現在字句(),
                "expected 'endfor' after forsuffixes expression")
        end
    end
    self.jxetonoj = 元字句列
    self.medio = 基底環境
    self.文字列値 = 基底文字列
    self.pozicio = 終端位置 + 1
    if 結果 == nil then
        不明送出(字句, "forsuffixes expression has no targets")
    end
    return 式値(結果.tipo, "primary", 結果.valoro)
end

function 解析器:forsuffixes解析()
    local 字句 = self:前進() -- forsuffixes
    local 変数字句 = self:現在字句()
    if 変数字句.kind ~= "IDENT" and 変数字句.kind ~= "SYMBOL" then
        構文誤り(変数字句, "expected suffix variable after 'forsuffixes'")
    end
    self:前進()
    self:期待("EQUALS", "expected '=' after forsuffixes variable")
    local 対象列 = self:forsuffixes対象を解析(字句)
    self:期待("COLON", "expected ':' after forsuffixes")
    local 基底環境 = self.medio
    local 本体開始 = self.pozicio
    local 元字句列 = self.jxetonoj
    local 終端位置 = self:forsuffixes終端を検索(字句, 本体開始)
    for _, 対象 in ipairs(対象列) do
        local 型 = 基底環境[対象.text] or self.enkonstruitaj_valoroj[対象.text]
        if not 型 then
            型 = "UnknownElem"
            基底環境[対象.text] = "UnknownElem"
        end
        -- $ のような変数名を対象の名前で置き換えた字句列で本体を検査する
        local 置換字句列 = forsuffixes置換字句列(元字句列, 本体開始, 終端位置,
            変数字句.text, 対象.text)
        self.jxetonoj = 置換字句列
        self.medio = 表複製(基底環境)
        self.medio[変数字句.text] = 型
        self.pozicio = 本体開始
        self.forsuffixes本体中 = self.forsuffixes本体中 + 1
        self:反復本体解析(字句)
        self.forsuffixes本体中 = self.forsuffixes本体中 - 1
        -- 本体中の宣言は反復の後にも残る（ループ変数自体を除く）
        for 名前2, 型2 in pairs(self.medio) do
            if 基底環境[名前2] == nil and 名前2 ~= 変数字句.text then
                基底環境[名前2] = 型2
            end
        end
        self.jxetonoj = 元字句列
        self.pozicio = 終端位置
    end
    self.medio = 基底環境
    self:前進() -- endfor
    self:任意文終端()
end

function 解析器:離脱解析(語)
    local 字句 = self:前進()
    -- hide の慣用形: exitif <型語> begingroup ... endgroup;
    local 現在 = self:現在字句()
    if 語 == "exitif" and 現在.kind == "IDENT"
            and self.deklar_tipoj[現在.text]
            and self:次の次().text == "begingroup" then
        self:前進() -- 型語
        self:群解析()
        return
    end
    if self.ciklo_profundo == 0 then
        if self.en_korpo then
            self.本体exitif要否 = true
        else
            不明送出(字句, 語 .. " outside a loop")
        end
    end
    self:条件解析(字句, 語)
    self:文終端期待()
end

function 解析器:束縛変更検査(字句, 対象名)
    if self.sen_def_profundo > 0 or self.ciklo_profundo > 0 then
        不明送出(字句, 対象名
            .. " inside a branch or loop is outside the checked subset")
    end
end

function 解析器:閉じ記号か(字句, 開き名)
    return self.閉じ束縛[字句.text] == 開き名
end

function 解析器:閉じ記号を期待(開き名)
    local 字句 = self:現在字句()
    if self:閉じ記号か(字句, 開き名) then
        self:前進()
        return
    end
    構文誤り(字句, "expected closing symbol for " .. 開き名 .. ", got "
        .. string.format("%q", 字句.text))
end

function 解析器:区切り解析()
    local 字句 = self:前進() -- delimiters
    self:束縛変更検査(字句, "delimiters")
    local 組数 = 0
    while self:現在字句().kind ~= "SEMICOLON"
            and self:現在字句().kind ~= "EOF"
            and self:現在字句().text ~= "enddef" do
        local 開き字句 = self:前進()
        local 次字句 = self:現在字句()
        if 次字句.kind == "SEMICOLON" or 次字句.kind == "EOF" then
            構文誤り(次字句, "expected a closing symbol after " .. 開き字句.text)
        end
        local 閉じ字句 = self:前進()
        self.開き束縛[開き字句.text] = 閉じ字句.text
        self.閉じ束縛[閉じ字句.text] = 開き字句.text
        組数 = 組数 + 1
    end
    if 組数 == 0 then
        構文誤り(self:現在字句(), "delimiters requires at least one symbol pair")
    end
    self:文終端期待()
end

-- 記号の現在の演算子束縛を引く。let で結んだ原語演算子と自作の中置演算子を
-- 同じ入口で返す（{正準, 段, 単項, 方式}）。
function 解析器:演算子束縛を検索(名前)
    local 記録 = self.演算子束縛[名前]
    if 記録 then
        return 記録
    end
    local 方式 = self.makroj[名前]
    if 方式 and 方式.kind == "infix-operator" then
        return { 正準 = nil, 段 = 方式.nivelo, 単項 = false, 方式 = 方式 }
    end
    return nil
end

function 解析器:束縛変更を記録(名前)
    self.束縛世代 = self.束縛世代 + 1
    self.束縛変更記録[#self.束縛変更記録 + 1] =
        { 世代 = self.束縛世代, 名前 = 名前 }
end

-- 字句の細分（残り文字列を数字列と名前列に分ける。第2段階）
local function 細分字句列(対象文字列, 基準字句, 起点)
    local 列 = {}
    local i = 1
    while i <= #対象文字列 do
        local 字句 = {
            line = 基準字句.line, column = 基準字句.column,
            file = 基準字句.file,
            first = 基準字句.first + 起点 - 1,
            last = 基準字句.first + 起点 - 1,
        }
        if 対象文字列:sub(i, i):match("%d") then
            local j = i
            while j <= #対象文字列 and 対象文字列:sub(j, j):match("%d") do
                j = j + 1
            end
            字句.kind = "NUMBER"
            字句.text = 対象文字列:sub(i, j - 1)
            字句.last = 字句.first + #字句.text - 1
            i = j
        else
            local j = i
            while j <= #対象文字列 and not 対象文字列:sub(j, j):match("%d") do
                j = j + 1
            end
            字句.kind = "IDENT"
            字句.text = 対象文字列:sub(i, j - 1)
            字句.last = 字句.first + #字句.text - 1
            i = j
        end
        列[#列 + 1] = 字句
    end
    return 列
end

-- 現在の字句が演算子束縛を持つ接頭辞で始まる場合の分割位置を返す。
-- 戻り値: {位置 = 接頭辞のバイト長} または nil。
function 解析器:束縛接頭辞情報(字句)
    if 字句.kind ~= "IDENT" then
        return nil
    end
    local 文 = 字句.text
    local 数字位置 = 文:find("%d")
    if 数字位置 and 数字位置 > 1 then
        local 接頭辞 = 文:sub(1, 数字位置 - 1)
        if self:演算子束縛を検索(接頭辞) then
            return { 位置 = #接頭辞, 残り開始 = 数字位置 }
        end
    end
    -- ドット付き: 最終成分が束縛されている（km.a5 の a）
    local 点位置 = nil
    for 位置 in 文:gmatch("()%.") do
        点位置 = 位置
    end
    if 点位置 and 点位置 > 1 then
        local 成分 = 文:sub(点位置 + 1)
        local 成分名 = 成分:match("^[^0-9]*")
        if 成分名 ~= "" and self:演算子束縛を検索(成分名) then
            return { 位置 = 点位置 - 1, 残り開始 = 点位置 + 1 }
        end
    end
    return nil
end

-- 現在字句を束縛接頭辞で分割する（元の字句表は書き換えない）。
function 解析器:束縛接頭辞で分割()
    local 字句 = self:現在字句()
    local 情報 = self:束縛接頭辞情報(字句)
    if not 情報 then
        return false
    end
    local 接頭辞 = 字句.text:sub(1, 情報.位置)
    local 残り = 字句.text:sub(情報.残り開始 or (情報.位置 + 1))
    local 新字句 = {
        kind = "IDENT", text = 接頭辞, line = 字句.line,
        column = 字句.column, file = 字句.file,
        first = 字句.first, last = 字句.first + #接頭辞 - 1,
    }
    self.jxetonoj[self.pozicio] = 新字句
    local 挿入列 = 細分字句列(残り, 字句, (情報.残り開始 or (情報.位置 + 1)) - 1)
    for i = #挿入列, 1, -1 do
        table.insert(self.jxetonoj, self.pozicio + 1, 挿入列[i])
    end
    return true
end

function 解析器:Let解析()
    local 字句 = self:前進() -- let
    self:束縛変更検査(字句, "let")
    local 左字句 = self:現在字句()
    if 左字句.kind == "EOF" then
        構文誤り(左字句, "expected a symbol after let")
    end
    self:前進()
    if 左字句.kind == "IDENT" and 左字句.text:find("%d") then
        -- MPLIB は数字の前で字句を切るため、let の左辺にはなれない
        構文誤り(左字句, "expected '=' in let statement")
    end
    local 区切り = self:現在字句()
    if 区切り.kind ~= "EQUALS" and 区切り.kind ~= "ASSIGN" then
        構文誤り(区切り, "expected '=' in let statement")
    end
    self:前進()
    local 右字句 = self:現在字句()
    if 右字句.kind == "EOF" then
        構文誤り(右字句, "expected a symbol after '=' in let statement")
    end
    self:前進()
    self:文終端期待()
    local 左表 = 左字句.text
    local 右表 = 右字句.text
    if self.演算子束縛[左表] then
        self.演算子束縛[左表] = nil
        self:束縛変更を記録(左表)
    end
    if self.閉じ束縛[右表] ~= nil then
        self.閉じ束縛[左表] = self.閉じ束縛[右表]
        return
    end
    if self.開き束縛[右表] ~= nil then
        self.開き束縛[左表] = self.開き束縛[右表]
        return
    end
    local 正準 = self.別名束縛[右表] or 右表
    if 正準 == "step" or 正準 == "until" then
        self.別名束縛[左表] = 正準
        return
    end
    if 右表 == "\\" or self.読み飛ばし記号[右表] then
        self.読み飛ばし記号[左表] = true
        self.makroj[左表] = {
            kind = "def",
            parametroj = {},
            formo = "none",
            solvoj = { { parametroj = {}, rezulto = "Void" } },
            token = 左字句,
        }
        return
    end
    if self.enkonstruitaj_funkcioj[右表] then
        self.enkonstruitaj_funkcioj[左表] = self.enkonstruitaj_funkcioj[右表]
        return
    end
    if 右表 == "end" or 右表 == "outer" then
        self.makroj[左表] = {
            kind = "def",
            parametroj = {},
            formo = "none",
            solvoj = { { parametroj = {}, rezulto = "Void" } },
            token = 左字句,
        }
        return
    end
    if self.makroj[右表] then
        if self.makroj[右表].kind == "vardef" then
            不明送出(字句, "let aliasing of a vardef macro is outside "
                .. "the checked subset")
        end
        self.makroj[左表] = self.makroj[右表]
        if self.makroj[右表].kind == "infix-operator" then
            self:束縛変更を記録(左表)
        end
        return
    end
    if 左字句.kind == "IDENT" then
        local 記録 = nil
        if 右字句.kind == "PLUS" then
            記録 = { 正準 = "+", 段 = "tertiary", 単項 = true }
        elseif 右字句.kind == "MINUS" then
            記録 = { 正準 = "-", 段 = "tertiary", 単項 = true }
        elseif 右字句.kind == "STAR" then
            記録 = { 正準 = "*", 段 = "secondary", 単項 = false }
        elseif 右字句.kind == "SLASH" then
            記録 = { 正準 = "/", 段 = "secondary", 単項 = false }
        elseif 右字句.kind == "AMPERSAND" then
            記録 = { 正準 = "&", 段 = "tertiary", 単項 = false }
        elseif 右字句.kind == "IDENT" and 右表 == "and" then
            記録 = { 正準 = "and", 段 = "secondary", 単項 = false }
        elseif 右字句.kind == "IDENT" and 右表 == "or" then
            記録 = { 正準 = "or", 段 = "tertiary", 単項 = false }
        elseif 右字句.kind == "IDENT" and self.演算子束縛[右表] then
            記録 = 表複製(self.演算子束縛[右表])
        end
        if 記録 then
            self.演算子束縛[左表] = 記録
            self.medio[左表] = nil
            self.文字列値[左表] = nil
            local 既存方式 = self.makroj[左表]
            if 既存方式 and 既存方式.kind == "infix-operator" then
                self.makroj[左表] = nil
            end
            self:束縛変更を記録(左表)
            return
        end
    end
    local 原語表 = {
        draw = true, fill = true, drawarrow = true, def = true,
        vardef = true, primarydef = true, secondarydef = true,
        tertiarydef = true, ["if"] = true, ["for"] = true,
        forever = true, exitif = true, exitunless = true,
        forsuffixes = true, begingroup = true, endgroup = true,
        save = true, input = true, delimiters = true, let = true,
        message = true, show = true, errmessage = true,
        withpen = true, withcolor = true, withtransparency = true,
        withopacity = true, dashed = true, upto = true, downto = true,
    }
    if 原語表[左表] or 原語表[右表]
            or 右字句.kind == "EQUALS" or 右字句.kind == "ASSIGN" then
        不明送出(字句, "let aliasing of " .. 右表
            .. " is outside the checked subset")
    end
    if self.medio[右表] or self.medio[左表] then
        不明送出(字句, "let of a variable is outside the checked subset")
    end
    不明送出(字句, "let right-hand side " .. 右表 .. " has no current binding")
end

function 解析器:群解析(式として)
    local 字句 = self:前進() -- begingroup
    local 基底環境 = self.medio
    local 枠 = {
        medio = 表複製(self.medio),
        makroj = 表複製(self.makroj),
        開き束縛 = 表複製(self.開き束縛),
        閉じ束縛 = 表複製(self.閉じ束縛),
        別名束縛 = 表複製(self.別名束縛),
        演算子束縛 = 表複製(self.演算子束縛),
        読み飛ばし記号 = 表複製(self.読み飛ばし記号),
        保存 = {},
    }
    self.群枠組み[#self.群枠組み + 1] = 枠
    self.medio = 表複製(基底環境)
    -- 対応する endgroup の位置を求め、本体と同じ規則で最終式を見る。
    local 群終了 = nil
    local 深さ = 0
    for i = self.pozicio, #self.jxetonoj do
        local 対象 = self.jxetonoj[i]
        if 対象.text == "begingroup" then
            深さ = 深さ + 1
        elseif 対象.text == "endgroup" then
            if 深さ == 0 then
                群終了 = i
                break
            end
            深さ = 深さ - 1
        end
    end
    if not 群終了 then
        構文誤り(字句, "missing endgroup")
    end
    local 結果型 = "Void"
    while true do
        群終了 = self:現在の本体終了(群終了, "endgroup")
        if self.pozicio >= 群終了 then
            break
        end
        if self:最終式判定(群終了) then
            結果型 = self:式解析().tipo
            break
        end
        self:文解析()
    end
    local 保存記号 = 枠.保存
    table.remove(self.群枠組み)
    self.medio = 基底環境
    for 名前 in pairs(保存記号) do
        self.makroj[名前] = 枠.makroj[名前]
        self.開き束縛[名前] = 枠.開き束縛[名前]
        self.閉じ束縛[名前] = 枠.閉じ束縛[名前]
        self.別名束縛[名前] = 枠.別名束縛[名前]
        self.演算子束縛[名前] = 枠.演算子束縛[名前]
        self.読み飛ばし記号[名前] = 枠.読み飛ばし記号[名前]
    end
    self:前進() -- endgroup
    if not 式として then
        self:文終端期待()
    end
    return 結果型
end

function 解析器:save解析()
    self:前進() -- save
    local 枠 = self.群枠組み[#self.群枠組み]
    while self:現在字句().kind == "IDENT"
            or self:現在字句().text == "?" do
        local 名前 = self:前進().text
        if 枠 then
            枠.保存[名前] = true
        end
        -- save は群の中では現在の意味を解除する（復元は endgroup 時）
        local 解除した = false
        if self.演算子束縛[名前] then
            self.演算子束縛[名前] = nil
            解除した = true
        end
        local 既存方式 = self.makroj[名前]
        if 既存方式 and 既存方式.kind == "infix-operator" then
            self.makroj[名前] = nil
            解除した = true
        end
        if 解除した then
            self:束縛変更を記録(名前)
        end
        if self:現在字句().kind == "COMMA" then
            self:前進()
        else
            break
        end
    end
    self:文終端期待()
end

function 解析器:式for解析(for字句)
    -- for の字句は呼出し側（parse_atom）で消費済み
    local 変数字句 = self:現在字句()
    if 変数字句.kind ~= "IDENT" then
        構文誤り(変数字句, "expected loop variable after 'for'")
    end
    self:前進()
    if self:現在字句().kind == "IDENT" and self:現在字句().text == "within" then
        不明送出(self:現在字句(),
            "for within in an expression is outside the checked subset")
    end
    self:期待("EQUALS", "expected '=' after for loop variable")
    local 変数型 = self:範囲解析(for字句)
    self:期待("COLON", "expected ':' after for")
    local 基底環境 = self.medio
    self.medio = 表複製(基底環境)
    self.medio[変数字句.text] = 変数型
    if self:現在字句().kind == "LBRACE" then
        不明送出(self:現在字句(),
            "direction specifier at the start of a for fragment is outside the checked subset")
    end
    local 断片型 = self:加減解析().tipo
    if 型はシンボル(断片型) then
        self:制約追加({ sym = "require", ty = 断片型,
            allowed = self.precise and { "Point", "Path", "ClosedPath" }
                or { "Pair", "Path" } })
    end
    if not self:経路点判定(断片型) then
        型誤り(for字句, "for fragment requires Pair or Path, got "
            .. 断片型)
    end
    if self:現在字句().kind == "LBRACE" then
        self:方向合成("path-value")
    end
    local 接続終了 = false
    while self:現在字句().kind == "PATHJOIN"
            or self.makroj[self:現在字句().text] do
        if self.makroj[self:現在字句().text]
                and self.makroj[self:現在字句().text].kind == "token-fragment"
                and self:記号断片を展開() then
            -- 展開後の字句で接続を続ける
        end
        if self:現在字句().kind ~= "PATHJOIN" then
            break
        end
        local 接続字句 = self:前進()
        if self:現在字句().text == "endfor" then
            接続終了 = true
            break
        end
        local 対象型2 = self:接続尾解析(接続字句)
        if 型はシンボル(対象型2) then
            self:制約追加({ sym = "require", ty = 対象型2,
                allowed = self.precise and { "Point", "Path", "ClosedPath" }
                    or { "Pair", "Path" } })
        end
        if not self:経路点判定(対象型2) then
            型誤り(接続字句, "for fragment segment requires Pair or Path, got "
                .. 対象型2)
        end
        if self:現在字句().kind == "LBRACE" then
            self:方向合成("path-value")
        end
    end
    if not 接続終了 then
        構文誤り(self:現在字句(),
            "for-expression fragment must end with a path join before 'endfor'")
    end
    self:前進() -- endfor
    self.medio = 基底環境
    local 結果型 = "Path"
    if self:現在字句().text == "cycle" then
        self:前進()
        結果型 = self.precise and "ClosedPath" or "Path"
    else
        local 尾部型 = self:加減解析().tipo
        if 型はシンボル(尾部型) then
            self:制約追加({ sym = "require", ty = 尾部型,
                allowed = self.precise and { "Point", "Path", "ClosedPath" }
                    or { "Pair", "Path" } })
        end
        if not self:経路点判定(尾部型) then
            型誤り(for字句, "for expression tail requires Pair or Path, got "
                .. 尾部型)
        end
    end
    return 式値(結果型, "atom")
end

local 最大展開深 = 16

-- suffix/text 引数を持つマクロの呼出し引数を読む。
-- suffix は静的な名前1字句として、text は字句列として切り出す。
-- 優先順位つき引数を裸形呼出しで読む際の解析レベル。
-- expr は式全体、tertiary は加減まで、secondary は乗除まで、
-- primary は単項・変換後置まで（MPLIB 対照で確認した範囲）。
function 解析器:型付引数解析(種類)
    if 種類 == "primary" then
        return self:単項解析().tipo
    elseif 種類 == "secondary" then
        return self:乗除解析().tipo
    elseif 種類 == "tertiary" then
        return self:加減解析().tipo
    end
    return self:式解析().tipo
end

function 解析器:字句捕捉(名前, 文終端で止める)
    local 捕捉字句 = {}
    local 深さ = 0
    while true do
        local 字句 = self:現在字句()
        if 字句.kind == "EOF" or 字句.text == "enddef" then
            break
        end
        if 深さ == 0 and ((字句.kind == "COMMA" and 文終端で止める ~= "最終引数"
                and 文終端で止める ~= "文末まで")
                or 字句.kind == "RPAREN"
                or (文終端で止める and 字句.kind == "SEMICOLON"
                    and 文終端で止める ~= "最終引数")) then
            break
        end
        if 字句.kind == "LPAREN" or 字句.kind == "LBRACKET"
                or 字句.kind == "LBRACE" then
            深さ = 深さ + 1
        elseif 字句.kind == "RPAREN" or 字句.kind == "RBRACKET"
                or 字句.kind == "RBRACE" then
            深さ = 深さ - 1
        end
        捕捉字句[#捕捉字句 + 1] = 字句
        self:前進()
    end
    return 捕捉字句
end

-- 捕捉した text 引数字句列内の scantokens を静的に展開する。
-- 対象は文字列リテラル、str <suffix>、静的な文字列値を持つ変数のみで、
-- それ以外は「不明」とする。
function 解析器:捕捉字句のscantokens展開(字句列)
    local 展開数 = 0
    local i = 1
    while i <= #字句列 do
        local 字句 = 字句列[i]
        if 字句.text == "scantokens" and not self.makroj["scantokens"]
                and not self.medio["scantokens"] then
            展開数 = 展開数 + 1
            if 展開数 > 32 then
                不明送出(字句, "scantokens expansion is too deep")
            end
            local 次 = 字句列[i + 1]
            local 値 = nil
            local 消費 = 0
            local function 変数値(名)
                if self.medio[名] == "String" then
                    return self.文字列値[名]
                end
                if self.medio[名] ~= nil and self.medio[名] ~= "UnknownElem" then
                    型誤り(字句, "scantokens requires String, got "
                        .. self.medio[名])
                end
                return nil
            end
            if 次 and 次.kind == "STRING" then
                値 = 文字列字句値(次)
                消費 = 2
            elseif 次 and 次.text == "str" and 字句列[i + 2]
                    and 字句列[i + 2].kind == "IDENT" then
                値 = 字句列[i + 2].text
                消費 = 3
            elseif 次 and 次.kind == "LPAREN" and 字句列[i + 3]
                    and 字句列[i + 3].kind == "RPAREN" then
                local 内 = 字句列[i + 2]
                if 内.kind == "STRING" then
                    値 = 文字列字句値(内)
                elseif 内.kind == "IDENT" then
                    値 = 変数値(内.text)
                end
                消費 = 4
            elseif 次 and 次.kind == "IDENT" then
                値 = 変数値(次.text)
                消費 = 2
            end
            if 値 == nil then
                不明送出(字句,
                    "scantokens operand string is not statically known")
            end
            local 生成 = 字句列を生成(値, 字句)
            local 新列 = {}
            for j = 1, i - 1 do
                新列[#新列 + 1] = 字句列[j]
            end
            for _, 生成字句 in ipairs(生成) do
                新列[#新列 + 1] = 生成字句
            end
            for j = i + 消費, #字句列 do
                新列[#新列 + 1] = 字句列[j]
            end
            字句列 = 新列
        end
        i = i + 1
    end
    return 字句列
end

-- マクロ呼出しの引数を統一的に読む。戻り値は値引数の型の列と、
-- text/suffix 引数の字句列・名前である。
-- 括弧形: `f(a, b)` と分割した `f(a)(b)` の両方を受け付ける（MPLIB 対照済み）。
-- 裸形の単独引数マクロは括弧なしでも呼べる。括弧形の定義は括弧なしで呼べない。
function 解析器:呼出し引数解析(名前, 呼出字句, 方式)
    local 型列 = {}
    local 引数値列 = {}
    local 字句引数 = {}
    local 接尾引数 = {}
    local function 個数誤り()
        型誤り(呼出字句, 名前 .. " expects " .. #方式.parametroj
            .. " argument(s)")
    end
    local function 一引数読み(i, 引数, 文終端で止める)
        if 引数.kind == "suffix" then
            local 字句 = self:現在字句()
            if 字句.text == "if" then
                local 断片 = {}
                local 深さ = 0
                while true do
                    local 断片字句 = self:現在字句()
                    if 断片字句.kind == "EOF" then
                        構文誤り(断片字句, "unterminated if fragment in suffix argument of "
                            .. 名前)
                    end
                    断片[#断片 + 1] = 断片字句
                    self:前進()
                    if 断片字句.text == "if" then
                        深さ = 深さ + 1
                    elseif 断片字句.text == "fi" then
                        深さ = 深さ - 1
                        if 深さ == 0 then
                            break
                        end
                    end
                end
                接尾引数[引数.nomo] = 断片
            elseif 字句.kind ~= "IDENT" and 字句.kind ~= "NUMBER" then
                不明送出(字句, "suffix argument of " .. 名前
                    .. " must be a static name")
            else
                接尾引数[引数.nomo] = 字句.text
                self:前進()
            end
        elseif 引数.kind == "text" then
            local 捕捉モード = 文終端で止める
            if not 文終端で止める and i == #方式.parametroj then
                捕捉モード = "最終引数"
            elseif 文終端で止める and i == #方式.parametroj then
                捕捉モード = "文末まで"
            end
            字句引数[引数.nomo] = self:捕捉字句のscantokens展開(
                self:字句捕捉(名前, 捕捉モード))
        elseif 文終端で止める then
            型列[i] = self:型付引数解析(引数.kind)
        else
            local 式結果 = self:式解析()
            型列[i] = 式結果.tipo
            引数値列[i] = 式結果.valoro
        end
    end
    if self:現在字句().kind == "LPAREN" then
        self:前進()
        for i, 引数 in ipairs(方式.parametroj) do
            if 方式.bare_start and i == 方式.bare_start then
                if self:現在字句().kind == "RPAREN" then
                    self:前進()
                end
                local 現在 = self:現在字句()
                if 現在.kind ~= "SEMICOLON" and 現在.kind ~= "EOF"
                        and 現在.text ~= "enddef"
                        and 現在.text ~= "else" and 現在.text ~= "fi"
                        and 現在.text ~= "endfor"
                        and 現在.text ~= "endgroup" then
                    一引数読み(i, 引数, 方式.bare_start ~= 1)
                elseif 引数.kind == "text" then
                    字句引数[引数.nomo] = {}
                elseif 引数.kind == "suffix" then
                    接尾引数[引数.nomo] = ""
                end
                if 方式.bare_start == 1
                        and self:現在字句().kind == "RPAREN" then
                    self:前進()
                end
                self.最後字句引数 = 字句引数
                self.最後接尾引数 = 接尾引数
                self.最後引数値列 = 引数値列
                return 型列, 字句引数, 接尾引数
            end
            if self:現在字句().kind == "RPAREN"
                    and self:次の次().kind ~= "LPAREN" then
                local 残り動的 = true
                for j = i, #方式.parametroj do
                    local 種類j = 方式.parametroj[j].kind
                    if 種類j ~= "suffix" and 種類j ~= "text" then
                        残り動的 = false
                        break
                    end
                end
                if 残り動的 then
                    for j = i, #方式.parametroj do
                        local 引数j = 方式.parametroj[j]
                        if 引数j.kind == "text" then
                            字句引数[引数j.nomo] = {}
                        else
                            接尾引数[引数j.nomo] = ""
                        end
                    end
                    self:前進()
                    self.最後字句引数 = 字句引数
                    self.最後接尾引数 = 接尾引数
                    self.最後引数値列 = 引数値列
                return 型列, 字句引数, 接尾引数
                end
            end
            if i > 1 then
                if self:現在字句().kind == "COMMA" then
                    self:前進()
                elseif self:現在字句().kind == "RPAREN"
                        and self:次の次().kind == "LPAREN" then
                    self:前進()
                    self:前進()
                else
                    個数誤り()
                end
            end
            if self:現在字句().kind == "RPAREN" and 引数.kind ~= "text" then
                個数誤り()
            end
            一引数読み(i, 引数, false)
        end
        if self:現在字句().kind == "COMMA" then
            個数誤り()
        end
        if #方式.parametroj > 0 then
            self:期待("RPAREN", "expected ')' after arguments of " .. 名前)
        elseif self:現在字句().kind == "RPAREN" then
            self:前進()
        end
        self.最後字句引数 = 字句引数
        self.最後接尾引数 = 接尾引数
        self.最後引数値列 = 引数値列
                return 型列, 字句引数, 接尾引数
    end
    if 方式.formo == "bare" and #方式.parametroj == 1 then
        一引数読み(1, 方式.parametroj[1], true)
        self.最後字句引数 = 字句引数
        self.最後接尾引数 = 接尾引数
        self.最後引数値列 = 引数値列
                return 型列, 字句引数, 接尾引数
    end
    if #方式.parametroj > 0 then
        if self.en_korpo then
            不明送出(呼出字句, "incomplete macro call " .. 名前
                .. " inside a macro body")
        end
        個数誤り()
    end
    self.最後字句引数 = 字句引数
    self.最後接尾引数 = 接尾引数
    self.最後引数値列 = 引数値列
                return 型列, 字句引数, 接尾引数
end

-- 本文の字句列へ実引数を代入して再解析する（有界な字句展開）。
-- suffix は名前の全体への置換だけを扱う（名前の途中への埋め込みは対象外）。
function 解析器:動的呼出し(名前, 呼出字句, 方式, 型列, 字句引数, 接尾引数, マクロ接尾辞)
    if self.dinamika_profundo >= 最大展開深 then
        不明送出(呼出字句, "macro expansion depth exceeded in call of " .. 名前)
    end
    local 新字句列 = {}
    local 本体字句列 = 方式.korpaj_jxetonoj
    local 位置 = 1
    while 位置 <= #本体字句列 do
        local 字句 = 本体字句列[位置]
        local 次字句 = 本体字句列[位置 + 1]
        if マクロ接尾辞 ~= nil and 字句.kind == "SYMBOL"
                and 字句.text == "@#" and 次字句
                and 次字句.kind == "IDENT"
                and 次字句.first == 字句.last + 1 then
            local 合成名 = マクロ接尾辞 ~= "" and (マクロ接尾辞 .. "." .. 次字句.text)
                or 次字句.text
            新字句列[#新字句列 + 1] = {
                kind = "IDENT",
                text = 合成名,
                line = 字句.line,
                column = 字句.column,
                first = 字句.first,
                last = 字句.last,
            }
            位置 = 位置 + 2
        elseif マクロ接尾辞 ~= nil and 字句.kind == "SYMBOL"
                and 字句.text == "@#" then
            if マクロ接尾辞 ~= "" then
                新字句列[#新字句列 + 1] = {
                    kind = "IDENT",
                    text = マクロ接尾辞,
                    line = 字句.line,
                    column = 字句.column,
                    first = 字句.first,
                    last = 字句.last,
                }
            end
            位置 = 位置 + 1
        elseif 字句.kind == "IDENT" and 次字句
                and 次字句.first == 字句.last + 1
                and type(接尾引数[次字句.text]) == "string" then
            新字句列[#新字句列 + 1] = {
                kind = "IDENT",
                text = 字句.text .. "." .. 接尾引数[次字句.text],
                line = 字句.line,
                column = 字句.column,
                first = 字句.first,
                last = 字句.last,
            }
            位置 = 位置 + 2
        elseif type(接尾引数[字句.text]) == "string" and 次字句
                and 次字句.kind == "IDENT"
                and 次字句.first == 字句.last + 1 then
            新字句列[#新字句列 + 1] = {
                kind = "IDENT",
                text = 接尾引数[字句.text] .. "." .. 次字句.text,
                line = 字句.line,
                column = 字句.column,
                first = 字句.first,
                last = 字句.last,
            }
            位置 = 位置 + 2
        elseif マクロ接尾辞 ~= nil and 字句.kind == "IDENT"
                and 次字句 and 次字句.kind == "SYMBOL"
                and 次字句.text == "@#"
                and 次字句.first == 字句.last + 1 then
            local 合成名 = 字句.text
                .. (マクロ接尾辞 ~= "" and ("." .. マクロ接尾辞) or "")
            新字句列[#新字句列 + 1] = {
                kind = "IDENT",
                text = 合成名,
                line = 字句.line,
                column = 字句.column,
                first = 字句.first,
                last = 字句.last,
            }
            位置 = 位置 + 2
        elseif 字句.kind == "IDENT" and (function()
                for 名前, 字句列2 in pairs(字句引数) do
                    if 字句.text:sub(1, #名前 + 1) == 名前 .. "."
                            and #字句.text > #名前 + 1 then
                        return 名前
                    end
                end
                for 名前, 値2 in pairs(接尾引数) do
                    if type(値2) == "string"
                            and 字句.text:sub(1, #名前 + 1) == 名前 .. "."
                            and #字句.text > #名前 + 1 then
                        return 名前
                    end
                end
                return nil
            end)() then
            local 前缀名 = nil
            local 前缀引数 = nil
            for 名前, 字句列2 in pairs(字句引数) do
                if 字句.text:sub(1, #名前 + 1) == 名前 .. "."
                        and #字句.text > #名前 + 1 then
                    前缀名 = 名前
                    前缀引数 = 字句列2
                end
            end
            local 合成基底 = nil
            if 前缀名 then
                if #前缀引数 == 1 and 前缀引数[1].kind == "IDENT" then
                    合成基底 = 前缀引数[1].text
                else
                    不明送出(字句, "dotted parameter " .. 字句.text
                        .. " requires a single-identifier argument")
                end
            else
                for 名前, 値2 in pairs(接尾引数) do
                    if type(値2) == "string"
                            and 字句.text:sub(1, #名前 + 1) == 名前 .. "."
                            and #字句.text > #名前 + 1 then
                        前缀名 = 名前
                        合成基底 = 値2
                    end
                end
            end
            新字句列[#新字句列 + 1] = {
                kind = "IDENT",
                text = 合成基底 .. 字句.text:sub(#前缀名 + 1),
                line = 字句.line, column = 字句.column,
                file = 字句.file, first = 字句.first, last = 字句.last,
            }
            位置 = 位置 + 1
        elseif 字句.kind == "IDENT" and 字句引数[字句.text] then
            for _, 置換字句 in ipairs(字句引数[字句.text]) do
                新字句列[#新字句列 + 1] = 置換字句
            end
            位置 = 位置 + 1
        elseif 接尾引数[字句.text] then
            local 代入値 = 接尾引数[字句.text]
            if type(代入値) == "table" then
                for _, 置換字句 in ipairs(代入値) do
                    新字句列[#新字句列 + 1] = 置換字句
                end
            else
                新字句列[#新字句列 + 1] = {
                    kind = "IDENT",
                    text = 代入値,
                    line = 字句.line,
                    column = 字句.column,
                    first = 字句.first,
                    last = 字句.last,
                }
            end
            位置 = 位置 + 1
        else
            新字句列[#新字句列 + 1] = 字句
            位置 = 位置 + 1
        end
    end
    local 終端字句 = { kind = "IDENT", text = "enddef", line = 呼出字句.line,
        column = 呼出字句.column, first = 0, last = 0 }
    新字句列[#新字句列 + 1] = 終端字句
    local 本体終了 = #新字句列
    新字句列[#新字句列 + 1] = { kind = "EOF", text = "", line = 呼出字句.line,
        column = 呼出字句.column, first = 0, last = 0 }

    local 保存字句列 = self.jxetonoj
    local 保存位置 = self.pozicio
    local 保存環境 = self.medio
    local 保存文字列値 = 表複製(self.文字列値)
    local 保存マクロ = self.makroj
    local 保存本体中 = self.en_korpo
    local 保存抑止 = self.sen_and
    local 保存定義抑止 = self.sen_def_profundo
    local 保存反復深 = self.ciklo_profundo
    local 保存exitif要否 = self.本体exitif要否
    self.本体exitif要否 = false
    local 保存forsuffixes深 = self.forsuffixes本体中
    self.forsuffixes本体中 = 0
    local 保存開き束縛 = 表複製(self.開き束縛)
    local 保存閉じ束縛 = 表複製(self.閉じ束縛)
    local 保存別名束縛 = 表複製(self.別名束縛)
    local 保存演算子束縛 = 表複製(self.演算子束縛)
    local 保存束縛世代 = self.束縛世代
    local 保存束縛変更記録 = 表複製(self.束縛変更記録)
    local 保存読み飛ばし = 表複製(self.読み飛ばし記号)
    self.jxetonoj = 新字句列
    self.pozicio = 1
    self.medio = 表複製(保存環境)
    for i, 引数 in ipairs(方式.parametroj) do
        if 型列[i] then
            self.medio[引数.nomo] = 型列[i]
        end
    end
    self.makroj = 表複製(保存マクロ)
    self.en_korpo = true
    local 保存動的本体中 = self.動的本体中
    self.動的本体中 = true
    self.dinamika_profundo = self.dinamika_profundo + 1
    local 成功, 結果 = pcall(function()
        if 方式.kind == "fragment" and 方式.fragmento ~= "draw-prefix" then
            self:断片本体解析(方式.fragmento, 本体終了)
            return "Void"
        end
        return self:本体解析(
            方式.kind == "vardef" or 方式.deferred_vardef, 本体終了)
    end)
    self.jxetonoj = 保存字句列
    self.pozicio = 保存位置
    local 引数名集合 = {}
    for _, 引数 in ipairs(方式.parametroj) do
        引数名集合[引数.nomo] = true
    end
    if 成功 then
        for 名前, 型値 in pairs(self.medio) do
            if 保存環境[名前] == nil and not 引数名集合[名前] then
                保存環境[名前] = 型値
            end
        end
        for 名前, 値字 in pairs(self.文字列値) do
            if 保存文字列値[名前] == nil and not 引数名集合[名前] then
                保存文字列値[名前] = 値字
            end
        end
    end
    self.medio = 保存環境
    self.文字列値 = 保存文字列値
    -- 再解析中の定義は残す（展開時の効果として永続化する）
    self.en_korpo = 保存本体中
    self.動的本体中 = 保存動的本体中
    self.sen_and = 保存抑止
    self.sen_def_profundo = 保存定義抑止
    self.ciklo_profundo = 保存反復深
    self.forsuffixes本体中 = 保存forsuffixes深
    self.開き束縛 = 保存開き束縛
    self.閉じ束縛 = 保存閉じ束縛
    self.別名束縛 = 保存別名束縛
    self.演算子束縛 = 保存演算子束縛
    self.束縛世代 = 保存束縛世代
    self.束縛変更記録 = 保存束縛変更記録
    self.読み飛ばし記号 = 保存読み飛ばし
    self.dinamika_profundo = self.dinamika_profundo - 1
    local 捕捉ループ要否 = self.本体exitif要否
    self.本体exitif要否 = 保存exitif要否
    if not 成功 then
        error(結果, 0)
    end
    if 捕捉ループ要否 and 保存反復深 == 0 then
        型誤り(呼出字句, 名前 .. " requires a loop context "
            .. "(its body contains exitif outside a loop)")
    end
    return 結果
end

-- input 文: ファイル名（文字列リテラルまたは裸名）を解決し、字句列へ差し込む。
-- 追従は check_file の既定。文字列式の変数など静的に決まらない名前は「不明」、
-- 読めないファイルは入出力エラー、循環は「不明」にする。
function 解析器:入力解析()
    local 字句 = self:前進() -- input
    if self.en_korpo then
        不明送出(字句, "input inside a macro or fragment body is outside "
            .. "the checked subset")
    end
    if self.forsuffixes本体中 > 0 then
        不明送出(字句, "input inside a forsuffixes body is outside "
            .. "the checked subset")
    end
    if not self.追従入力 or not self.基底ディレクトリ then
        不明送出(字句, "input statement is not followed in this check "
            .. "(no base directory)")
    end
    if self.入力数 >= 32 then
        不明送出(字句, "too many followed input files (limit 32)")
    end
    local ファイル名
    local 名前字句 = self:現在字句()
    if 名前字句.kind == "STRING" then
        self:前進()
        ファイル名 = 名前字句.text:sub(2, -2):gsub('""', '"')
    elseif 名前字句.kind == "IDENT" then
        self:前進()
        ファイル名 = 名前字句.text
        if not ファイル名:match("%.mp$") then
            ファイル名 = ファイル名 .. ".mp"
        end
    else
        不明送出(名前字句,
            "input filename must be a string literal or a bare name")
    end
    self:任意文終端()
    local 候補列 = {}
    if ファイル名:sub(1, 1) == "/" then
        候補列[1] = ファイル名
    else
        候補列[1] = self.基底ディレクトリ .. "/" .. ファイル名
    end
    if not ファイル名:match("%.mp$") then
        候補列[#候補列 + 1] = 候補列[1] .. ".mp"
    end
    local 内容 = nil
    local 解決パス = nil
    for _, 候補 in ipairs(候補列) do
        local 扱い = io.open(候補, "rb")
        if 扱い then
            内容 = 扱い:read("*a") or ""
            扱い:close()
            解決パス = 候補
            break
        end
    end
    if 内容 == nil then
        error({
            modulo = true,
            verdict = "io-error",
            kind = "io error",
            token = 字句,
            message = "cannot open input file " .. ファイル名,
        }, 0)
    end
    -- 再入力は許容する（循環は総数上限で止まる）
    self.入力訪問済み[解決パス] = true
    self.入力数 = self.入力数 + 1
    local 字句器実例 = 字句器.new(内容)
    local 挿入字句列 = {}
    while true do
        local 挿入字句 = 字句器実例:次字句()
        if 挿入字句.kind == "EOF" then
            break
        end
        挿入字句.file = 解決パス
        挿入字句列[#挿入字句列 + 1] = 挿入字句
    end
    for i = #挿入字句列, 1, -1 do
        table.insert(self.jxetonoj, self.pozicio, 挿入字句列[i])
    end
end

function 解析器:方式を検索(名前)
    local 方式 = self.makroj[名前]
    if 方式 then
        return 方式, nil
    end
    local 基底, 接尾 = 名前:match("^([^.]+)%.(.*)$")
    if 基底 then
        方式 = self.makroj[基底 .. "@#"]
        if 方式 then
            return 方式, 接尾
        end
    end
    方式 = self.makroj[名前 .. "@#"]
    if 方式 then
        return 方式, ""
    end
    return nil, nil
end

function 解析器:文呼出し解析()
    local 字句 = self:前進() -- macro name
    local 方式, マクロ接尾辞 = self:方式を検索(字句.text)
    if 方式 and 方式.kind == "fragment" then
        断片合成("stmt", 方式, 字句, 字句.text)
    end
    if 方式 and 方式.havas_dinamikan then
        local 型列, 字句引数, 接尾引数 = self:呼出し引数解析(
            字句.text, 字句, 方式)
        self:動的呼出し(字句.text, 字句, 方式, 型列, 字句引数, 接尾引数,
            マクロ接尾辞)
        self:文終端期待()
        return
    end
    local 引数型列 = self:呼出し引数解析(字句.text, 字句, 方式)
    self:呼出し照合(字句.text, 字句, 引数型列)
    if 方式 and 方式.korpaj_jxetonoj and not 方式.havas_dinamikan then
        self:マクロを静的評価(字句.text, 方式,
            self.最後引数値列 or {}, self.最後字句引数 or {})
    end
    self:文終端期待()
end

local 定義開始語表 = {
    def = true, vardef = true, primarydef = true,
    secondarydef = true, tertiarydef = true,
}

local 引数種別表 = {
    expr = true, text = true, suffix = true,
    primary = true, secondary = true, tertiary = true,
}

-- 括弧の深さ0で `;` が `enddef` より前に現れるかで、文か最終式かを決める。
local 文開始語表 = {
    draw = true, fill = true, drawarrow = true, def = true, vardef = true,
    ["if"] = true, ["for"] = true, forever = true, forsuffixes = true,
    begingroup = true, save = true, exitif = true, exitunless = true,
    interim = true,
}

function 解析器:最終式判定(本体終了)
    local 最初 = self.jxetonoj[self.pozicio]
    if 最初 and 最初.kind == "IDENT" then
        if 文開始語表[最初.text] then
            return false
        end
        local 次字句2 = self.jxetonoj[self.pozicio + 1]
        if self.deklar_tipoj[最初.text] and 次字句2
                and 次字句2.kind == "IDENT" then
            return false
        end
        if 次字句2 and 次字句2.kind == "ASSIGN" then
            return false
        end
        local 方式 = self.makroj[最初.text]
        if 方式 and 方式.kind == "def" then
            return false
        end
    end
    local 深さ = 0
    for i = self.pozicio, 本体終了 - 1 do
        local 種類 = self.jxetonoj[i].kind
        if 種類 == "LPAREN" or 種類 == "LBRACKET" or 種類 == "LBRACE" then
            深さ = 深さ + 1
        elseif 種類 == "RPAREN" or 種類 == "RBRACKET" or 種類 == "RBRACE" then
            深さ = 深さ - 1
        elseif 深さ == 0 and 種類 == "SEMICOLON" then
            return false
        end
    end
    return true
end

-- 字句の挿入でずれた本体終了位置を、実トークンから再探索する。
function 解析器:現在の本体終了(数値終了, 終端語)
    終端語 = 終端語 or "enddef"
    if self.jxetonoj[数値終了]
            and self.jxetonoj[数値終了].text == 終端語 then
        return 数値終了
    end
    for i = 数値終了, #self.jxetonoj do
        if self.jxetonoj[i].text == 終端語 then
            return i
        end
    end
    return 数値終了
end

-- 対応する fi の直後が本体の終わりなら、式 if として最終式にできる。
function 解析器:末尾のif式か(本体終了)
    local 深さ = 0
    for i = self.pozicio + 1, 本体終了 do
        local 対象 = self.jxetonoj[i]
        if not 対象 then
            return false
        end
        if 対象.text == "if" then
            深さ = 深さ + 1
        elseif 対象.text == "fi" then
            if 深さ == 0 then
                local 次 = self.jxetonoj[i + 1]
                if not (次 == nil or 次.text == "enddef" or i + 1 > 本体終了
                        or 次.kind ~= "SEMICOLON") then
                    return false
                end
                -- 分岐内に代入があれば文形式の if として扱う
                local 括弧深 = 0
                for j = self.pozicio + 1, i - 1 do
                    local 中 = self.jxetonoj[j]
                    if 中.kind == "LPAREN" or 中.kind == "LBRACKET"
                            or 中.kind == "LBRACE" then
                        括弧深 = 括弧深 + 1
                    elseif 中.kind == "RPAREN" or 中.kind == "RBRACKET"
                            or 中.kind == "RBRACE" then
                        括弧深 = 括弧深 - 1
                    elseif 括弧深 == 0 and 中.kind == "ASSIGN" then
                        return false
                    end
                end
                return true
            end
            深さ = 深さ - 1
        end
    end
    return false
end

function 解析器:本体解析(vardefか, 本体終了)
    local 結果型 = nil
    while true do
        本体終了 = self:現在の本体終了(本体終了)
        if self.pozicio >= 本体終了 then
            break
        end
        if self:現在字句().text == "enddef" then
            break
        end
        if self:現在字句().text == "begingroup" then
            local 群結果 = self:群解析(true)
            if self.pozicio >= 本体終了 then
                結果型 = 群結果
                break
            end
        elseif self:現在字句().text == "if" and self:末尾のif式か(本体終了) then
            local 最終式 = self:式解析()
            結果型 = 最終式.tipo
            break
        elseif self:最終式判定(本体終了) then
            local 最終式 = self:式解析()
            結果型 = 最終式.tipo
            break
        end
        self:文解析()
    end
    if vardefか then
        return 結果型 or "Void"
    end
    return 結果型 or "Void"
end


function 解析器:終端探索(本体開始)
    local 深さ = 0
    for i = 本体開始, #self.jxetonoj - 1 do
        local 字句 = self.jxetonoj[i]
        if 字句.kind == "IDENT" then
            if 定義開始語表[字句.text] then
                深さ = 深さ + 1
            elseif 字句.text == "enddef" then
                if 深さ == 0 then
                    return i
                end
                深さ = 深さ - 1
            end
        end
    end
    return nil
end

-- primarydef / secondarydef / tertiarydef（中置演算子定義）を解析する。
-- 本体は式1つとしてシンボリックに推論する。空の本体は両辺を捨てる演算子。
function 解析器:演算子定義解析(種類語)
    local 開始字句 = self:前進() -- primarydef / secondarydef / tertiarydef
    local 段 = 種類語 == "primarydef" and "primary"
        or 種類語 == "secondarydef" and "secondary" or "tertiary"
    local function 演算子引数()
        local 種類 = "expr"
        local 名前字句 = self:現在字句()
        if 名前字句.kind ~= "IDENT" then
            構文誤り(名前字句, "expected operand name in "
                .. 種類語 .. " definition")
        end
        self:前進()
        return { nomo = 名前字句.text, token = 名前字句, kind = 種類 }
    end
    local 左引数 = 演算子引数()
    local 演算子字句 = self:現在字句()
    if 演算子字句.kind ~= "IDENT" and 演算子字句.kind ~= "SYMBOL"
            and 演算子字句.kind ~= "PATHJOIN"
            and 演算子字句.kind ~= "EQUALS" then
        構文誤り(演算子字句, "expected infix operator name in "
            .. 種類語 .. " definition")
    end
    self:前進()
    local 演算子名 = 演算子字句.text
    if 演算子名:match("[0-9]") then
        構文誤り(演算子字句, "operator name must be a symbolic token "
            .. "without digits, got " .. 演算子名)
    end
    local 右引数 = 演算子引数()
    if self:現在字句().kind ~= "EQUALS" then
        構文誤り(self:現在字句(), "expected '=' in " .. 種類語 .. " definition")
    end
    self:前進()
    if self.medio[演算子名] then
        型誤り(演算子字句, 演算子名
            .. " is already declared as a variable, cannot define it as an operator")
    end
    if self.enkonstruitaj_valoroj[演算子名] then
        型誤り(演算子字句, 演算子名
            .. " is a built-in value name, cannot define it as an operator")
    end
    local 本体開始 = self.pozicio
    local 本体終了 = self:終端探索(本体開始)
    if not 本体終了 then
        構文誤り(self.jxetonoj[#self.jxetonoj],
            "missing enddef for operator definition of " .. 演算子名)
    end
    local 引数列 = { 左引数, 右引数 }
    local 解集合
    if 本体開始 >= 本体終了 then
        解集合 = { { parametroj = {}, rezulto = "Void" } }
    else
        local 保存位置 = self.pozicio
        local 保存環境 = self.medio
        local 保存文字列値 = 表複製(self.文字列値)
        local 保存マクロ = self.makroj
        local 保存本体中 = self.en_korpo
        local 保存抑止 = self.sen_and
        local 保存定義抑止 = self.sen_def_profundo
        local 保存反復深 = self.ciklo_profundo
        local 保存展開深 = self.dinamika_profundo
        local 保存exitif要否 = self.本体exitif要否
        local 保存forsuffixes深 = self.forsuffixes本体中
        self.forsuffixes本体中 = 0
        self.本体exitif要否 = false
        local 保存開き束縛 = 表複製(self.開き束縛)
        local 保存閉じ束縛 = 表複製(self.閉じ束縛)
        local 保存別名束縛 = 表複製(self.別名束縛)
        local 保存演算子束縛 = 表複製(self.演算子束縛)
        local 保存束縛世代 = self.束縛世代
        local 保存束縛変更記録 = 表複製(self.束縛変更記録)
        local 保存読み飛ばし = 表複製(self.読み飛ばし記号)
        self.制約 = {}
        self.medio = 表複製(保存環境)
        for i, 引数 in ipairs(引数列) do
            self.medio[引数.nomo] = { sym = "var", index = i }
        end
        self.makroj = 表複製(保存マクロ)
        self.en_korpo = true
        self.pozicio = 本体開始
        local 成功, 結果 = pcall(function()
            return self:本体解析(true, 本体終了)
        end)
        local 制約表 = self.制約
        self.制約 = {}
        self.pozicio = 保存位置
        self.medio = 保存環境
        self.文字列値 = 保存文字列値
        self.makroj = 保存マクロ
        self.en_korpo = 保存本体中
        self.sen_and = 保存抑止
        self.sen_def_profundo = 保存定義抑止
        self.ciklo_profundo = 保存反復深
        self.forsuffixes本体中 = 保存forsuffixes深
        self.dinamika_profundo = 保存展開深
        local ループ要否 = self.本体exitif要否
        self.本体exitif要否 = 保存exitif要否
        self.開き束縛 = 保存開き束縛
        self.閉じ束縛 = 保存閉じ束縛
        self.別名束縛 = 保存別名束縛
        self.演算子束縛 = 保存演算子束縛
        self.束縛世代 = 保存束縛世代
        self.束縛変更記録 = 保存束縛変更記録
        self.読み飛ばし記号 = 保存読み飛ばし
        if not 成功 then
            if type(結果) == "table" and 結果.modulo
                    and 結果.verdict == "unknown" then
                local 本体字句列 = {}
                for i = 本体開始, 本体終了 - 1 do
                    本体字句列[#本体字句列 + 1] = self.jxetonoj[i]
                end
                self.pozicio = self:現在の本体終了(本体終了)
                self:前進() -- enddef
                self.makroj[演算子名] = {
                    kind = "infix-operator",
                    nivelo = 段,
                    parametroj = 引数列,
                    formo = "infix",
                    havas_dinamikan = true,
                    deferred = true,
                    deferred_vardef = true,
                    korpaj_jxetonoj = 本体字句列,
                    token = 演算子字句,
                }
                self:任意文終端()
                return
            end
            if type(結果) == "table" and 結果.modulo then
                型誤り(結果.token or 開始字句,
                    "in definition of " .. 演算子名 .. ": " .. 結果.message)
            end
            不明送出(開始字句, "in definition of " .. 演算子名
                .. ": cannot check the body: " .. tostring(結果))
        end
        self.制約 = 制約表
        解集合 = self:制約を解く(#引数列, 結果, nil)
        self.制約 = {}
        if not 解集合 then
            不明送出(演算子字句, "in definition of " .. 演算子名
                .. ": inference exceeded the limit of "
                .. 最大推論試行数 .. " solutions")
        end
        if #解集合 == 0 then
            型誤り(演算子字句, "in definition of " .. 演算子名
                .. ": no assignment of parameter types satisfies the body")
        end
    end
    self.pozicio = self:現在の本体終了(本体終了)
    self:前進() -- enddef
    local 演算子本体字句列 = {}
    for i = 本体開始, 本体終了 - 1 do
        演算子本体字句列[#演算子本体字句列 + 1] = self.jxetonoj[i]
    end
    self.makroj[演算子名] = {
        kind = "infix-operator",
        nivelo = 段,
        parametroj = 引数列,
        formo = "infix",
        solvoj = 解集合,
        生成 = self.束縛世代,
        korpaj_jxetonoj = 演算子本体字句列,
        token = 演算子字句,
    }
    do
        local 依存名 = {}
        for _, 本体字句 in ipairs(演算子本体字句列) do
            if 本体字句.kind == "IDENT" then
                依存名[本体字句.text] = true
                local 数字位置 = 本体字句.text:find("%d")
                if 数字位置 and 数字位置 > 1 then
                    依存名[本体字句.text:sub(1, 数字位置 - 1)] = true
                end
                local 子方式 = self.makroj[本体字句.text]
                if 子方式 and 子方式 ~= self.makroj[演算子名]
                        and 子方式.依存名 then
                    for 依存子名 in pairs(子方式.依存名) do
                        依存名[依存子名] = true
                    end
                end
            end
        end
        self.makroj[演算子名].依存名 = 依存名
    end
    self.演算子束縛[演算子名] = nil
    self:束縛変更を記録(演算子名)
    if ループ要否 then
        self.makroj[演算子名].要ループ = true
    end
    self:任意文終端()
end

-- def / vardef を解析し、本体から引数型と結果型の関係を求めて登録する。
-- 本体はシンボリック型で1回だけ解析して制約を集め、解く（§9）。
-- 型関係は「引数型の組 -> 結果型」の解の集合として表す。上限
-- （引数6つ・解1000件）を超えた定義と、再帰・前方参照など
-- 判定できない定義は「不明」になる。
function 解析器:定義解析(vardefか)
    local 開始字句 = self:前進() -- def / vardef
    local 名前字句 = self:現在字句()
    if 名前字句.kind ~= "IDENT" and 名前字句.kind ~= "SYMBOL"
            and 名前字句.kind ~= "PATHJOIN" then
        構文誤り(名前字句, "expected macro name after " .. 開始字句.text)
    end
    self:前進()
    local 名前 = 名前字句.text
    local 接尾辞パラメータ = false
    if self:現在字句().kind == "SYMBOL" and self:現在字句().text == "@#" then
        self:前進()
        接尾辞パラメータ = true
        名前 = 名前 .. "@#"
    end

    -- 引数リストの文法（MPLIB 対照で確認済み）:
    --  - 括弧形: `(kind name, ...)` のグループを繰り返せる。kind は
    --    expr/suffix/text のみで、先頭の1回だけが後続の引数全部に掛かる。
    --    `(expr a, expr b)` は構文エラー（2回目の expr は名前として読まれる）。
    --    primary/secondary/tertiary は括弧の中では種類として読まれない。
    --  - 裸形: `kind name` の単独引数1つのみ。kind は全種別を使える。
    local 引数列 = {}
    local 引数形 = "none"
    local 裸開始 = nil
    while true do
        if self:現在字句().kind == "LPAREN" then
            if 引数形 == "bare" then
                break
            end
            引数形 = "groups"
            self:前進()
            local 群種類 = "expr"
            local 種類字句 = self:現在字句()
            if 種類字句.kind == "IDENT"
                    and (種類字句.text == "expr" or 種類字句.text == "suffix"
                        or 種類字句.text == "text") then
                群種類 = 種類字句.text
                self:前進()
            end
            while self:現在字句().kind ~= "RPAREN" do
                if self:現在字句().kind == "EOF" then
                    構文誤り(self:現在字句(),
                        "unterminated parameter list of " .. 名前)
                end
                local 引数字句 = self:現在字句()
                if 引数字句.kind ~= "IDENT" and 引数字句.kind ~= "SYMBOL" then
                    構文誤り(引数字句,
                        "expected parameter name in definition of " .. 名前)
                end
                self:前進()
                引数列[#引数列 + 1] = { nomo = 引数字句.text,
                    token = 引数字句, kind = 群種類 }
                if self:現在字句().kind == "COMMA" then
                    self:前進()
                elseif self:現在字句().kind ~= "RPAREN" then
                    構文誤り(self:現在字句(),
                        "expected ',' or ')' in parameter list of " .. 名前)
                end
            end
            self:前進() -- )
        elseif self:現在字句().kind == "IDENT"
                and 引数種別表[self:現在字句().text]
                and (self:次の次().kind == "IDENT"
                    or self:次の次().kind == "SYMBOL")
                and 裸開始 == nil then
            裸開始 = #引数列 + 1
            if 引数形 == "none" then
                引数形 = "bare"
            elseif 引数形 == "groups" then
                引数形 = "mixed"
            end
            local 種類 = self:前進().text
            local 引数字句 = self:前進() -- name
            引数列[#引数列 + 1] = { nomo = 引数字句.text, token = 引数字句,
                kind = 種類 }
            if 引数形 == "bare" then
                break
            end
        else
            break
        end
    end

    if self:現在字句().kind == "EQUALS" then
        self:前進()
    end

    if self.medio[名前] then
        型誤り(名前字句, 名前 .. " is already declared as a variable, "
            .. "cannot define it as a macro")
    end
    if self.enkonstruitaj_valoroj[名前] then
        型誤り(名前字句, 名前
            .. " is a built-in value name, cannot define it as a macro")
    end
    local 動的あり = false
    for _, 引数 in ipairs(引数列) do
        if 引数.kind == "suffix" or 引数.kind == "text" then
            動的あり = true
        end
    end
    local 引数上限 = 動的あり and 6 or 最大推論引数
    if #引数列 > 引数上限 then
        不明送出(名前字句, "definition of " .. 名前 .. " has " .. #引数列
            .. " parameters, exceeding the limit of " .. 引数上限)
    end

    local 本体開始 = self.pozicio
    local 本体終了 = self:終端探索(本体開始)
    if not 本体終了 then
        構文誤り(self.jxetonoj[#self.jxetonoj],
            "missing enddef for definition of " .. 名前)
    end
    -- 再定義は呼出し側の依存にも影響するので世代を進める
    self:束縛変更を記録(名前)

    local 断片種類 = self:断片分類(本体開始, 本体終了)

    if 動的あり then
        if 断片種類 and 断片種類 ~= "draw-prefix" then
            不明送出(名前字句, "fragment macro " .. 名前
                .. " with suffix/text parameters is outside the checked subset")
        end
        local 本体字句列 = {}
        for i = 本体開始, 本体終了 - 1 do
            本体字句列[#本体字句列 + 1] = self.jxetonoj[i]
        end
        self.makroj[名前] = {
            kind = 断片種類 and "fragment" or (vardefか and "vardef" or "def"),
            fragmento = 断片種類,
            de = 断片種類 and "stmt" or nil,
            al = 断片種類 and "draw-target" or nil,
            parametroj = 引数列,
            formo = 引数形,
            bare_start = 裸開始,
            havas_dinamikan = true,
            korpaj_jxetonoj = 本体字句列,
            token = 名前字句,
        }
        self.pozicio = self:現在の本体終了(本体終了)
        self:前進() -- enddef
        self:任意文終端()
        return
    end

    if 名前字句.kind ~= "IDENT" then
        if #引数列 > 0 then
            不明送出(名前字句, "symbol-named macro " .. 名前
                .. " with parameters is outside the checked subset")
        end
        local 本体字句列 = {}
        for i = 本体開始, 本体終了 - 1 do
            本体字句列[#本体字句列 + 1] = self.jxetonoj[i]
        end
        self.makroj[名前] = {
            kind = "token-fragment",
            parametroj = 引数列,
            formo = 引数形,
            bare_start = 裸開始,
            solvoj = { { parametroj = {}, rezulto = "Fragment" } },
            korpaj_jxetonoj = 本体字句列,
            token = 名前字句,
        }
        self.pozicio = self:現在の本体終了(本体終了)
        self:前進() -- enddef
        self:任意文終端()
        return
    end

    if 接尾辞パラメータ then
        local 本体字句列 = {}
        for i = 本体開始, 本体終了 - 1 do
            本体字句列[#本体字句列 + 1] = self.jxetonoj[i]
        end
        self.makroj[名前] = {
            kind = vardefか and "vardef" or "def",
            parametroj = 引数列,
            formo = 引数形,
            bare_start = 裸開始,
            havas_dinamikan = true,
            suffix_param = true,
            korpaj_jxetonoj = 本体字句列,
            token = 名前字句,
        }
        self.pozicio = 本体終了
        self:前進() -- enddef
        self:任意文終端()
        return
    end

    if 断片種類 == "keyword-fragment" then
        if #引数列 > 0 then
            不明送出(名前字句, "keyword fragment " .. 名前
                .. " with parameters is outside the checked subset")
        end
        local 本体字句列 = {}
        for i = 本体開始, 本体終了 - 1 do
            本体字句列[#本体字句列 + 1] = self.jxetonoj[i]
        end
        self.makroj[名前] = {
            kind = "keyword-fragment",
            parametroj = 引数列,
            formo = 引数形,
            bare_start = 裸開始,
            solvoj = { { parametroj = {}, rezulto = "Fragment" } },
            korpaj_jxetonoj = 本体字句列,
            token = 名前字句,
        }
        self.pozicio = self:現在の本体終了(本体終了)
        self:前進() -- enddef
        self:任意文終端()
        return
    end

    -- 制約推論: 本体を1回だけシンボリック型で解析し、制約を解く。
    local 保存位置 = self.pozicio
    local 保存環境 = self.medio
    local 保存文字列値 = 表複製(self.文字列値)
    local 保存マクロ = self.makroj
    local 保存本体中 = self.en_korpo
    local 保存抑止 = self.sen_and
    local 保存定義抑止 = self.sen_def_profundo
    local 保存反復深 = self.ciklo_profundo
    local 保存展開深 = self.dinamika_profundo
    local 保存exitif要否 = self.本体exitif要否
    local 保存forsuffixes深 = self.forsuffixes本体中
    self.forsuffixes本体中 = 0
    self.本体exitif要否 = false
    local 保存開き束縛 = 表複製(self.開き束縛)
    local 保存閉じ束縛 = 表複製(self.閉じ束縛)
    local 保存別名束縛 = 表複製(self.別名束縛)
    local 保存演算子束縛 = 表複製(self.演算子束縛)
    local 保存束縛世代 = self.束縛世代
    local 保存束縛変更記録 = 表複製(self.束縛変更記録)
    local 保存読み飛ばし = 表複製(self.読み飛ばし記号)
    self.制約 = {}
    self.medio = 表複製(保存環境)
    for i, 引数 in ipairs(引数列) do
        self.medio[引数.nomo] = { sym = "var", index = i }
    end
    self.makroj = 表複製(保存マクロ)
    self.en_korpo = true
    self.pozicio = 本体開始
    local 成功, 結果 = pcall(function()
        if 断片種類 then
            return self:断片本体解析(断片種類, 本体終了)
        end
        return self:本体解析(vardefか, 本体終了)
    end)
    local 制約表 = self.制約
    self.制約 = {}
    local 局所宣言 = {}
    for 名前, 型値 in pairs(self.medio) do
        if 保存環境[名前] == nil and type(型値) == "string" then
            local 是引数 = false
            for _, 引数 in ipairs(引数列) do
                if 引数.nomo == 名前 then
                    是引数 = true
                end
            end
            if not 是引数 then
                局所宣言[名前] = 型値
            end
        end
    end
    self.pozicio = 保存位置
    self.medio = 保存環境
    self.文字列値 = 保存文字列値
    self.makroj = 保存マクロ
    self.en_korpo = 保存本体中
    self.sen_and = 保存抑止
    self.sen_def_profundo = 保存定義抑止
    self.ciklo_profundo = 保存反復深
    self.forsuffixes本体中 = 保存forsuffixes深
    self.dinamika_profundo = 保存展開深
    local ループ要否 = self.本体exitif要否
    self.本体exitif要否 = 保存exitif要否
    self.開き束縛 = 保存開き束縛
    self.閉じ束縛 = 保存閉じ束縛
    self.別名束縛 = 保存別名束縛
    self.演算子束縛 = 保存演算子束縛
    self.束縛世代 = 保存束縛世代
    self.束縛変更記録 = 保存束縛変更記録
    self.読み飛ばし記号 = 保存読み飛ばし
    if not 成功 then
        if type(結果) == "table" and 結果.modulo
                and 結果.verdict == "unknown" then
            -- 前方参照など定義時点で判定できない本体は、呼出し時に検査する
            local 本体字句列 = {}
            for i = 本体開始, 本体終了 - 1 do
                本体字句列[#本体字句列 + 1] = self.jxetonoj[i]
            end
            if 断片種類 then
                local 遅延状態表 = {
                    ["draw-modifier"] = { de = "draw-mods", al = "draw-mods" },
                    ["path-join"] = { de = "path-value", al = "path-value" },
                    ["transform"] = { de = "value", al = "value" },
                    ["unary"] = { de = "prefix", al = "prefix-op" },
                    ["direction"] = { de = "path-value", al = "path-value" },
                    ["statement-end"] = { de = "stmt-unfinished", al = "stmt" },
                    ["draw-prefix"] = {
                        de = "stmt",
                        al = (#本体字句列 > 1) and "draw-mods" or "draw-target",
                    },
                }
                local 遅延状態 = 遅延状態表[断片種類]
                self.makroj[名前] = {
                    kind = "fragment",
                    fragmento = 断片種類,
                    de = 遅延状態.de,
                    al = 遅延状態.al,
                    desegna_komando = 本体字句列[1] and 本体字句列[1].text
                        or nil,
                    parametroj = 引数列,
                    formo = 引数形,
            bare_start = 裸開始,
                    havas_dinamikan = true,
                    deferred = true,
                    korpaj_jxetonoj = 本体字句列,
                    token = 名前字句,
                }
            else
                self.makroj[名前] = {
                    kind = vardefか and "vardef" or "def",
                    parametroj = 引数列,
                    formo = 引数形,
            bare_start = 裸開始,
                    havas_dinamikan = true,
                    deferred = true,
                    korpaj_jxetonoj = 本体字句列,
                    token = 名前字句,
                }
            end
            self.pozicio = self:現在の本体終了(本体終了)
            self:前進() -- enddef
            self:任意文終端()
            return
        end
        if type(結果) == "table" and 結果.modulo then
            if 結果.verdict == "unknown" then
                不明送出(結果.token or 開始字句,
                    "in definition of " .. 名前 .. ": " .. 結果.message)
            end
            型誤り(結果.token or 開始字句,
                "in definition of " .. 名前 .. ": " .. 結果.message)
        end
        不明送出(開始字句, "in definition of " .. 名前
            .. ": cannot check the body: " .. tostring(結果))
    end
    local 断片情報 = nil
    local 結果節 = 結果
    local 固定対象節 = nil
    if 断片種類 then
        断片情報 = 結果
        結果節 = "Fragment"
        if 断片種類 == "draw-prefix" and 断片情報
                and 断片情報.fiksa_celtipo ~= nil then
            固定対象節 = 断片情報.fiksa_celtipo
        end
    end
    self.制約 = 制約表
    local 解集合 = self:制約を解く(#引数列, 結果節, 固定対象節)
    self.制約 = {}
    self.pozicio = self:現在の本体終了(本体終了)
    self:前進() -- enddef
    if not 解集合 then
        不明送出(名前字句, "in definition of " .. 名前
            .. ": inference exceeded the limit of " .. 最大推論試行数 .. " solutions")
    end
    if #解集合 == 0 then
        型誤り(名前字句, "in definition of " .. 名前
            .. ": no assignment of parameter types satisfies the body")
    end
    local 共通固定対象 = nil
    if 断片種類 == "draw-prefix" and 断片情報
            and 断片情報.fiksa_celtipo ~= nil then
        共通固定対象 = 解集合[1].fiksa_celtipo
        for _, 解 in ipairs(解集合) do
            if 解.fiksa_celtipo ~= 共通固定対象 then
                共通固定対象 = nil
                break
            end
        end
    end


    local 本体字句列保持 = {}
    for i = 本体開始, 本体終了 - 1 do
        本体字句列保持[#本体字句列保持 + 1] = self.jxetonoj[i]
    end
    if 断片種類 then
        local 断片状態表 = {
            ["draw-modifier"] = { de = "draw-mods", al = "draw-mods" },
            ["path-join"] = { de = "path-value", al = "path-value" },
            ["transform"] = { de = "value", al = "value" },
            ["unary"] = { de = "prefix", al = "prefix-op" },
            ["direction"] = { de = "path-value", al = "path-value" },
            ["statement-end"] = { de = "stmt-unfinished", al = "stmt" },
            ["draw-prefix"] = {
                de = "stmt",
                al = (断片情報 and 断片情報.fiksa_celtipo)
                    and "draw-mods" or "draw-target",
            },
        }
        local 状態表 = 断片状態表[断片種類]
        self.makroj[名前] = {
            kind = "fragment",
            fragmento = 断片種類,
            de = 状態表.de,
            al = 状態表.al,
            fragmenta_operatoro = 断片情報 and 断片情報.op or nil,
            operatoroj = 断片情報 and 断片情報.operatoroj or nil,
            desegna_komando = 断片情報 and 断片情報.command or nil,
            fiksa_celtipo = 共通固定対象,
            havas_fiksitan_celon = 断片情報
                and 断片情報.fiksa_celtipo ~= nil or false,
            parametroj = 引数列,
            formo = 引数形,
            bare_start = 裸開始,
            korpaj_deklaroj = 局所宣言,
            solvoj = 解集合,
            korpaj_jxetonoj = 本体字句列保持,
            token = 名前字句,
        }
    else
        self.makroj[名前] = {
            kind = vardefか and "vardef" or "def",
            parametroj = 引数列,
            formo = 引数形,
            bare_start = 裸開始,
            korpaj_deklaroj = 局所宣言,
            solvoj = 解集合,
            korpaj_jxetonoj = 本体字句列保持,
            token = 名前字句,
        }
    end
    self.makroj[名前].生成 = self.束縛世代
    do
        local 依存名 = {}
        for _, 本体字句 in ipairs(本体字句列保持) do
            if 本体字句.kind == "IDENT" then
                依存名[本体字句.text] = true
                -- 束縛で切り分けられうる接頭辞も依存に含める（plus5 の plus 等）
                local 数字位置 = 本体字句.text:find("%d")
                if 数字位置 and 数字位置 > 1 then
                    依存名[本体字句.text:sub(1, 数字位置 - 1)] = true
                end
                local 点位置 = nil
                for 点 in 本体字句.text:gmatch("()%.") do
                    点位置 = 点
                end
                if 点位置 then
                    local 成分 = 本体字句.text:sub(点位置 + 1)
                    local 成分名 = 成分:match("^[^0-9]*")
                    if 成分名 ~= "" then
                        依存名[成分名] = true
                    end
                end
                local 子方式 = self.makroj[本体字句.text]
                if 子方式 and 子方式 ~= self.makroj[名前]
                        and 子方式.依存名 then
                    for 依存子名 in pairs(子方式.依存名) do
                        依存名[依存子名] = true
                    end
                end
            end
        end
        self.makroj[名前].依存名 = 依存名
    end
    if ループ要否 then
        self.makroj[名前].要ループ = true
    end
    self:任意文終端()
end

local 暗黙乗算不可語 = {
    enddef = true, ["else"] = true, ["elseif"] = true, fi = true,
    endfor = true, endgroup = true, ["until"] = true, step = true,
    of = true, reverse = true, ["and"] = true, ["or"] = true,
    ["not"] = true, begingroup = true, def = true, vardef = true,
}


-- 描画修飾句1項目を解析する（draw 本体と断片マクロ本体で共有する）。
function 解析器:修飾解析()
    local 修飾字句 = self:前進()
    local 修飾 = 修飾字句.text
    if 修飾 == "withpen" then
        local 筆式 = self:変換解析()
        if 型はシンボル(筆式.tipo) then
            self:制約追加({ sym = "require", ty = 筆式.tipo, allowed = { "Pen" } })
        elseif 筆式.tipo ~= "Pen" then
            型誤り(修飾字句, "withpen requires Pen, got "
                .. 筆式.tipo)
        end
    elseif 修飾 == "withcolor" then
        local 色式 = self:変換解析()
        if 型はシンボル(色式.tipo) then
            self:制約追加({ sym = "require", ty = 色式.tipo,
                allowed = { "Color", "CmykColor" } })
        elseif 色式.tipo ~= "Color" and 色式.tipo ~= "CmykColor" then
            型誤り(修飾字句, "withcolor requires Color, got "
                .. 色式.tipo)
        end
    elseif 修飾 == "withopacity" then
        if self:現在字句().kind == "LPAREN" then
            self:前進()
            local 最初 = self:式解析()
            self:期待("COMMA", "expected ',' in withopacity argument")
            local 二番目 = self:式解析()
            self:期待("RPAREN", "expected ')' after withopacity argument")
            if 型はシンボル(最初.tipo) then
                self:制約追加({ sym = "require", ty = 最初.tipo, allowed = { "Numeric" } })
            end
            if 型はシンボル(二番目.tipo) then
                self:制約追加({ sym = "require", ty = 二番目.tipo, allowed = { "Numeric" } })
            end
            if (not 型はシンボル(最初.tipo) and 最初.tipo ~= "Numeric")
                    or (not 型はシンボル(二番目.tipo) and 二番目.tipo ~= "Numeric") then
                型誤り(修飾字句, "withopacity requires Numeric arguments")
            end
        else
            local 不透明度 = self:変換解析()
            if 型はシンボル(不透明度.tipo) then
                self:制約追加({ sym = "require", ty = 不透明度.tipo, allowed = { "Numeric" } })
            elseif 不透明度.tipo ~= "Numeric" then
                型誤り(修飾字句, "withopacity requires Numeric, got "
                    .. 不透明度.tipo)
            end
        end
    elseif 修飾 == "dashed" then
        local 様式 = self:現在字句()
        if 様式.kind == "IDENT"
                and (様式.text == "evenly" or 様式.text == "withdots") then
            self:前進()
        else
            不明送出(修飾字句,
                "dashed pattern is outside the minimal checked subset")
        end
    else
        不明送出(修飾字句, "unsupported draw modifier: " .. 修飾
            .. " (outside the minimal checked subset)")
    end
end

-- 本体の先頭から断片の分類を決める。分類できない本体は通常の def/vardef
-- として扱う（nil）。
function 解析器:断片分類(本体開始, 本体終了)
    local 字句 = self.jxetonoj[本体開始]
    if not 字句 or 字句.text == "enddef" then
        return nil
    end
    if 字句.kind == "IDENT" and 修飾語表[字句.text] then
        return "draw-modifier"
    end
    if 字句.kind == "PATHJOIN" then
        return "path-join"
    end
    if 字句.kind == "LBRACE" then
        return "direction"
    end
    if 字句.kind == "IDENT"
            and (字句.text == "draw" or 字句.text == "fill"
                or 字句.text == "drawarrow") then
        return "draw-prefix"
    end
    if 字句.kind == "SEMICOLON" and self.jxetonoj[本体開始 + 1]
            and self.jxetonoj[本体開始 + 1].text == "enddef" then
        return "statement-end"
    end
    if 字句.kind == "IDENT" then
        local 正準名 = self.別名束縛[字句.text] or 字句.text
        if 正準名 == "step" or 正準名 == "until" then
            return "keyword-fragment"
        end
        local 既存 = self.makroj[字句.text]
        if 既存 and 既存.kind == "keyword-fragment" then
            return "keyword-fragment"
        end
    end
    if 字句.kind == "IDENT" and self.transformaj_operatoroj[字句.text] then
        return "transform"
    end
    if 字句.kind == "IDENT" and self.makroj[字句.text]
            and self.makroj[字句.text].kind == "fragment"
            and (self.makroj[字句.text].fragmento == "draw-modifier"
                or self.makroj[字句.text].fragmento == "path-join"
                or self.makroj[字句.text].fragmento == "transform") then
        return self.makroj[字句.text].fragmento
    end
    if (字句.kind == "MINUS"
            or (字句.kind == "IDENT" and 字句.text == "not"))
            and self.jxetonoj[本体開始 + 1]
            and self.jxetonoj[本体開始 + 1].text == "enddef" then
        return "unary"
    end
    return nil
end

function 解析器:断片本体解析(種類, 本体終了)
    if 種類 == "draw-modifier" then
        while true do
            本体終了 = self:現在の本体終了(本体終了)
            if self.pozicio >= 本体終了
                    or self:現在字句().text == "enddef" then
                break
            end
            local 字句 = self:現在字句()
            local 方式 = 字句.kind == "IDENT" and self.makroj[字句.text] or nil
            if 方式 and 方式.kind == "fragment"
                    and 方式.fragmento == "draw-modifier" then
                self:前進()
                local 引数型列 = self:呼出し引数解析(字句.text, 字句, 方式)
                self:呼出し照合(字句.text, 字句, 引数型列)
            elseif 字句.kind == "IDENT" and 修飾語表[字句.text] then
                self:修飾解析()
            else
                構文誤り(字句, "expected a draw modifier in fragment body, got "
                    .. string.format("%q", 字句.text))
            end
        end
        return {}
    elseif 種類 == "path-join" then
        local 節列 = {}
        while true do
            本体終了 = self:現在の本体終了(本体終了)
            if self.pozicio >= 本体終了
                    or self:現在字句().text == "enddef" then
                break
            end
            local 字句 = self:現在字句()
            local 方式 = 字句.kind == "IDENT" and self.makroj[字句.text] or nil
            if 方式 and 方式.kind == "fragment"
                    and 方式.fragmento == "path-join" then
                self:前進()
                local 引数型列 = self:呼出し引数解析(字句.text, 字句, 方式)
                self:呼出し照合(字句.text, 字句, 引数型列)
                節列[#節列 + 1] = "Fragment"
            elseif 字句.kind == "PATHJOIN" then
                local 接続字句 = self:前進()
                local 対象型2 = self:接続尾解析(接続字句)
                if 型はシンボル(対象型2) then
                    self:制約追加({ sym = "require", ty = 対象型2,
                        allowed = self.precise
                            and { "Point", "Path", "ClosedPath" }
                            or { "Pair", "Path" } })
                end
                if 対象型2 ~= "Cycle" and not self:経路点判定(対象型2) then
                    型誤り(接続字句,
                        "path fragment segment requires Pair or Path, got "
                            .. 対象型2)
                end
                節列[#節列 + 1] = 対象型2
            else
                構文誤り(字句, "expected path join in path fragment, got "
                    .. string.format("%q", 字句.text))
            end
            if self:現在字句().kind == "LBRACE" then
                self:方向指定解析()
            end
        end
        return { segments = 節列 }
    elseif 種類 == "transform" then
        local 演算子列 = {}
        while true do
            本体終了 = self:現在の本体終了(本体終了)
            if self.pozicio >= 本体終了
                    or self:現在字句().text == "enddef" then
                break
            end
            local 字句 = self:現在字句()
            local 方式 = 字句.kind == "IDENT" and self.makroj[字句.text] or nil
            if 方式 and 方式.kind == "fragment"
                    and 方式.fragmento == "transform" then
                self:前進()
                local 引数型列 = self:呼出し引数解析(字句.text, 字句, 方式)
                self:呼出し照合(字句.text, 字句, 引数型列)
                for _, 演算子 in ipairs(方式.operatoroj or {}) do
                    演算子列[#演算子列 + 1] = 演算子
                end
            elseif 字句.kind == "IDENT" and self.transformaj_operatoroj[字句.text] then
                self:前進()
                local 対象 = self:変換対象解析()
                local 必要型 = self.transformaj_operatoroj[字句.text]
                if 型はシンボル(対象.tipo) then
                    self:制約追加({ sym = "operandok", op = 字句.text,
                        operand = 対象.tipo, required = 必要型, base = "Path" })
                elseif 対象.tipo ~= 必要型 then
                    型誤り(字句, 字句.text .. " requires " .. 必要型
                        .. ", got " .. 対象.tipo)
                end
                演算子列[#演算子列 + 1] = { op = 字句.text }
            else
                構文誤り(字句,
                    "expected a transform operator in transform fragment, got "
                        .. string.format("%q", 字句.text))
            end
        end
        return { operatoroj = 演算子列 }
    elseif 種類 == "unary" then
        local 字句 = self:前進()
        local 演算子 = 字句.kind == "MINUS" and "-" or "not"
        if self.pozicio < 本体終了 and self:現在字句().text ~= "enddef" then
            構文誤り(self:現在字句(), "unary fragment must consist of a single '"
                .. 演算子 .. "'")
        end
        return { op = 演算子 }
    elseif 種類 == "direction" then
        self:方向指定解析()
        return {}
    elseif 種類 == "statement-end" then
        self:前進() -- ;
        if self.pozicio < 本体終了 and self:現在字句().text ~= "enddef" then
            構文誤り(self:現在字句(),
                "statement-end fragment must consist of a single ';'")
        end
        return {}
    elseif 種類 == "draw-prefix" then
        local 命令字句 = self:前進()
        local 命令 = 命令字句.text
        if self.pozicio >= 本体終了 or self:現在字句().text == "enddef" then
            return { command = 命令 }
        end
        local 対象 = self:式解析()
        self:描画対象検査(命令, 対象.tipo, 命令字句)
        while self.pozicio < 本体終了 and self:現在字句().text ~= "enddef"
                and self:現在字句().kind == "IDENT" do
            local 語 = self:現在字句().text
            local 方式 = self.makroj[語]
            if 方式 and 方式.kind == "fragment"
                    and 方式.fragmento == "draw-modifier" then
                local 字句 = self:前進()
                local 引数型列 = self:呼出し引数解析(語, 字句, 方式)
                self:呼出し照合(語, 字句, 引数型列)
            elseif 修飾語表[語] then
                self:修飾解析()
            else
                break
            end
        end
        return { command = 命令, fiksa_celtipo = 対象.tipo }
    end
    構文誤り(self:現在字句(), "unknown fragment kind " .. tostring(種類))
end


function 解析器:描画解析(命令)
    local 命令字句 = self:前進()
    self:描画続き解析(命令, 命令字句, "draw-target", nil)
end

function 解析器:描画対象検査(命令, 型, 字句)
    if 型はシンボル(型) then
        self:制約追加({ sym = "drawok", command = 命令, ty = 型 })
        return
    end
    if 型 == "UnknownElem" then
        return
    end
    if 型 == "Cycle" then
        型誤り(字句, 命令 .. " cycle is not a path")
    end
    if self.precise then
        if 命令 == "fill" then
            if 型 ~= "ClosedPath" then
                型誤り(字句, "fill requires ClosedPath, got " .. 型)
            end
        elseif 型 ~= "Path" and 型 ~= "ClosedPath" and 型 ~= "Picture" then
            型誤り(字句, 命令
                .. " requires Path, ClosedPath or Picture, got " .. 型)
        end
        return
    end
    if 命令 == "fill" then
        if 型 ~= "Path" and 型 ~= "Pair" then
            型誤り(字句, "fill requires Path, got " .. 型)
        end
    elseif 型 ~= "Path" and 型 ~= "Picture" and 型 ~= "Pair" then
        型誤り(字句, 命令 .. " requires Path or Picture, got " .. 型)
    end
end

-- 描画文は状態の合成として組み立てる:
--   "draw-target" --対象式--> "draw-mods" --(修飾句)*--> "stmt-unfinished" --;-> "stmt"
-- 固定対象つきの描画断片からは "draw-mods" 状態で入る。
function 解析器:描画続き解析(命令, 命令字句, 初期状態, 固定対象型)
    local 状態 = 初期状態
    if not 固定対象型 then
        local 対象 = self:式解析()
        self:描画対象検査(命令, 対象.tipo, 命令字句)
        状態 = 断片合成(状態,
            断片生成("draw-target", "draw-mods"), 命令字句, 命令)
    end
    while self:現在字句().kind == "IDENT" do
        local 語 = self:現在字句().text
        if self.en_korpo and 語 == "enddef" then
            break
        end
        local 方式 = self.makroj[語]
        if 方式 then
            if 方式.kind == "fragment"
                    and 方式.fragmento == "statement-end" then
                break -- 文終端断片は expect_statement_end で処理する
            elseif 方式.kind == "fragment" then
                local 字句 = self:現在字句()
                状態 = 断片合成(状態, 方式, 字句, 語)
                self:前進()
                local 引数型列 = self:呼出し引数解析(語, 字句, 方式)
                self:呼出し照合(語, 字句, 引数型列)
                -- draw-prefix 断片など、状態を draw-mods 以外へ進める断片は
                -- ここでは受け付けない（compose で弾かれるか、入っても不正）。
                if 状態 ~= "draw-mods" then
                    型誤り(字句, 語
                        .. " cannot be used as a draw modifier")
                end
            else
                型誤り(self:現在字句(), 語
                    .. " cannot be used as a draw modifier")
            end
        elseif 修飾語表[語] then
            local 字句 = self:現在字句()
            self:修飾解析()
            状態 = 断片合成(状態,
                断片生成("draw-mods", "draw-mods"), 字句, 語)
        else
            不明送出(self:現在字句(), "unsupported draw modifier: " .. 語
                .. " (outside the minimal checked subset)")
        end
    end
    self:文終端期待()
end

-- expression = path_expression (比較演算子 path_expression)?
function 解析器:式解析()
    local 左 = self:パス式解析()
    local 字句 = self:現在字句()
    local 比較表 = {
        LESS = "<", LESS_EQUAL = "<=", GREATER = ">", GREATER_EQUAL = ">=",
        EQUALS = "=", NOT_EQUAL = "<>",
    }
    local 演算子 = 比較表[字句.kind]
    if not 演算子 then
        return 左
    end
    self:前進()
    local 右 = self:パス式解析()
    if 型はシンボル(左.tipo) or 型はシンボル(右.tipo) then
        self:制約追加({ sym = "compare", op = 演算子, l = 左.tipo, r = 右.tipo })
        左 = 式値("Boolean", "expression")
    else
        if 左.tipo == "UnknownElem" or 右.tipo == "UnknownElem" then
            local 他型 = 左.tipo == "UnknownElem" and 右.tipo or 左.tipo
            local 可能 = false
            if 演算子 == "=" or 演算子 == "<>" then
                可能 = 他型 == "UnknownElem" or 他型 == "Numeric"
                    or 他型 == "String" or 他型 == "Boolean"
                    or (self.precise and (他型 == "Length" or 他型 == "Angle"))
                    or (not self.precise and 演算子 == "=" and 他型 == "Pair")
                    or (self.方程式文脈 and 演算子 == "=")
            else
                可能 = 他型 == "UnknownElem" or 他型 == "Numeric"
                    or 他型 == "String"
                    or (self.precise and (他型 == "Length" or 他型 == "Angle"))
            end
            if 可能 then
                不明送出(字句, "comparison depends on the element type "
                    .. "of an implicit array")
            end
            型誤り(字句, "cannot compare " .. 左.tipo .. " " .. 演算子 .. " "
                .. 右.tipo)
        end
        local 次元型 = self.precise
            and (左.tipo == "Numeric" or 左.tipo == "Length" or 左.tipo == "Angle")
        if 演算子 == "=" or 演算子 == "<>" then
            local 等値可 = 左.tipo == 右.tipo
                and (左.tipo == "Numeric" or 左.tipo == "String"
                    or 左.tipo == "Boolean" or 次元型
                    or (not self.precise and 演算子 == "=" and 左.tipo == "Pair")
                    or (self.方程式文脈 and 演算子 == "="))
            or (self.方程式文脈 and 演算子 == "="
                and (代入可能(左.tipo, 右.tipo, self.precise)
                    or 代入可能(右.tipo, 左.tipo, self.precise)))
            if not 等値可 then
                型誤り(字句, "cannot compare " .. 左.tipo .. " " .. 演算子 .. " "
                    .. 右.tipo)
            end
        else
            if 左.tipo ~= 右.tipo
                    or not (左.tipo == "Numeric" or 左.tipo == "String"
                        or 次元型) then
                型誤り(字句, "cannot compare " .. 左.tipo .. " " .. 演算子 .. " "
                    .. 右.tipo .. " (same dimensional type required)")
            end
        end
        local 比較値 = nil
        if 左.valoro ~= nil and 右.valoro ~= nil
                and type(左.valoro) == type(右.valoro) then
            local 甲, 乙 = 左.valoro, 右.valoro
            if 演算子 == "=" then
                比較値 = 甲 == 乙
            elseif 演算子 == "<>" then
                比較値 = 甲 ~= 乙
            elseif 演算子 == "<" then
                比較値 = 甲 < 乙
            elseif 演算子 == "<=" then
                比較値 = 甲 <= 乙
            elseif 演算子 == ">" then
                比較値 = 甲 > 乙
            elseif 演算子 == ">=" then
                比較値 = 甲 >= 乙
            end
        end
        左 = 式値("Boolean", "expression", 比較値)
    end
    -- 連鎖方程式: a = b = c; （各区切りで型の一致を見る）
    if 演算子 == "=" then
        local 前型 = 右.tipo
        while self:現在字句().kind == "EQUALS" do
            local 等字句 = self:前進()
            local 次右 = self:パス式解析()
            if 型はシンボル(前型) or 型はシンボル(次右.tipo) then
                self:制約追加({ sym = "compare", op = "=",
                    l = 前型, r = 次右.tipo })
            elseif 前型 ~= 次右.tipo
                    and not 代入可能(前型, 次右.tipo, self.precise)
                    and not 代入可能(次右.tipo, 前型, self.precise) then
                型誤り(等字句, "cannot equate " .. 前型 .. " and " .. 次右.tipo)
            end
            前型 = 次右.tipo
        end
    end
    return 左
end

-- 方向指定 `{...}` を読み型を検査する。dir/curl は Numeric の数量を取り、
-- 裸の形は Pair か Numeric の座標対でなければならない。
function 解析器:方向指定解析()
    local 開字句 = self:期待("LBRACE", "expected '{' for direction specifier")
    local 字句 = self:現在字句()
    if 字句.kind == "IDENT" and 字句.text == "dir" then
        self:前進()
        local 対象 = self:加減解析()
        if 型はシンボル(対象.tipo) then
            self:制約追加({ sym = "require", ty = 対象.tipo, allowed = { "Numeric" } })
        elseif 対象.tipo ~= "Numeric" then
            型誤り(字句, "dir requires Numeric, got " .. 対象.tipo)
        end
    elseif 字句.kind == "IDENT" and 字句.text == "curl" then
        self:前進()
        local 対象 = self:加減解析()
        if 型はシンボル(対象.tipo) then
            self:制約追加({ sym = "require", ty = 対象.tipo, allowed = { "Numeric" } })
        elseif 対象.tipo ~= "Numeric" then
            型誤り(字句, "curl requires Numeric, got " .. 対象.tipo)
        end
    else
        local 最初 = self:加減解析()
        if self:現在字句().kind == "COMMA" then
            self:前進()
            local 二番目 = self:加減解析()
            for _, 対象 in ipairs({ 最初, 二番目 }) do
                if 型はシンボル(対象.tipo) then
                    self:制約追加({ sym = "require", ty = 対象.tipo,
                        allowed = { "Numeric" } })
                end
            end
            if (not 型はシンボル(最初.tipo) and 最初.tipo ~= "Numeric")
                    or (not 型はシンボル(二番目.tipo) and 二番目.tipo ~= "Numeric") then
                型誤り(開字句,
                    "direction specifier requires Numeric coordinates")
            end
        elseif 型はシンボル(最初.tipo) then
            self:制約追加({ sym = "directionok", ty = 最初.tipo })
        elseif (self.precise and 最初.tipo ~= "Vector")
                or (not self.precise and 最初.tipo ~= "Pair") then
            型誤り(開字句,
                "direction specifier requires a direction pair/vector or "
                    .. "{Numeric, Numeric}, got " .. 最初.tipo)
        end
    end
    self:期待("RBRACE", "expected '}' after direction specifier")
end

-- 方向指定（裸の {...} または方向断片マクロ）を合成する。
function 解析器:方向合成(状態)
    local 字句 = self:現在字句()
    if 字句.kind == "LBRACE" then
        local 新状態 = 断片合成(状態,
            断片生成("path-value", "path-value"), 字句, "direction specifier")
        self:方向指定解析()
        return 新状態
    end
    local 方式 = self.makroj[字句.text]
    local 新状態 = 断片合成(状態, 方式, 字句, 字句.text)
    self:前進()
    local 引数型列 = self:呼出し引数解析(字句.text, 字句, 方式)
    self:呼出し照合(字句.text, 字句, 引数型列)
    return 新状態
end

-- 接続子の後ろ（tension/controls と到達点または cycle）を読み、到達点の型を返す。
-- tension の数量は Numeric、controls の制御点は Pair でなければならない。
function 解析器:接続尾解析(接続字句)
    local 字句 = self:現在字句()
    if 字句.kind == "IDENT"
            and (字句.text == "tension" or 字句.text == "controls") then
        local 種類字句 = self:前進()
        local 必要型 = 種類字句.text == "tension" and "Numeric" or "Pair"
        -- tension/controls の `and` は区切りなので、数量の解析では抑止する
        local 保存抑止 = self.sen_and
        self.sen_and = true
        local 最初 = self:加減解析()
        self.sen_and = 保存抑止
        if 型はシンボル(最初.tipo) then
            self:制約追加({ sym = "require", ty = 最初.tipo, allowed = { 必要型 } })
        elseif 最初.tipo ~= 必要型 then
            型誤り(種類字句, 種類字句.text .. " requires " .. 必要型
                .. ", got " .. 最初.tipo)
        end
        if self:現在字句().kind == "IDENT" and self:現在字句().text == "and" then
            self:前進()
            self.sen_and = true
            local 二番目 = self:加減解析()
            self.sen_and = 保存抑止
            if 型はシンボル(二番目.tipo) then
                self:制約追加({ sym = "require", ty = 二番目.tipo, allowed = { 必要型 } })
            elseif 二番目.tipo ~= 必要型 then
                型誤り(種類字句, 種類字句.text .. " requires " .. 必要型
                    .. ", got " .. 二番目.tipo)
            end
        end
        if self:現在字句().kind ~= "PATHJOIN" then
            構文誤り(self:現在字句(), "expected path join after "
                .. 種類字句.text .. " specification")
        end
        self:前進()
    end
    if self:現在字句().kind == "LBRACE" then
        self:方向指定解析()
    end
    if self:現在字句().text == "cycle" then
        self:前進()
        return "Cycle"
    end
    local 対象 = self:加減解析()
    return 対象.tipo
end

function 解析器:経路点判定(型)
    if 型はシンボル(型) then
        return true
    end
    if self.precise then
        return 型 == "Point" or 型 == "Path" or 型 == "ClosedPath"
    end
    return 型 == "Pair" or 型 == "Path"
end

-- path_expression は状態付き断片の合成として解析する:
--   式 (value) -> [方向指定] -> (接続子 [到達点|方向指定])* 
-- 状態 "path-value" は Pair/Path の値が前にあり接続を受け付けられる状態。
function 解析器:パス式解析()
    local 左 = self:加減解析()
    local 状態 = self:経路点判定(左.tipo) and "path-value" or "value"
    while true do
        local 字句 = self:現在字句()
        if self:記号断片を展開() then
            字句 = self:現在字句()
        end
        if 字句.kind == "PATHJOIN" then
            local 接続字句 = self:前進()
            状態 = 断片合成(状態,
                断片生成("path-value", "path-value"), 接続字句, 接続字句.text)
            local 右型 = self:接続尾解析(接続字句)
            local 結果型 = "Path"
            if 型はシンボル(左.tipo) or 型はシンボル(右型) then
                self:制約追加({ sym = "join", l = 左.tipo, r = 右型 })
                if 右型 == "Cycle" then
                    結果型 = self.precise and "ClosedPath" or "Path"
                end
            elseif 右型 == "Cycle" then
                local 閉路可 = self.precise
                    and (左.tipo == "Path" or 左.tipo == "ClosedPath")
                    or 左.tipo == "Path"
                if not 閉路可 then
                    型誤り(接続字句,
                        "cycle requires a Path on the left, got " .. 左.tipo)
                end
                結果型 = self.precise and "ClosedPath" or "Path"
            elseif not self:経路点判定(右型) then
                型誤り(接続字句,
                    "path join requires a point or path on the right, got "
                        .. 左.tipo .. " and " .. 右型)
            end
            左 = 式値(結果型, "tertiary")
        elseif 字句.kind == "LBRACE" then
            状態 = self:方向合成(状態)
        elseif 字句.kind == "IDENT" and self.makroj[字句.text] then
            local 方式 = self.makroj[字句.text]
            if 方式.kind == "fragment" and 方式.fragmento == "path-join" then
                local 断片字句 = 字句
                状態 = 断片合成(状態, 方式, 断片字句, 字句.text)
                self:前進()
                local 引数型列 = self:呼出し引数解析(
                    字句.text, 断片字句, 方式)
                self:呼出し照合(字句.text, 断片字句, 引数型列)
                左 = 式値("Path", "tertiary")
            elseif 方式.kind == "fragment" and 方式.fragmento == "direction" then
                状態 = self:方向合成(状態)
            elseif 方式.kind == "fragment"
                    and 方式.fragmento == "draw-modifier" then
                break -- draw の修飾句として後段で処理する
            elseif 方式.kind == "fragment"
                    and 方式.fragmento == "statement-end" then
                break -- 文終端断片として後段で処理する
            elseif 方式.kind == "keyword-fragment" then
                break -- 範囲解析の展開位置で処理する
            else
                型誤り(字句, 字句.text
                    .. " cannot be used in a path expression")
            end
        else
            break
        end
    end
    return 左
end

function 解析器:加減解析()
    local 左 = self:乗除解析()
    while true do
        if self:束縛接頭辞で分割() then
        end
        local 字句 = self:現在字句()
        local 束縛 = 字句.kind == "IDENT"
            and self:演算子束縛を検索(字句.text) or nil
        if 束縛 and 束縛.段 == "tertiary" then
            local 演算子字句 = self:前進()
            local 右 = self:乗除解析()
            local 結果型
            if 束縛.方式 then
                local 方式 = 束縛.方式
                if 方式.havas_dinamikan then
                    結果型 = self:動的呼出し(演算子字句.text, 演算子字句, 方式,
                        { 左.tipo, 右.tipo }, {}, {})
                else
                    結果型 = self:呼出し照合(演算子字句.text, 演算子字句,
                        { 左.tipo, 右.tipo })
                end
            else
                結果型 = self:二項適用(束縛.正準, 演算子字句, 左, 右,
                    "tertiary").tipo
            end
            左 = 式値(結果型, "tertiary")
        else
        local 演算子 = nil
        if 字句.kind == "PLUS" then
            演算子 = "+"
        elseif 字句.kind == "MINUS" then
            演算子 = "-"
        elseif 字句.kind == "AMPERSAND" then
            演算子 = "&"
        elseif 字句.kind == "IDENT" and 字句.text == "or" then
            演算子 = "or"
        end
        if not 演算子 then
            break
        end
        self:前進()
        local 右 = self:乗除解析()
        左 = self:二項適用(演算子, 字句, 左, 右, "tertiary")
        end
    end
    -- 後置の if 断片: <expr> if cond: <継続> else: <式> fi
    if self:現在字句().text == "if" and not self.makroj["if"] then
        local if字句 = self:前進()
        local 条件 = self:条件解析(if字句, "if")
        self:期待("COLON", "expected ':' after if condition")
        local 真偽 = self:条件真偽値(条件)
        local 左型 = 左.tipo
        local function 変換後置(型値)
            local 現在型 = 型値
            while self:現在字句().kind == "IDENT"
                    and self.transformaj_operatoroj[self:現在字句().text] do
                local 演算子字句 = self:前進()
                local 必要型 = self.transformaj_operatoroj[演算子字句.text]
                local 対象 = self:変換対象解析()
                if 型はシンボル(対象.tipo) or 型はシンボル(現在型) then
                    self:制約追加({ sym = "operandok", op = 演算子字句.text,
                        operand = 対象.tipo, required = 必要型,
                        base = 現在型 })
                    if 型はシンボル(現在型) then
                        self:制約追加({ sym = "requiretransform",
                            ty = 現在型 })
                    end
                elseif 対象.tipo ~= 必要型 then
                    型誤り(演算子字句, 演算子字句.text .. " requires "
                        .. 必要型 .. ", got " .. 対象.tipo)
                end
            end
            return 現在型
        end
        local then型 = nil
        if 真偽 == false then
            self:枝を読み飛ばす(self.pozicio)
        elseif self:現在字句().text == "infont"
                and not self.makroj["infont"] then
            local 演算子字句 = self:前進()
            local 字体 = self:変換対象解析()
            if 型はシンボル(左型) then
                self:制約追加({ sym = "require", ty = 左型,
                    allowed = { "String" } })
            elseif 左型 ~= "String" then
                型誤り(演算子字句, "infont requires String on the left, got "
                    .. 左型)
            end
            if 型はシンボル(字体.tipo) then
                self:制約追加({ sym = "require", ty = 字体.tipo,
                    allowed = { "String" } })
            elseif 字体.tipo ~= "String" then
                型誤り(演算子字句, "infont requires String font name, got "
                    .. 字体.tipo)
            end
            then型 = 変換後置("Picture")
        elseif self:現在字句().kind == "IDENT"
                and self.transformaj_operatoroj[self:現在字句().text] then
            then型 = 変換後置(左型)
        else
            then型 = self:式解析().tipo
            if self:現在字句().kind == "COMMA" then
                self:前進()
                self:枝を読み飛ばす(self.pozicio)
            end
        end
        local else型 = 左型
        if self:現在字句().text == "else" then
            self:前進()
            self:期待("COLON", "expected ':' after else")
            if 真偽 == true then
                self:枝を読み飛ばす(self.pozicio)
            else
                else型 = self:式解析().tipo
                if self:現在字句().kind == "COMMA" then
                    self:前進()
                    self:枝を読み飛ばす(self.pozicio)
                end
            end
        end
        if self:現在字句().text ~= "fi" then
            構文誤り(self:現在字句(), "expected 'fi' to close if fragment")
        end
        self:前進() -- fi
        local 最終型
        if 真偽 == false then
            最終型 = else型
        elseif 真偽 == true then
            最終型 = then型
        elseif 型はシンボル(then型) or 型はシンボル(else型) then
            最終型 = { sym = "ifjoin", a = then型, b = else型 }
        elseif then型 == else型 then
            最終型 = then型
        else
            local 点型表 = { Pair = true, Point = true }
            local 経路型表 = { Path = true, ClosedPath = true }
            if (点型表[then型] or 経路型表[then型])
                    and (点型表[else型] or 経路型表[else型]) then
                最終型 = "Path"
            else
                不明送出(if字句, "if fragment branches have differing types "
                    .. tostring(then型) .. " and " .. tostring(else型))
            end
        end
        return 式値(変換後置(最終型), "tertiary")
    end
    return 左
end

function 解析器:一次解析()
    local 左 = self:単項解析()
    while true do
        local 字句 = self:現在字句()
        if self.makroj[字句.text] ~= nil
                and self.makroj[字句.text].kind == "infix-operator"
                and self.makroj[字句.text].nivelo == "primary" then
            local 演算子字句 = self:前進()
            local 右 = self:単項解析()
            local 結果型
            local 方式 = self.makroj[演算子字句.text]
            if 方式.havas_dinamikan then
                結果型 = self:動的呼出し(演算子字句.text, 演算子字句, 方式,
                    { 左.tipo, 右.tipo }, {}, {})
            else
                結果型 = self:呼出し照合(演算子字句.text, 演算子字句,
                    { 左.tipo, 右.tipo })
            end
            左 = 式値(結果型, "primary")
        else
            return 左
        end
    end
end

function 解析器:乗除解析()
    local 左 = self:一次解析()
    local 左数値字句 = self.jxetonoj[self.pozicio - 1] ~= nil
        and self.jxetonoj[self.pozicio - 1].kind == "NUMBER"
    while true do
        if self:束縛接頭辞で分割() then
        end
        local 字句 = self:現在字句()
        local 束縛 = 字句.kind == "IDENT"
            and self:演算子束縛を検索(字句.text) or nil
        if 束縛 and 束縛.段 == "secondary" then
            local 演算子字句 = self:前進()
            local 右 = self:一次解析()
            local 結果型
            if 束縛.方式 then
                local 方式 = 束縛.方式
                if 方式.havas_dinamikan then
                    結果型 = self:動的呼出し(演算子字句.text, 演算子字句, 方式,
                        { 左.tipo, 右.tipo }, {}, {})
                else
                    結果型 = self:呼出し照合(演算子字句.text, 演算子字句,
                        { 左.tipo, 右.tipo })
                end
            else
                結果型 = self:二項適用(束縛.正準, 演算子字句, 左, 右,
                    "secondary").tipo
            end
            左 = 式値(結果型, "secondary")
            左数値字句 = self.jxetonoj[self.pozicio - 1] ~= nil
                and self.jxetonoj[self.pozicio - 1].kind == "NUMBER"
        elseif 左数値字句 and (字句.kind == "NUMBER"
                    or (字句.kind == "IDENT"
                        and not self:演算子束縛を検索(字句.text)
                        and not (self.makroj[字句.text]
                            and (self.makroj[字句.text].kind == "infix-operator"
                                or self.makroj[字句.text].kind == "keyword-fragment"
                                or self.makroj[字句.text].kind == "token-fragment"))
                        and not self.transformaj_operatoroj[字句.text]
                        and not 修飾語表[字句.text]
                        and not (字句.text == "and" and not self.sen_and)
                        and not 暗黙乗算不可語[字句.text]
                        and self.閉じ束縛[字句.text] == nil)) then
            -- 暗黙の乗算（2join_radius の形。左辺が数値リテラルの場合だけ）
            local 単位名表 = { pt = true, bp = true, mm = true, cm = true,
                ["in"] = true, deg = true }
            if 字句.kind == "IDENT" and 単位名表[字句.text]
                    and not self.medio[字句.text]
                    and not self.makroj[字句.text] then
                -- 空白で区切られた単位（2 bp の形。MPLIB 対照済み）
                self:前進()
                左 = 式値(self.precise
                    and (字句.text == "deg" and "Angle" or "Length")
                    or "Numeric", "secondary")
            else
                local 右 = self:一次解析()
                左 = self:二項適用("*", 字句, 左, 右, "secondary")
            end
            左数値字句 = self.jxetonoj[self.pozicio - 1] ~= nil
                and self.jxetonoj[self.pozicio - 1].kind == "NUMBER"
        else
        local 演算子 = nil
        if 字句.kind == "STAR" then
            演算子 = "*"
        elseif 字句.kind == "SLASH" then
            演算子 = "/"
        elseif 字句.kind == "IDENT" and 字句.text == "and"
                and not self.sen_and then
            演算子 = "and"
        end
        if not 演算子 then
            return 左
        end
        self:前進()
        local 右 = self:一次解析()
        左 = self:二項適用(演算子, 字句, 左, 右, "secondary")
        左数値字句 = self.jxetonoj[self.pozicio - 1] ~= nil
            and self.jxetonoj[self.pozicio - 1].kind == "NUMBER"
        end
    end
end

function 解析器:二項適用(演算子, 字句, 左, 右, 分類)
    if 左.tipo == "Void" or 右.tipo == "Void" then
        if 左.tipo == "Void" and 右.tipo == "Void" then
            return 式値("Void", 分類)
        elseif 左.tipo == "Void" then
            return 式値(右.tipo, 分類)
        end
        return 式値(左.tipo, 分類)
    end
    if 型はシンボル(左.tipo) or 型はシンボル(右.tipo) then
        if 演算子 == "and" or 演算子 == "or" then
            self:制約追加({ sym = "boolop", l = 左.tipo, r = 右.tipo })
            return 式値("Boolean", 分類)
        end
        local 節 = { sym = "bin", op = 演算子, l = 左.tipo, r = 右.tipo }
        self:制約追加(節)
        return 式値(節, 分類)
    end
    if 左.tipo == "UnknownElem" or 右.tipo == "UnknownElem" then
        local 未知が左 = 左.tipo == "UnknownElem"
        local 他型 = 未知が左 and 右.tipo or 左.tipo
        if 演算子 == "and" or 演算子 == "or" then
            if 他型 == "Boolean" or 他型 == "UnknownElem" then
                不明送出(字句, "result depends on the element type "
                    .. "of an implicit array")
            end
            型誤り(字句, 演算子 .. " requires Boolean operands, got "
                .. 左.tipo .. " and " .. 右.tipo)
        end
        if 他型 == "UnknownElem" then
            不明送出(字句, "result depends on the element type "
                .. "of an implicit array")
        end
        for _, 要素型 in ipairs(self.valor_tipoj) do
            local 試行結果 = 未知が左
                and 二項結果(演算子, 要素型, 他型, self.precise)
                or 二項結果(演算子, 他型, 要素型, self.precise)
            if 試行結果 then
                不明送出(字句, "result depends on the element type "
                    .. "of an implicit array")
            end
        end
        型誤り(字句, 左.tipo .. " " .. 演算子 .. " " .. 右.tipo
            .. " is not defined")
    end
    if 演算子 == "and" or 演算子 == "or" then
        if 左.tipo == "Boolean" and 右.tipo == "Boolean" then
            local 値 = nil
            if type(左.valoro) == "boolean" and type(右.valoro) == "boolean" then
                値 = 演算子 == "and" and (左.valoro and 右.valoro)
                    or (左.valoro or 右.valoro)
            end
            return 式値("Boolean", 分類, 値)
        end
        型誤り(字句, 演算子 .. " requires Boolean operands, got "
            .. 左.tipo .. " and " .. 右.tipo)
    end
    local 結果 = 二項結果(演算子, 左.tipo, 右.tipo, self.precise)
    if 結果 then
        local 値 = nil
        if 演算子 == "&" and 左.valoro ~= nil and 右.valoro ~= nil then
            値 = 左.valoro .. 右.valoro
        end
        return 式値(結果, 分類, 値)
    end
    型誤り(字句, 左.tipo .. " " .. 演算子 .. " " .. 右.tipo
        .. " is not defined")
end

local function 符号可能判定(型, 精密)
    if 精密 then
        return 型 == "Numeric" or 型 == "Length" or 型 == "Angle"
            or 型 == "Vector" or 型 == "UnknownElem"
    end
    return 型 == "Numeric" or 型 == "Pair" or 型 == "UnknownElem"
end

function 解析器:前置演算を試みる(字句)
    if 字句.kind == "IDENT" and self.deklar_tipoj[字句.text]
            and not self.makroj[字句.text]
            and not self.medio[字句.text]
            and self:次の次().kind ~= "LPAREN" then
        local 型字句 = self:前進()
        self.型テスト中 = self.型テスト中 + 1
        local 対象 = self:変換解析()
        self.型テスト中 = self.型テスト中 - 1
        local 節 = { sym = "typetest", ty = 対象.tipo,
            test = self.deklar_tipoj[型字句.text] }
        self:制約追加(節)
        return 式値(節, "primary")
    end
    if 字句.kind == "IDENT" and not self.makroj[字句.text]
            and not self.medio[字句.text] then
        local 前置 = 字句.text
        local 前置群 = 前置 == "makepath" or 前置 == "char" or 前置 == "takepower"
            or 前置 == "fontpart"
            or 前置 == "penoffset" or 前置 == "unknown" or 前置 == "known" or 前置 == "str"
            or 前置 == "substring"
            or 前置 == "postcontrol" or 前置 == "precontrol"
            or 前置 == "penpart"
            or 前置 == "llcorner" or 前置 == "lrcorner"
            or 前置 == "ulcorner" or 前置 == "urcorner"
            or 前置 == "xxpart" or 前置 == "yxpart"
            or 前置 == "xypart" or 前置 == "yypart"
            or 前置 == "point"
            or 前置 == "direction" or 前置 == "subpath"
            or 前置 == "xpart" or 前置 == "ypart"
            or (self.enkonstruitaj_funkcioj[前置]
                and self:次の次().kind ~= "LPAREN")
        if 前置群 and not (前置 == "point" and self.precise
                and self:次の次().kind == "LPAREN") then
            local 前置字句 = self:前進()
            local function 要求型(対象型, 許容列, 説明)
                if 型はシンボル(対象型) then
                    self:制約追加({ sym = "require", ty = 対象型,
                        allowed = 許容列 })
                elseif not 前置字句 then
                    return
                else
                    for _, 許容 in ipairs(許容列) do
                        if 対象型 == 許容 then
                            return
                        end
                    end
                    型誤り(前置字句, 説明 .. ", got " .. 対象型)
                end
            end
            if 前置 == "makepath" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Path", "Picture", "Pen", "Pair",
                    "Point", "ClosedPath" },
                    "makepath requires a picture, pen or path")
                local 結果型 = (self.precise and 対象.tipo == "ClosedPath")
                    and "ClosedPath" or "Path"
                return 式値(結果型, "primary")
            elseif 前置 == "char" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Numeric" }, "char requires Numeric")
                return 式値("String", "primary")
            elseif 前置 == "xxpart" or 前置 == "yxpart"
                    or 前置 == "xypart" or 前置 == "yypart" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Transform", "Picture" },
                    前置 .. " requires a Transform")
                return 式値("Numeric", "primary")
            elseif 前置 == "fontpart" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Picture" }, "fontpart requires Picture")
                return 式値("String", "primary")
            elseif 前置 == "penpart" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Path", "ClosedPath", "Picture" },
                    "penpart requires a path or picture")
                return 式値("Pen", "primary")
            elseif 前置 == "llcorner" or 前置 == "lrcorner"
                    or 前置 == "ulcorner" or 前置 == "urcorner" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Picture", "Path", "ClosedPath" },
                    前置 .. " requires a picture or path")
                return 式値(self.precise and "Point" or "Pair", "primary")
            elseif 前置 == "xpart" or 前置 == "ypart" then
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Pair", "Point", "Vector" },
                    前置 .. " requires a pair")
                return 式値("Numeric", "primary")
            elseif 前置 == "takepower" then
                local 指数 = self:加減解析()
                要求型(指数.tipo, { "Numeric" },
                    "takepower exponent requires Numeric")
                if self:現在字句().text ~= "of" then
                    構文誤り(self:現在字句(), "expected 'of' after takepower exponent")
                end
                self:前進()
                if self:現在字句().text == "reverse" then
                    self:前進()
                end
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Numeric" }, "takepower requires Numeric")
                return 式値("Numeric", "primary")
            elseif 前置 == "unknown" or 前置 == "known" then
                self.型テスト中 = self.型テスト中 + 1
                local 対象 = self:変換解析()
                self.型テスト中 = self.型テスト中 - 1
                local 節 = { sym = "typetest", ty = 対象.tipo,
                    test = 前置 == "unknown" and "__unknown__" or "__known__" }
                self:制約追加(節)
                return 式値(節, "primary")
            elseif 前置 == "penoffset" then
                local 位置 = self:加減解析()
                要求型(位置.tipo, self.precise and { "Vector" } or { "Pair" },
                    "penoffset direction requires a pair")
                if self:現在字句().text ~= "of" then
                    構文誤り(self:現在字句(), "expected 'of' after penoffset direction")
                end
                self:前進()
                if self:現在字句().text == "reverse" then
                    self:前進()
                end
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "Pen" }, "penoffset requires a Pen")
                return 式値(self.precise and "Vector" or "Pair", "primary")
            elseif 前置 == "str" then
                local 次字句 = self:現在字句()
                if 次字句.kind == "IDENT" and 次字句.text ~= "if"
                        and self:次の次().kind ~= "LPAREN" then
                    self:前進()
                    return 式値("String", "primary", 次字句.text)
                end
                local 対象 = self:変換解析()
                return 式値("String", "primary")
            elseif 前置 == "substring" then
                self:期待("LPAREN", "expected '(' after substring")
                for i = 1, 2 do
                    local 端 = self:式解析()
                    要求型(端.tipo, { "Numeric" },
                        "substring bounds require Numeric")
                    if i == 1 then
                        self:期待("COMMA", "expected ',' in substring bounds")
                    end
                end
                self:期待("RPAREN", "expected ')' after substring bounds")
                if self:現在字句().text ~= "of" then
                    構文誤り(self:現在字句(), "expected 'of' after substring bounds")
                end
                self:前進()
                if self:現在字句().text == "reverse" then
                    self:前進()
                end
                local 対象 = self:変換解析()
                要求型(対象.tipo, { "String" }, "substring requires String")
                return 式値("String", "primary")
            elseif 前置 == "point" or 前置 == "direction"
                    or 前置 == "postcontrol" or 前置 == "precontrol" then
                local 位置 = self:加減解析()
                要求型(位置.tipo, { "Numeric" },
                    前置 .. " requires a Numeric position")
                if self:現在字句().text ~= "of" then
                    構文誤り(self:現在字句(), "expected 'of' after "
                        .. 前置 .. " argument")
                end
                self:前進()
                if self:現在字句().text == "reverse" then
                    self:前進()
                end
                local 対象 = self:変換解析()
                要求型(対象.tipo, self.precise
                    and { "Point", "Path", "ClosedPath" }
                    or { "Pair", "Path" }, 前置 .. " requires a path")
                if 前置 == "point" or 前置 == "postcontrol"
                        or 前置 == "precontrol" then
                    return 式値(self.precise and "Point" or "Pair", "primary")
                end
                return 式値(self.precise and "Vector" or "Pair", "primary")
            elseif 前置 == "subpath" then
                self:期待("LPAREN", "expected '(' after subpath")
                for i = 1, 2 do
                    local 端 = self:式解析()
                    要求型(端.tipo, { "Numeric" },
                        "subpath bounds require Numeric")
                    if i == 1 then
                        self:期待("COMMA", "expected ',' in subpath bounds")
                    end
                end
                self:期待("RPAREN", "expected ')' after subpath bounds")
                if self:現在字句().text ~= "of" then
                    構文誤り(self:現在字句(),
                        "expected 'of' after subpath bounds")
                end
                self:前進()
                if self:現在字句().text == "reverse" then
                    self:前進()
                end
                local 対象 = self:変換解析()
                要求型(対象.tipo, self.precise
                    and { "Point", "Path", "ClosedPath" }
                    or { "Pair", "Path" }, "subpath requires a path")
                return 式値("Path", "primary")
            else
                local 対象 = self:変換解析()
                return 式値(self:署名照合(前置, 前置字句, { 対象.tipo }),
                    "primary")
            end
        end
    end

    return nil
end

function 解析器:単項解析()
    local 字句 = self:現在字句()
    while self.読み飛ばし記号[字句.text]
            or (字句.text == "expandafter" and not self.makroj["expandafter"]
                and not self.medio["expandafter"]) do
        self:前進()
        字句 = self:現在字句()
    end
    if self:束縛接頭辞で分割() then
        字句 = self:現在字句()
    end
    if 字句.kind == "MINUS" then
        self:前進()
        local 対象 = self:単項解析()
        if 型はシンボル(対象.tipo) then
            local 節 = { sym = "neg", ty = 対象.tipo }
            self:制約追加(節)
            return 式値(節, "primary")
        end
        if 対象.tipo == "UnknownElem" then
            不明送出(字句, "result depends on the element type "
                .. "of an implicit array")
        end
        if 符号可能判定(対象.tipo, self.precise) then
            return 式値(対象.tipo, "primary")
        end
        型誤り(字句, "unary - is not defined for " .. 対象.tipo)
    end
    if 字句.kind == "IDENT" then
        local 束縛 = self:演算子束縛を検索(字句.text)
        if 束縛 and 束縛.単項 then
            self:前進()
            local 対象 = self:単項解析()
            if 束縛.正準 == "+" then
                if 型はシンボル(対象.tipo) then
                    return 式値(対象.tipo, "primary", 対象.valoro)
                end
                if 符号可能判定(対象.tipo, self.precise) then
                    return 式値(対象.tipo, "primary", 対象.valoro)
                end
                型誤り(字句, "unary + is not defined for " .. 対象.tipo)
            else
                if 型はシンボル(対象.tipo) then
                    local 節 = { sym = "neg", ty = 対象.tipo }
                    self:制約追加(節)
                    return 式値(節, "primary")
                end
                if 対象.tipo == "UnknownElem" then
                    不明送出(字句, "result depends on the element type "
                        .. "of an implicit array")
                end
                if 符号可能判定(対象.tipo, self.precise) then
                    return 式値(対象.tipo, "primary", 対象.valoro)
                end
                型誤り(字句, "unary - is not defined for " .. 対象.tipo)
            end
        elseif 束縛 then
            型誤り(字句, "infix operator " .. 字句.text
                .. " cannot be used in unary position")
        end
    end
    if 字句.text == "scantokens" and not self.makroj["scantokens"]
            and not self.medio["scantokens"] then
        self:前進()
        local 字句列 = self:scantokens字句列(字句)
        if #字句列 == 0 then
            不明送出(字句,
                "scantokens of an empty string has no token to check")
        end
        for i = #字句列, 1, -1 do
            table.insert(self.jxetonoj, self.pozicio, 字句列[i])
        end
        return self:単項解析()
    end
    if 字句.text == "forsuffixes" and not self.makroj["forsuffixes"]
            and not self.medio["forsuffixes"] then
        return self:forsuffixes式解析()
    end
    if 字句.kind == "IDENT" and 字句.text == "not" then
        self:前進()
        local 対象 = self:単項解析()
        if 型はシンボル(対象.tipo) then
            self:制約追加({ sym = "notop", ty = 対象.tipo })
            return 式値({ sym = "notop", ty = 対象.tipo }, "primary")
        end
        if 対象.tipo == "Boolean" then
            return 式値("Boolean", "primary",
                type(対象.valoro) == "boolean" and not 対象.valoro or nil)
        end
        型誤り(字句, "not requires Boolean, got " .. 対象.tipo)
    end
    local 前置結果 = self:前置演算を試みる(字句)
    if 前置結果 then
        return 前置結果
    end
    if 字句.kind == "IDENT" and self.makroj[字句.text] then
        local 方式 = self.makroj[字句.text]
        if 方式.kind == "fragment" and 方式.fragmento == "unary" then
            local 断片字句 = 字句
            断片合成("prefix", 方式, 断片字句, 字句.text)
            self:前進()
            local 引数型列 = {}
            -- 引数を持つ単項断片だけ括弧を引数として読む。0引数の単項断片の
            -- 後ろの括弧はオペランドの一部である（neg (1, 2)）。
            if #方式.parametroj > 0 then
                引数型列 = self:呼出し引数解析(字句.text, 断片字句, 方式)
            end
            self:呼出し照合(字句.text, 断片字句, 引数型列)
            local 対象 = self:単項解析()
            if 方式.fragmenta_operatoro == "-" then
                if 型はシンボル(対象.tipo) then
                    local 節 = { sym = "neg", ty = 対象.tipo }
                    self:制約追加(節)
                    return 式値(節, "primary")
                end
                if 符号可能判定(対象.tipo, self.precise) then
                    return 式値(対象.tipo, "primary")
                end
                型誤り(断片字句,
                    "unary fragment " .. 字句.text
                        .. " (-) is not defined for " .. 対象.tipo)
            else
                if 型はシンボル(対象.tipo) then
                    self:制約追加({ sym = "notop", ty = 対象.tipo })
                    return 式値("Boolean", "primary")
                end
                if 対象.tipo == "Boolean" then
                    return 式値("Boolean", "primary")
                end
                型誤り(断片字句,
                    "unary fragment " .. 字句.text
                        .. " (not) requires Boolean, got " .. 対象.tipo)
            end
        end
    end
    return self:変換解析()
end

-- transform の右オペランドは primary（単項マイナス付き可）だけであり、
-- 後続の transform 後置列は外側の左辺へ掛かる。
function 解析器:変換対象解析()
    if self:現在字句().kind == "MINUS" then
        self:前進()
        return self:変換対象解析()
    end
    local 左 = self:原子解析()
    -- 数値リテラルに続く識別子は暗黙の乗算として読む（2ahlength の形）
    local 前字句 = self.jxetonoj[self.pozicio - 1]
    local 次字句 = self:現在字句()
    if 前字句 and 前字句.kind == "NUMBER" and 次字句.kind == "IDENT"
            and not self.makroj[次字句.text]
            and not self.transformaj_operatoroj[次字句.text]
            and not 暗黙乗算不可語[次字句.text]
            and not 修飾語表[次字句.text] then
        local 右 = self:変換対象解析()
        return self:二項適用("*", 次字句, 左, 右, "secondary")
    end
    return 左
end

local function 変換可能判定(型)
    return 型 == "Pair" or 型 == "Path" or 型 == "Picture"
        or 型 == "Pen" or 型 == "Transform"
        or 型 == "Point" or 型 == "Vector" or 型 == "ClosedPath"
        or 型 == "UnknownElem"
end

-- transform 後置列: primary (scaled|shifted|... operand | 変換断片)*
function 解析器:変換解析()
    local 左 = self:原子解析()
    while true do
        local 字句 = self:現在字句()
        if 字句.kind == "IDENT" and self.transformaj_operatoroj[字句.text] then
            self:前進()
            local 必要型 = self.transformaj_operatoroj[字句.text]
            local 対象 = self:変換対象解析()
            if 型はシンボル(対象.tipo) or 型はシンボル(左.tipo) then
                self:制約追加({ sym = "operandok", op = 字句.text,
                    operand = 対象.tipo, required = 必要型, base = 左.tipo })
                if 型はシンボル(左.tipo) then
                    self:制約追加({ sym = "requiretransform", ty = 左.tipo })
                end
            else
                if 対象.tipo ~= 必要型 then
                    local 長さ拡大可 = self.precise
                        and (字句.text == "scaled" or 字句.text == "xscaled"
                            or 字句.text == "yscaled")
                        and 対象.tipo == "Length" and 左.tipo ~= "Transform"
                    if not 長さ拡大可 then
                        型誤り(字句, 字句.text .. " requires " .. 必要型
                            .. ", got " .. 対象.tipo)
                    end
                end
                if not 変換可能判定(左.tipo) then
                    型誤り(字句, 字句.text .. " is not defined for " .. 左.tipo)
                end
            end
            左 = 式値(左.tipo, "primary")
        elseif 字句.kind == "LBRACKET" then
            local 括弧字句 = self:前進()
            local 第1 = self:式解析()
            self:期待("COMMA", "expected ',' in interpolation")
            local 第2 = self:式解析()
            self:期待("RBRACKET", "expected ']' after interpolation")
            local 結果型 = nil
            if 型はシンボル(左.tipo) or 型はシンボル(第1.tipo)
                    or 型はシンボル(第2.tipo) then
                結果型 = { sym = "interp", scalar = 左.tipo,
                    a = 第1.tipo, b = 第2.tipo }
            elseif 左.tipo ~= "Numeric" then
                型誤り(括弧字句, "interpolation requires Numeric on the left, got "
                    .. 左.tipo)
            elseif 第1.tipo == 第2.tipo then
                結果型 = 第1.tipo
            elseif (第1.tipo == "Pair" or 第1.tipo == "Point"
                    or 第1.tipo == "Path" or 第1.tipo == "ClosedPath")
                    and (第2.tipo == "Pair" or 第2.tipo == "Point"
                        or 第2.tipo == "Path" or 第2.tipo == "ClosedPath") then
                結果型 = "Path"
            else
                型誤り(括弧字句, "interpolation operands must have "
                    .. "matching types, got " .. 第1.tipo .. " and " .. 第2.tipo)
            end
            左 = 式値(結果型, "primary")
        elseif 字句.kind == "IDENT" and 字句.text == "infont"
                and not self.makroj["infont"] then
            local 演算子字句 = self:前進()
            local 字体 = self:変換対象解析()
            if 型はシンボル(左.tipo) then
                self:制約追加({ sym = "require", ty = 左.tipo,
                    allowed = { "String" } })
            elseif 左.tipo ~= "String" then
                型誤り(演算子字句, "infont requires String on the left, got "
                    .. 左.tipo)
            end
            if 型はシンボル(字体.tipo) then
                self:制約追加({ sym = "require", ty = 字体.tipo,
                    allowed = { "String" } })
            elseif 字体.tipo ~= "String" then
                型誤り(演算子字句, "infont requires String font name, got "
                    .. 字体.tipo)
            end
            左 = 式値("Picture", "primary")
        elseif 字句.kind == "IDENT" and self.makroj[字句.text] then
            local 方式 = self.makroj[字句.text]
            if 方式.kind == "fragment" and 方式.fragmento == "transform" then
                local 断片字句 = 字句
                断片合成("value", 方式, 断片字句, 字句.text)
                self:前進()
                local 引数型列 = self:呼出し引数解析(
                    字句.text, 断片字句, 方式)
                self:呼出し照合(字句.text, 断片字句, 引数型列)
                if 型はシンボル(左.tipo) then
                    self:制約追加({ sym = "requiretransform", ty = 左.tipo })
                elseif not 変換可能判定(左.tipo) then
                    型誤り(断片字句, "transform fragment "
                        .. 字句.text .. " is not defined for " .. 左.tipo)
                end
                左 = 式値(左.tipo, "primary")
            else
                break
            end
        else
            break
        end
    end
    return 左
end

function 解析器:制約追加(節)
    self.制約[#self.制約 + 1] = 節
end

-- シンボリック型を引数割当てで解決する。解決できない場合は nil。
function 解析器:型解決(型, 割当て)
    if type(型) == "string" then
        return 型
    end
    if type(型) ~= "table" then
        return nil
    end
    local 種類 = 型.sym
    if 種類 == "var" then
        local 値 = 割当て[型.index]
        if 値 == false then
            return nil
        end
        return 値
    elseif 種類 == "bin" then
        local 左 = self:型解決(型.l, 割当て)
        local 右 = self:型解決(型.r, 割当て)
        if not 左 or not 右 then
            return nil
        end
        return 二項結果(型.op, 左, 右, self.precise)
    elseif 種類 == "neg" then
        local 対象型 = self:型解決(型.ty, 割当て)
        if 対象型 and 符号可能判定(対象型, self.precise) then
            return 対象型
        end
        return nil
    elseif 種類 == "boolop" then
        if self:型解決(型.l, 割当て) == "Boolean"
                and self:型解決(型.r, 割当て) == "Boolean" then
            return "Boolean"
        end
        return nil
    elseif 種類 == "typetest" then
        if self:型解決(型.ty, 割当て) then
            return "Boolean"
        end
        return nil
    elseif 種類 == "notop" then
        if self:型解決(型.ty, 割当て) == "Boolean" then
            return "Boolean"
        end
        return nil
    elseif 種類 == "compare" then
        local 左 = self:型解決(型.l, 割当て)
        local 右 = self:型解決(型.r, 割当て)
        if 左 == "UnknownElem" or 右 == "UnknownElem" then
            return "Boolean"
        end
        if not 左 or not 右 or 左 ~= 右 then
            return nil
        end
        local 次元 = self.precise and (左 == "Length" or 左 == "Angle")
        if 型.op == "=" or 型.op == "<>" then
            if 左 == "Numeric" or 左 == "String" or 左 == "Boolean" or 次元
                    or 型.op == "=" then
                return "Boolean"
            end
        elseif 左 == "Numeric" or 左 == "String" or 次元 then
            return "Boolean"
        end
        return nil
    elseif 種類 == "assign" then
        local 源 = self:型解決(型.src, 割当て)
        local 宛 = self:型解決(型.dst, 割当て)
        if 源 and 宛 and 代入可能(源, 宛, self.precise) then
            return 源
        end
        return nil
    elseif 種類 == "require" then
        local 対象型 = self:型解決(型.ty, 割当て)
        if 対象型 then
            for _, 許容 in ipairs(型.allowed) do
                if 対象型 == 許容 then
                    return 対象型
                end
            end
        end
        return nil
    elseif 種類 == "operandok" then
        local 対象型 = self:型解決(型.operand, 割当て)
        if 対象型 == 型.required then
            return 対象型
        end
        if self.precise and 対象型 == "Length"
                and (型.op == "scaled" or 型.op == "xscaled"
                    or 型.op == "yscaled") then
            local 基底 = self:型解決(型.base, 割当て)
            if 基底 and 基底 ~= "Transform" then
                return 対象型
            end
        end
        return nil
    elseif 種類 == "requiretransform" then
        local 対象型 = self:型解決(型.ty, 割当て)
        if 対象型 and 変換可能判定(対象型) then
            return 対象型
        end
        return nil
    elseif 種類 == "drawok" then
        local 対象型 = self:型解決(型.ty, 割当て)
        if not 対象型 then
            return nil
        end
        if self.precise then
            if 型.command == "fill" then
                return 対象型 == "ClosedPath" and 対象型 or nil
            end
            if 対象型 == "Path" or 対象型 == "ClosedPath"
                    or 対象型 == "Picture" then
                return 対象型
            end
            return nil
        end
        if 型.command == "fill" then
            if 対象型 == "Path" or 対象型 == "Pair" then
                return 対象型
            end
            return nil
        end
        if 対象型 == "Path" or 対象型 == "Picture" or 対象型 == "Pair" then
            return 対象型
        end
        return nil
    elseif 種類 == "join" then
        local 左 = self:型解決(型.l, 割当て)
        local 右 = self:型解決(型.r, 割当て)
        if not 左 or not 右 then
            return nil
        end
        if 右 == "Cycle" then
            local 可 = self.precise
                and (左 == "Path" or 左 == "ClosedPath") or 左 == "Path"
            return 可 and "Path" or nil
        end
        if self:経路点判定(左) and self:経路点判定(右) then
            return "Path"
        end
        return nil
    elseif 種類 == "cycleleft" then
        local 対象型 = self:型解決(型.ty, 割当て)
        local 可 = self.precise
            and (対象型 == "Path" or 対象型 == "ClosedPath")
            or 対象型 == "Path"
        return 可 and 対象型 or nil
    elseif 種類 == "directionok" then
        local 対象型 = self:型解決(型.ty, 割当て)
        if self.precise then
            return 対象型 == "Vector" and 対象型 or nil
        end
        return 対象型 == "Pair" and 対象型 or nil
    elseif 種類 == "ifjoin" then
        local 甲 = self:型解決(型.a, 割当て)
        local 乙 = self:型解決(型.b, 割当て)
        if not 甲 or not 乙 then
            return nil
        end
        if 甲 == 乙 then
            return 甲
        end
        local 点型表 = { Pair = true, Point = true }
        local 経路型表 = { Path = true, ClosedPath = true }
        if (点型表[甲] or 経路型表[甲]) and (点型表[乙] or 経路型表[乙]) then
            return "Path"
        end
        return nil
    elseif 種類 == "interp" then
        local 斯カラー = self:型解決(型.scalar, 割当て)
        if 斯カラー ~= "Numeric" then
            return nil
        end
        local 甲 = self:型解決(型.a, 割当て)
        local 乙 = self:型解決(型.b, 割当て)
        if not 甲 or not 乙 then
            return nil
        end
        if 甲 == 乙 then
            return 甲
        end
        local 点型表 = { Pair = true, Point = true }
        local 経路型表 = { Path = true, ClosedPath = true }
        if (点型表[甲] or 経路型表[甲]) and (点型表[乙] or 経路型表[乙]) then
            return "Path"
        end
        return nil
    elseif 種類 == "callarg" then
        local 対象型 = self:型解決(型.node, 割当て)
        if not 対象型 then
            return nil
        end
        for _, 解 in ipairs(型.scheme.solvoj) do
            local 必要 = 解.parametroj[型.index]
            if 必要 == nil or 代入可能(対象型, 必要, self.precise) then
                return 対象型
            end
        end
        return nil
    elseif 種類 == "callresult" then
        local 実引数型 = {}
        for i, 節 in ipairs(型.args) do
            local 解決値 = self:型解決(節, 割当て)
            if not 解決値 then
                return nil
            end
            実引数型[i] = 解決値
        end
        local 結果集合 = {}
        local 結果数 = 0
        for _, 解 in ipairs(型.scheme.solvoj) do
            local 一致 = true
            for i = 1, #実引数型 do
                local 必要 = 解.parametroj[i]
                if 必要 ~= nil
                        and not 代入可能(実引数型[i], 必要, self.precise) then
                    一致 = false
                    break
                end
            end
            if 一致 and not 結果集合[解.rezulto] then
                結果集合[解.rezulto] = true
                結果数 = 結果数 + 1
            end
        end
        if 結果数 == 1 then
            for 結果値 in pairs(結果集合) do
                return 結果値
            end
        end
        return nil
    elseif 種類 == "builtinresult" then
        local 実引数型 = {}
        for i, 節 in ipairs(型.args) do
            local 解決値 = self:型解決(節, 割当て)
            if not 解決値 then
                return nil
            end
            実引数型[i] = 解決値
        end
        local 署名列 = self.enkonstruitaj_funkcioj[型.name]
        if not 署名列 then
            return nil
        end
        for _, 署名 in ipairs(署名列) do
            if #実引数型 == #署名.parametroj then
                local 一致 = true
                for i = 1, #実引数型 do
                    if not 代入可能(実引数型[i], 署名.parametroj[i], self.precise) then
                        一致 = false
                        break
                    end
                end
                if 一致 then
                    return 署名.rezulto
                end
            end
        end
        return nil
    end
    return nil
end

local function 制約変数収集(節, 集合)
    if type(節) == "table" then
        if 節.sym == "var" then
            集合[節.index] = true
            return
        end
        for _, 値 in pairs(節) do
            制約変数収集(値, 集合)
        end
    end
end

-- 制約を解いて引数型の割当て（解）の集合を求める。
-- 結果節が文字列の場合はそのまま結果型として使う。固定対象節が
-- ある場合は解ごとに解決して fiksa_celtipo へ入れる。
-- 解が多すぎる場合は上限を超えたことを表す特別な値を返す。
function 解析器:制約を解く(引数数, 結果節, 固定対象節)
    local 制約表 = {}
    local 使用変数 = {}
    for _, 節 in ipairs(self.制約) do
        local 集合 = {}
        制約変数収集(節, 集合)
        制約表[#制約表 + 1] = { 節 = 節, 変数 = 集合 }
        for 変数 in pairs(集合) do
            使用変数[変数] = true
        end
    end
    if type(結果節) == "table" then
        制約変数収集(結果節, 使用変数)
    end
    if type(固定対象節) == "table" then
        制約変数収集(固定対象節, 使用変数)
    end
    local 解集合 = {}
    local 割当て = {}
    local 割当済み = {}
    local 超過 = false
    local function 整合(深さ)
        for _, 項目 in ipairs(制約表) do
            local 全て割当て済み = true
            for 変数 in pairs(項目.変数) do
                if not 割当済み[変数] then
                    全て割当て済み = false
                    break
                end
            end
            if 全て割当て済み and not self:型解決(項目.節, 割当て) then
                return false
            end
        end
        return true
    end
    local function 探索(位置)
        if 超過 then
            return
        end
        if 位置 > 引数数 then
            local 結果型 = 結果節
            if type(結果節) == "table" then
                結果型 = self:型解決(結果節, 割当て)
                if not 結果型 then
                    return
                end
            end
            local 解 = { parametroj = {}, rezulto = 結果型 }
            for i = 1, 引数数 do
                if 使用変数[i] then
                    解.parametroj[i] = 割当て[i]
                end
            end
            if 固定対象節 ~= nil then
                local 固定値
                if type(固定対象節) == "table" then
                    固定値 = self:型解決(固定対象節, 割当て)
                else
                    固定値 = 固定対象節
                end
                if not 固定値 then
                    return
                end
                解.fiksa_celtipo = 固定値
            end
            解集合[#解集合 + 1] = 解
            if #解集合 > 最大推論試行数 then
                超過 = true
            end
            return
        end
        if not 使用変数[位置] then
            割当済み[位置] = true
            探索(位置 + 1)
            割当済み[位置] = nil
            return
        end
        for _, 候補 in ipairs(self.valor_tipoj) do
            割当て[位置] = 候補
            割当済み[位置] = true
            if 整合(位置) then
                探索(位置 + 1)
            end
            割当済み[位置] = nil
            割当て[位置] = nil
            if 超過 then
                return
            end
        end
    end
    探索(1)
    if 超過 then
        return nil
    end
    return 解集合
end

function 解析器:署名照合(名前, 字句, 引数型列)
    for _, 引数型 in ipairs(引数型列) do
        if 型はシンボル(引数型) then
            local 節 = { sym = "builtinresult", name = 名前, args = 引数型列 }
            self:制約追加(節)
            return 節
        end
    end
    local 署名列 = self.enkonstruitaj_funkcioj[名前]
    for _, 署名 in ipairs(署名列) do
        if #引数型列 == #署名.parametroj then
            local 一致 = true
            for i = 1, #引数型列 do
                if not 代入可能(引数型列[i], 署名.parametroj[i], self.precise) then
                    一致 = false
                    break
                end
            end
            if 一致 then
                return 署名.rezulto
            end
        end
    end
    local 描画済み = {}
    for _, 署名 in ipairs(署名列) do
        描画済み[#描画済み + 1] = "(" .. table.concat(署名.parametroj, ", ")
            .. ") -> " .. 署名.rezulto
    end
    型誤り(字句, 名前 .. "(" .. table.concat(引数型列, ", ")
        .. ") matches no built-in signature: " .. table.concat(描画済み, "; "))
end

function 解析器:組込呼出し(名前, 字句)
    local 引数型列 = self:引数解析()
    return 式値(self:署名照合(名前, 字句, 引数型列), "atom")
end

function 解析器:添字を読む(名前字句, 配列型)
    local 次数 = 配列型 and tonumber(配列型:match("^Array(%d+):")) or nil
    local 要素型 = 配列型 and 配列型:match("^Array%d+:(.*)$") or nil
    local 読んだ = 0
    while self:現在字句().kind == "LBRACKET" do
        self:前進()
        local 添字 = self:式解析()
        if 型はシンボル(添字.tipo) then
            self:制約追加({ sym = "require", ty = 添字.tipo,
                allowed = { "Numeric" } })
        elseif 添字.tipo ~= "Numeric" then
            if 要素型 == nil or 要素型 == "UnknownElem"
                    or (self.型テスト中 or 0) > 0 then
                不明送出(名前字句, "array subscript type cannot be determined for "
                    .. 名前字句.text)
            end
            型誤り(名前字句, "array subscript requires Numeric, got "
                .. 添字.tipo)
        end
        self:期待("RBRACKET", "expected ']' after array subscript")
        読んだ = 読んだ + 1
    end
    if 次数 and 読んだ ~= 次数 then
        型誤り(名前字句, 名前字句.text .. " expects " .. 次数
            .. " subscript(s), got " .. 読んだ)
    end
    return 要素型, 読んだ
end

function 解析器:原子解析()
    local 字句 = self:現在字句()
    if self:記号断片を展開() then
        字句 = self:現在字句()
    end

    if 字句.kind == "NUMBER" then
        local 単位名候補 = nil
        if 字句.unuo then
            for _, 単位名 in ipairs({ "deg", "pt", "bp", "mm", "cm", "in" }) do
                if #字句.text > #単位名
                        and 字句.text:sub(-#単位名) == 単位名 then
                    単位名候補 = 単位名
                end
            end
        end
        if 単位名候補 and self:演算子束縛を検索(単位名候補) then
            -- 明示的な束縛が単位より優先する（精密モードでも同じ）
            local 数値部 = 字句.text:sub(1, #字句.text - #単位名候補)
            local 新字句 = {
                kind = "NUMBER", text = 数値部, line = 字句.line,
                column = 字句.column, file = 字句.file,
                first = 字句.first, last = 字句.first + #数値部 - 1,
            }
            self.jxetonoj[self.pozicio] = 新字句
            table.insert(self.jxetonoj, self.pozicio + 1, {
                kind = "IDENT", text = 単位名候補, line = 字句.line,
                column = 字句.column, file = 字句.file,
                first = 字句.first + #数値部, last = 字句.last,
            })
            字句 = 新字句
        end
        self:前進()
        if self.precise and 字句.unuo then
            return 式値(字句.unuo, "atom")
        end
        return 式値("Numeric", "atom", tonumber(字句.text))
    end

    if 字句.kind == "STRING" then
        self:前進()
        return 式値("String", "atom", 文字列字句値(字句))
    end

    local 開き名 = nil
    if 字句.kind == "LPAREN" then
        開き名 = "("
    elseif 字句.kind == "IDENT" and self.開き束縛[字句.text] then
        開き名 = 字句.text
    end
    if 開き名 then
        self:前進()
        -- 括弧内では `and` の抑止を解く（controls の数量の中の括弧式のため）
        local 保存抑止 = self.sen_and
        self.sen_and = false
        local 最初 = self:式解析()
        if self:現在字句().kind == "COMMA" then
            local 部分列 = { 最初 }
            while self:現在字句().kind == "COMMA" do
                self:前進()
                部分列[#部分列 + 1] = self:式解析()
            end
            self:閉じ記号を期待(開き名)
            self.sen_and = 保存抑止
            if #部分列 == 2 then
                if 型はシンボル(部分列[1].tipo) or 型はシンボル(部分列[2].tipo) then
                    local 許容座標 = self.precise and { "Numeric", "Length" }
                        or { "Numeric" }
                    for _, 部分 in ipairs(部分列) do
                        if 型はシンボル(部分.tipo) then
                            self:制約追加({ sym = "require", ty = 部分.tipo,
                                allowed = 許容座標 })
                        end
                    end
                    return 式値(self.precise and "Point" or "Pair", "atom")
                end
                if 部分列[1].tipo == "UnknownElem"
                        or 部分列[2].tipo == "UnknownElem" then
                    local 他型1 = 部分列[1].tipo
                    local 他型2 = 部分列[2].tipo
                    local 数値可 = function(型)
                        return 型 == "Numeric" or 型 == "UnknownElem"
                            or (self.precise and 型 == "Length")
                    end
                    if 数値可(他型1) and 数値可(他型2) then
                        不明送出(字句, "pair literal coordinate depends on "
                            .. "the element type of an implicit array")
                    end
                end
                if self.precise then
                    local function 座標可(型)
                        return 型 == "Numeric" or 型 == "Length"
                    end
                    if 座標可(部分列[1].tipo) and 座標可(部分列[2].tipo) then
                        return 式値("Point", "atom")
                    end
                    型誤り(字句,
                        "pair literal in precise mode requires Numeric or Length "
                            .. "coordinates, got " .. 部分列[1].tipo .. " and "
                            .. 部分列[2].tipo)
                end
                if 部分列[1].tipo == "Numeric" and 部分列[2].tipo == "Numeric" then
                    return 式値("Pair", "atom")
                end
                型誤り(字句, "pair literal requires Numeric coordinates, got "
                    .. 部分列[1].tipo .. " and " .. 部分列[2].tipo)
            elseif #部分列 == 3 then
                for _, 部分 in ipairs(部分列) do
                    if 型はシンボル(部分.tipo) then
                        self:制約追加({ sym = "require", ty = 部分.tipo,
                            allowed = { "Numeric" } })
                    elseif 部分.tipo ~= "Numeric" then
                        型誤り(字句, "color literal requires Numeric parts")
                    end
                end
                return 式値("Color", "atom")
            elseif #部分列 == 4 then
                for _, 部分 in ipairs(部分列) do
                    if 型はシンボル(部分.tipo) then
                        self:制約追加({ sym = "require", ty = 部分.tipo,
                            allowed = { "Numeric" } })
                    elseif 部分.tipo ~= "Numeric" then
                        型誤り(字句, "cmykcolor literal requires Numeric parts")
                    end
                end
                return 式値("CmykColor", "atom")
            end
            型誤り(字句, "unsupported literal arity: " .. #部分列)
        end
        self:閉じ記号を期待(開き名)
        self.sen_and = 保存抑止
        return 式値(最初.tipo, "atom")
    end

    if 字句.kind == "LBRACE" then
        不明送出(字句, "direction specifier is outside the minimal checked subset")
    end

    if 字句.kind == "IDENT" and 字句.text == "begingroup" then
        return 式値(self:群解析(true), "atom")
    end

    if 字句.kind == "IDENT" then
        local 前置結果 = self:前置演算を試みる(字句)
        if 前置結果 then
            return 前置結果
        end
        local 語 = 字句.text
        self:前進()
        -- 空白で区切られたドット付き名前の再構成（km . a 5 の形）
        while self:現在字句().kind == "IDENT" do
            local 合成名 = 語 .. "." .. self:現在字句().text
            if self.medio[合成名] or self.makroj[合成名] then
                語 = 合成名
                self:前進()
            else
                break
            end
        end
        if 語 == "true" or 語 == "false" then
            return 式値("Boolean", "atom")
        end
        if 語 == "cycle" then
            return 式値("Cycle", "atom")
        end
        if 語 == "btex" or 語 == "verbatimtex" then
            if not self:終端まで飛ばす("etex") then
                構文誤り(字句, "expected etex to close " .. 語)
            end
            return 式値("Picture", "atom")
        end
        if 語 == "if" then
            return self:式if解析(字句)
        end
        if 語 == "for" then
            return self:式for解析(字句)
        end
        if self.precise and (語 == "point" or 語 == "vector")
                and self:現在字句().kind == "LPAREN" then
            self:前進()
            local 最初 = self:式解析()
            self:期待("COMMA", "expected ',' in " .. 語 .. " constructor")
            local 二番目 = self:式解析()
            self:期待("RPAREN", "expected ')' after " .. 語 .. " constructor")
            local function 座標可(型)
                return 型 == "Numeric" or 型 == "Length"
            end
            for _, 対象 in ipairs({ 最初, 二番目 }) do
                if 型はシンボル(対象.tipo) then
                    self:制約追加({ sym = "require", ty = 対象.tipo,
                        allowed = { "Numeric", "Length" } })
                end
            end
            if not 型はシンボル(最初.tipo) and not 型はシンボル(二番目.tipo)
                    and not (座標可(最初.tipo) and 座標可(二番目.tipo)) then
                型誤り(字句, 語 .. " constructor requires Numeric or Length "
                    .. "coordinates, got " .. 最初.tipo .. " and " .. 二番目.tipo)
            end
            return 式値(語 == "point" and "Point" or "Vector", "atom")
        end
        local 検索方式2, 検索接尾2 = self:方式を検索(語)
        if 検索方式2 then
            local 方式 = 検索方式2
            if 方式.kind == "fragment" then
                断片合成("value-expected", 方式, 字句, 語)
            end
            if 方式.formo == "bare" and #方式.parametroj == 1 then
                local 次字句 = self:現在字句()
                if 次字句.text == "else" or 次字句.text == "elseif"
                        or 次字句.text == "fi" then
                    return 式値({ sym = "pendingcall", scheme = 方式,
                        name = 語 }, "atom")
                end
            end
            if 方式.havas_dinamikan then
                local 型列, 字句引数, 接尾引数 = self:呼出し引数解析(
                    語, 字句, 方式)
                local 動的結果 = self:動的呼出し(
                    語, 字句, 方式, 型列, 字句引数, 接尾引数, 検索接尾2)
                if 動的結果 == "Void" then
                    型誤り(字句, "statement macro " .. 語
                        .. " cannot be used as an expression")
                end
                return 式値(動的結果, "atom")
            end
            local 引数型列 = self:呼出し引数解析(語, 字句, 方式)
            local 結果型 = self:呼出し照合(語, 字句, 引数型列)
            if 結果型 == "Void" then
                型誤り(字句, "statement macro " .. 語
                    .. " cannot be used as an expression")
            end
            local 静的値 = nil
            if 方式.korpaj_jxetonoj and not 方式.havas_dinamikan
                    and type(結果型) == "string" then
                local 評価結果 = self:マクロを静的評価(語, 方式,
                    self.最後引数値列 or {}, self.最後字句引数 or {})
                if 評価結果 and 評価結果.tipo == 結果型 then
                    静的値 = 評価結果.valo
                end
            end
            return 式値(結果型, "atom", 静的値)
        end
        if self:現在字句().kind == "LPAREN" and self.enkonstruitaj_funkcioj[語] then
            return self:組込呼出し(語, 字句)
        end
        if self:現在字句().kind == "LPAREN" then
            不明送出(字句, "function/macro call " .. 語
                .. "(...) is outside the minimal checked subset")
        end
        if self:現在字句().kind == "NUMBER" then
            local 配列型 = self.medio[語]
            if type(配列型) == "string" and 配列型:match("^Array%d+:") then
                local 次数 = tonumber(配列型:match("^Array(%d+):"))
                local 要素型 = 配列型:match("^Array%d+:(.*)$")
                self:前進()
                if 次数 ~= 1 then
                    型誤り(字句, 語 .. " expects " .. 次数
                        .. " subscript(s), got 1")
                end
                return 式値(要素型, "atom")
            end
        end
        if self:現在字句().kind == "LBRACKET" then
            local 配列型 = self.medio[語]
            if type(配列型) == "string" and 配列型:match("^Array%d+:") then
                return 式値(self:添字を読む(字句, 配列型), "atom")
            end
            if 配列型 == nil then
                local _, 次数 = self:添字を読む(字句, nil)
                self.medio[語] = "Array" .. 次数 .. ":UnknownElem"
                return 式値("UnknownElem", "atom")
            end
            不明送出(字句, "array access " .. 語
                .. "[...] is outside the minimal checked subset")
        end
        do
            local 数字位置 = 語:find("%d")
            if 数字位置 and 数字位置 > 1 then
                local 基底型 = self.medio[語:sub(1, 数字位置 - 1)]
                if type(基底型) == "string" and 基底型:match("^Array%d+:") then
                    local 次数 = tonumber(基底型:match("^Array(%d+):"))
                    if 次数 ~= 1 then
                        型誤り(字句, 語 .. " expects " .. 次数
                            .. " subscript(s), got 1")
                    end
                    return 式値(基底型:match("^Array%d+:(.*)$"), "atom")
                end
            end
        end
        local 環境型 = self.medio[語]
        if 環境型 then
            return 式値(環境型, "atom",
                環境型 == "String" and self.文字列値[語] or nil)
        end
        local 組込型 = self.enkonstruitaj_valoroj[語]
        if 組込型 then
            return 式値(組込型, "atom",
                語 == "true" and true or 語 == "false" and false or nil)
        end
        if (self.型テスト中 or 0) > 0 then
            self.medio[語] = "UnknownElem"
            return 式値("UnknownElem", "atom")
        end
        不明送出(字句, "undeclared identifier " .. 語
            .. " (may be defined by a macro or external definition)")
    end

    if 字句.kind == "SYMBOL" and 字句.text == "?" then
        self:前進()
        return 式値("Numeric", "atom")
    end

    if 字句.kind == "SYMBOL" then
        self:範囲外拒否(字句, "expression")
    end

    構文誤り(字句, "unexpected " .. string.format("%q", 字句.text)
        .. " in expression")
end

-- ---------------------------------------------------------------------------
-- 静的マクロ評価（§13）
--
-- 引数の値が静的に確定しているマクロ呼出しについて、本体を有界に
-- 実行して結果の静的値を求める。対象は文字列・数値・真理値の式と
-- 代入・分岐・forever ループだけに限る（`generisize` のような
-- 文字列変換マクロが典型）。対応しない構成を含む本体は対象外とし、
-- 呼出し側は従来どおり型だけを用いる（「不明」にはしない）。
-- ---------------------------------------------------------------------------

local function 評価中止()
    error({ __静的評価中止 = true }, 0)
end

local function 評価脱出()
    error({ __静的評価脱出 = true }, 0)
end

local 評価禁止語 = {
    ["for"] = true, forsuffixes = true, draw = true, fill = true,
    drawarrow = true, image = true, begingroup = true, endgroup = true,
    scantokens = true, input = true, def = true, vardef = true,
    primarydef = true, secondarydef = true, tertiarydef = true,
    pickup = true, shipout = true, addto = true, interim = true,
    let = true, show = true, message = true, errmessage = true,
    nullpicture = true, path = true, picture = true, pen = true,
    color = true, pair = true, transform = true, cycle = true,
}

-- 静的評価の対象になる方式か（suffix 引数・後缀マクロ・遅延登録は除く）
local function 評価可能方式(方式)
    if not 方式 or not 方式.korpaj_jxetonoj or 方式.deferred
            or 方式.suffix_param then
        return false
    end
    if 方式.kind ~= "vardef" and 方式.kind ~= "def" then
        return false
    end
    for _, 引数 in ipairs(方式.parametroj) do
        if 引数.kind == "suffix" then
            return false
        end
    end
    return true
end

local function 評価子(字句列)
    return { 字句列 = 字句列, 位置 = 1 }
end

local function 評価現在(子)
    return 子.字句列[子.位置]
        or { kind = "EOF", text = "", line = 0, column = 0, first = 0, last = 0 }
end

local function 評価前進(子)
    local 字句 = 評価現在(子)
    if 子.位置 <= #子.字句列 then
        子.位置 = 子.位置 + 1
    end
    return 字句
end

local function 評価次(子)
    return 子.字句列[子.位置 + 1] or 評価現在(子)
end

-- 環境: { 値 = {名前 -> {tipo, valo}}, 局所 = {名前 -> true}, 步数 }
local function 評価歩(環)
    環.步数 = 環.步数 + 1
    if 環.步数 > 200000 then
        評価中止()
    end
end

local function 値の型(値)
    if type(値) == "string" then
        return "String"
    elseif type(値) == "number" then
        return "Numeric"
    elseif type(値) == "boolean" then
        return "Boolean"
    end
    return nil
end

-- 字句列を条件部と本体部の切れ目（深さ0の終端語）で切る。
-- 対象語は if 系/反復系の開始語と対応する終了語。
local 評価開始語 = {
    ["if"] = "fi", ["for"] = "endfor", forsuffixes = "endfor",
    forever = "endfor",
}

local function 評価区間を探す(子, 終端集合)
    -- 現在位置から、括弧深0・開始語深0で終端集合の語に出会う位置を返す
    local 括弧深 = 0
    local 開始深 = 0
    for i = 子.位置, #子.字句列 do
        local 字句 = 子.字句列[i]
        if 字句.kind == "LPAREN" or 字句.kind == "LBRACKET"
                or 字句.kind == "LBRACE" then
            括弧深 = 括弧深 + 1
        elseif 字句.kind == "RPAREN" or 字句.kind == "RBRACKET"
                or 字句.kind == "RBRACE" then
            括弧深 = 括弧深 - 1
        elseif 括弧深 == 0 then
            if 評価開始語[字句.text] then
                開始深 = 開始深 + 1
            elseif 字句.text == "fi" or 字句.text == "endfor" then
                if 開始深 == 0 then
                    if 終端集合[字句.text] then
                        return i
                    end
                else
                    開始深 = 開始深 - 1
                end
            elseif 開始深 == 0 and (字句.text == "elseif"
                    or 字句.text == "else") then
                if 終端集合[字句.text] then
                    return i
                end
            end
        end
    end
    return nil
end

local function 評価区間字句列(字句列, 開始, 終了前)
    local 列 = {}
    for i = 開始, 終了前 - 1 do
        列[#列 + 1] = 字句列[i]
    end
    return 列
end

local 評価式解析, 評価文列実行, 評価マクロ呼出し

local function 評価変数を読む(環, 名前)
    local 項目 = 環.値[名前]
    if not 項目 or 項目.valo == nil then
        評価中止()
    end
    return 項目.valo
end

local function 評価変数へ書く(環, 名前, 値)
    local 型 = 値の型(値)
    if not 型 then
        評価中止()
    end
    環.値[名前] = { tipo = 型, valo = 値 }
end

-- text 引数の字句列を現在の環境で式として評価する
local function 評価text式(環, 字句列)
    if not 字句列 or #字句列 == 0 then
        評価中止()
    end
    local 子 = 評価子(字句列)
    local 値 = 評価式解析(環, 子)
    if 子.位置 <= #字句列 then
        -- 残りがセミコロンだけなら許容する
        while 子.位置 <= #字句列 do
            if 評価現在(子).kind ~= "SEMICOLON" then
                評価中止()
            end
            評価前進(子)
        end
    end
    return 値
end

-- 括弧内（開きは消費済み）のマクロ引数を、方式の種別に沿って読む
local function 評価括弧引数を読む(環, 子, 方式, 字句引数表)
    local 引数値表 = {}
    if 子.位置 > #子.字句列 then
        評価中止()
    end
    for i, 引数 in ipairs(方式.parametroj) do
        if i > 1 then
            if 評価現在(子).kind == "COMMA" then
                評価前進(子)
            elseif 評価現在(子).kind ~= "RPAREN" then
                評価中止()
            end
        end
        if 引数.kind == "text" then
            local 列 = {}
            local 深さ = 0
            while true do
                local 字句 = 評価現在(子)
                if 字句.kind == "EOF" then
                    評価中止()
                end
                if 深さ == 0 and (字句.kind == "COMMA"
                        or 字句.kind == "RPAREN") then
                    break
                end
                if 字句.kind == "LPAREN" or 字句.kind == "LBRACKET"
                        or 字句.kind == "LBRACE" then
                    深さ = 深さ + 1
                elseif 字句.kind == "RPAREN" or 字句.kind == "RBRACKET"
                        or 字句.kind == "RBRACE" then
                    深さ = 深さ - 1
                end
                列[#列 + 1] = 字句
                評価前進(子)
            end
            字句引数表[引数.nomo] = 列
            引数値表[i] = 列
        elseif 引数.kind == "suffix" then
            評価中止()
        else
            引数値表[i] = 評価式解析(環, 子)
        end
    end
    if 評価現在(子).kind == "RPAREN" then
        評価前進(子)
    elseif #方式.parametroj > 0 then
        評価中止()
    end
    return 引数値表
end

-- 実際の式解析群（相互再帰のため一括で定義する）
local 下位式解析群 = {}

local function 評価単項(環, 子)
    評価歩(環)
    local 字句 = 評価現在(子)
    if 字句.kind == "MINUS" then
        評価前進(子)
        local 値 = 下位式解析群.単項(環, 子)
        if type(値) ~= "number" then
            評価中止()
        end
        return -値
    end
    if 字句.text == "not" then
        評価前進(子)
        local 値 = 下位式解析群.単項(環, 子)
        if type(値) ~= "boolean" then
            評価中止()
        end
        return not 値
    end
    if 字句.text == "length" then
        評価前進(子)
        local 値 = 下位式解析群.単項(環, 子)
        if type(値) == "string" then
            return #値
        elseif type(値) == "number" then
            return math.abs(値)
        end
        評価中止()
    end
    if 字句.text == "substring" then
        評価前進(子)
        if 評価現在(子).kind ~= "LPAREN" then
            評価中止()
        end
        評価前進(子)
        local 開始 = 下位式解析群.式(環, 子)
        if 評価現在(子).kind ~= "COMMA" then
            評価中止()
        end
        評価前進(子)
        local 終了 = 下位式解析群.式(環, 子)
        if 評価現在(子).kind ~= "RPAREN" then
            評価中止()
        end
        評価前進(子)
        if 評価現在(子).text ~= "of" then
            評価中止()
        end
        評価前進(子)
        if 評価現在(子).text == "reverse" then
            評価中止()
        end
        local 対象 = 下位式解析群.単項(環, 子)
        if type(対象) ~= "string" or type(開始) ~= "number"
                or type(終了) ~= "number" then
            評価中止()
        end
        local 甲 = math.max(0, math.min(#対象, math.floor(開始)))
        local 乙 = math.max(甲, math.min(#対象, math.floor(終了)))
        return 対象:sub(甲 + 1, 乙)
    end
    if 字句.text == "incr" or 字句.text == "decr" then
        local 増分 = 字句.text == "incr" and 1 or -1
        評価前進(子)
        local 名前字句 = 評価現在(子)
        if 名前字句.kind ~= "IDENT" then
            評価中止()
        end
        評価前進(子)
        local 現在 = 評価変数を読む(環, 名前字句.text)
        if type(現在) ~= "number" then
            評価中止()
        end
        local 新値 = 現在 + 増分
        評価変数へ書く(環, 名前字句.text, 新値)
        return 新値
    end
    if 字句.text == "str" then
        評価前進(子)
        local 名前字句 = 評価現在(子)
        if 名前字句.kind == "IDENT" and 評価次(子).kind ~= "LPAREN" then
            評価前進(子)
            return 名前字句.text
        end
        評価中止()
    end
    return 下位式解析群.原子(環, 子)
end

function 下位式解析群.原子(環, 子)
    評価歩(環)
    local 字句 = 評価現在(子)
    if 字句.kind == "NUMBER" then
        評価前進(子)
        local 値 = tonumber(字句.text)
        if 値 == nil then
            評価中止()
        end
        return 値
    end
    if 字句.kind == "STRING" then
        評価前進(子)
        return 文字列字句値(字句)
    end
    if 字句.kind == "LPAREN" then
        評価前進(子)
        local 値 = 下位式解析群.式(環, 子)
        if 評価現在(子).kind ~= "RPAREN" then
            評価中止()
        end
        評価前進(子)
        return 値
    end
    if 字句.text == "if" then
        -- 式 if: 分岐を字句列に切り分け、選んだ枝だけ評価する
        評価前進(子)
        local 枝列 = {}
        local 現在条件 = nil
        while true do
            if 現在条件 ~= nil or #枝列 == 0 then
                -- ':' での切断は区間探索では扱えないため直接走査する
                local 括弧深, 開始深 = 0, 0
                local 条件列 = {}
                local 見つけた = false
                while 子.位置 <= #子.字句列 do
                    local 字2 = 評価現在(子)
                    if 字2.kind == "LPAREN" or 字2.kind == "LBRACKET"
                            or 字2.kind == "LBRACE" then
                        括弧深 = 括弧深 + 1
                    elseif 字2.kind == "RPAREN" or 字2.kind == "RBRACKET"
                            or 字2.kind == "RBRACE" then
                        括弧深 = 括弧深 - 1
                    elseif 括弧深 == 0 and 字2.text == "if" then
                        開始深 = 開始深 + 1
                    elseif 括弧深 == 0 and 字2.text == "fi" then
                        if 開始深 == 0 then
                            評価中止()
                        end
                        開始深 = 開始深 - 1
                    elseif 括弧深 == 0 and 開始深 == 0
                            and 字2.kind == "COLON" then
                        見つけた = true
                        break
                    end
                    条件列[#条件列 + 1] = 字2
                    評価前進(子)
                end
                if not 見つけた then
                    評価中止()
                end
                評価前進(子) -- ':'
                現在条件 = 条件列
            end
            local 終端位置 = 評価区間を探す(子, { ["elseif"] = true, ["else"] = true, fi = true })
            if not 終端位置 then
                評価中止()
            end
            local 本体列 = 評価区間字句列(子.字句列, 子.位置, 終端位置)
            枝列[#枝列 + 1] = { 条件 = 現在条件, 本体 = 本体列 }
            現在条件 = nil
            子.位置 = 終端位置
            local 語 = 評価現在(子).text
            評価前進(子)
            if 語 == "fi" then
                break
            elseif 語 == "else" then
                if 評価現在(子).kind ~= "COLON" then
                    評価中止()
                end
                評価前進(子)
                local 終端2 = 評価区間を探す(子, { fi = true })
                if not 終端2 then
                    評価中止()
                end
                枝列[#枝列 + 1] = {
                    条件 = nil,
                    本体 = 評価区間字句列(子.字句列, 子.位置, 終端2),
                }
                子.位置 = 終端2 + 1
                break
            end
            -- elseif: 次の条件を読み直す
        end
        for _, 枝 in ipairs(枝列) do
            if 枝.条件 == nil then
                return 評価text式(環, 枝.本体)
            end
            local 条件値 = 評価text式(環, 枝.条件)
            if type(条件値) ~= "boolean" then
                評価中止()
            end
            if 条件値 then
                return 評価text式(環, 枝.本体)
            end
        end
        評価中止()
    end
    if 字句.kind == "IDENT" then
        local 名前 = 字句.text
        if 名前 == "true" then
            評価前進(子)
            return true
        end
        if 名前 == "false" then
            評価前進(子)
            return false
        end
        if 名前 == "infinity" then
            評価前進(子)
            return math.huge
        end
        -- text 引数名（str_prefix の cond 等）
        if 環.text値 and 環.text値[名前] then
            評価前進(子)
            return 評価text式(環, 環.text値[名前])
        end
        local 方式 = 環.解析器.makroj[名前]
        if 評価可能方式(方式) then
            評価前進(子)
            return 評価マクロ呼出し(環, 子, 名前, 方式)
        end
        if 環.値[名前] then
            評価前進(子)
            return 評価変数を読む(環, 名前)
        end
        評価中止()
    end
    評価中止()
end

local function 評価比較(環, 子)
    local 左 = 下位式解析群.単項(環, 子)
    -- 乗除
    while true do
        local 字句 = 評価現在(子)
        if 字句.kind == "STAR" or 字句.kind == "SLASH" then
            評価前進(子)
            local 右 = 下位式解析群.単項(環, 子)
            if type(左) ~= "number" or type(右) ~= "number" then
                評価中止()
            end
            if 字句.kind == "STAR" then
                左 = 左 * 右
            else
                if 右 == 0 then
                    評価中止()
                end
                左 = 左 / 右
            end
        else
            break
        end
    end
    return 左
end

local function 評価加減(環, 子)
    local 左 = 評価比較(環, 子)
    while true do
        local 字句 = 評価現在(子)
        if 字句.kind == "PLUS" or 字句.kind == "MINUS"
                or 字句.kind == "AMPERSAND" then
            評価前進(子)
            local 右 = 評価比較(環, 子)
            if 字句.kind == "AMPERSAND" then
                if type(左) ~= "string" or type(右) ~= "string" then
                    評価中止()
                end
                左 = 左 .. 右
            else
                if type(左) ~= "number" or type(右) ~= "number" then
                    評価中止()
                end
                左 = 字句.kind == "PLUS" and 左 + 右 or 左 - 右
            end
        else
            break
        end
    end
    return 左
end

local function 評価関係式(環, 子)
    local 左 = 評価加減(環, 子)
    while true do
        local 字句 = 評価現在(子)
        local 演算子 = nil
        if 字句.kind == "EQUALS" then
            演算子 = "="
        elseif 字句.kind == "NOT_EQUAL" then
            演算子 = "<>"
        elseif 字句.kind == "LESS" then
            演算子 = "<"
        elseif 字句.kind == "LESS_EQUAL" then
            演算子 = "<="
        elseif 字句.kind == "GREATER" then
            演算子 = ">"
        elseif 字句.kind == "GREATER_EQUAL" then
            演算子 = ">="
        end
        if not 演算子 then
            break
        end
        評価前進(子)
        local 右 = 評価加減(環, 子)
        if type(左) ~= type(右) then
            評価中止()
        end
        if 演算子 == "=" then
            左 = 左 == 右
        elseif 演算子 == "<>" then
            左 = 左 ~= 右
        elseif 演算子 == "<" then
            左 = 左 < 右
        elseif 演算子 == "<=" then
            左 = 左 <= 右
        elseif 演算子 == ">" then
            左 = 左 > 右
        else
            左 = 左 >= 右
        end
    end
    return 左
end

local function 評価_and式(環, 子)
    local 左 = 評価関係式(環, 子)
    while 評価現在(子).text == "and" do
        評価前進(子)
        local 右 = 評価関係式(環, 子)
        if type(左) ~= "boolean" or type(右) ~= "boolean" then
            評価中止()
        end
        左 = 左 and 右
    end
    return 左
end

function 下位式解析群.式(環, 子)
    local 左 = 評価_and式(環, 子)
    while 評価現在(子).text == "or" do
        評価前進(子)
        local 右 = 評価_and式(環, 子)
        if type(左) ~= "boolean" or type(右) ~= "boolean" then
            評価中止()
        end
        左 = 左 or 右
    end
    return 左
end

下位式解析群.単項 = 評価単項

評価式解析 = function(環, 子)
    return 下位式解析群.式(環, 子)
end

-- マクロ本体の実行記録（局所名の収集用）
local function 評価本体を実行(環, 字句列)

    -- 禁止語の事前走査
    for _, 字句 in ipairs(字句列) do
        if 評価禁止語[字句.text] then
            評価中止()
        end
    end
    local 子 = 評価子(字句列)
    return 評価文列実行(環, 子, {})
end

-- 子マクロ呼出しの評価（引数字句は呼出し側で消費済みの名前の次から）
評価マクロ呼出し = function(環, 子, 名前, 方式)
    if (環.深さ or 0) >= 8 then
        評価中止()
    end
    local 字句引数表 = {}
    local 引数値表 = {}
    if #方式.parametroj == 0 then
        引数値表 = {}
    elseif 評価現在(子).kind == "LPAREN" then
        評価前進(子)
        引数値表 = 評価括弧引数を読む(環, 子, 方式, 字句引数表)
    elseif #方式.parametroj == 1 and 方式.parametroj[1].kind ~= "text"
            and 方式.parametroj[1].kind ~= "suffix" then
        引数値表[1] = 下位式解析群.単項(環, 子)
    else
        評価中止()
    end
    -- 子環境: 呼出し側の値を薄くコピーし、引数と text を束縛する
    local 子環 = {
        解析器 = 環.解析器,
        値 = {},
        局所 = {},
        text値 = {},
        步数 = 環.步数,
        深さ = (環.深さ or 0) + 1,
    }
    for 名, 項目 in pairs(環.値) do
        子環.値[名] = 項目
    end
    for 名, 列票 in pairs(字句引数表) do
        子環.text値[名] = 列票
    end
    for i, 引数 in ipairs(方式.parametroj) do
        子環.局所[引数.nomo] = true
        if 引数.kind ~= "text" and 引数.kind ~= "suffix" then
            local 値 = 引数値表[i]
            if 値 == nil then
                評価中止()
            end
            子環.値[引数.nomo] = { tipo = 値の型(値), valo = 値 }
        end
    end
    local 結果値, 局所集合 = 評価本体を実行(子環, 方式.korpaj_jxetonoj)
    環.步数 = 子環.步数
    -- 局所・引数以外への書込みは呼出し側へ持ち帰る
    for 名, 項目 in pairs(子環.値) do
        if not 局所集合[名] and not 子環.局所[名] then
            環.値[名] = 項目
        end
    end
    return 結果値
end

-- 文の列を実行する。終端集合の語で止まる。最終式があればその値を返す。
評価文列実行 = function(環, 子, 終端集合)
    while true do
        評価歩(環)
        local 字句 = 評価現在(子)
        if 字句.kind == "EOF" then
            return nil, 環.局所
        end
        if 終端集合[字句.text] then
            return nil, 環.局所
        end
        if 字句.kind == "SEMICOLON" then
            評価前進(子)
        elseif 字句.text == "save" then
            評価前進(子)
            while true do
                local 名前字句 = 評価現在(子)
                if 名前字句.kind ~= "IDENT" and 名前字句.kind ~= "SYMBOL" then
                    評価中止()
                end
                環.局所[名前字句.text] = true
                評価前進(子)
                if 評価現在(子).kind == "COMMA" then
                    評価前進(子)
                else
                    break
                end
            end
        elseif 字句.text == "string" or 字句.text == "numeric"
                or 字句.text == "boolean" then
            local 型名 = 字句.text == "string" and "String"
                or 字句.text == "numeric" and "Numeric" or "Boolean"
            local 初期値 = 型名 == "String" and ""
                or 型名 == "Numeric" and 0 or false
            評価前進(子)
            while true do
                local 名前字句 = 評価現在(子)
                if 名前字句.kind ~= "IDENT" then
                    評価中止()
                end
                環.局所[名前字句.text] = true
                環.値[名前字句.text] = { tipo = 型名, valo = 初期値 }
                評価前進(子)
                -- 配列宣言は対象外
                if 評価現在(子).kind == "LBRACKET" then
                    評価中止()
                end
                if 評価現在(子).kind == "COMMA" then
                    評価前進(子)
                else
                    break
                end
            end
        elseif 字句.text == "forever" then
            評価前進(子)
            if 評価現在(子).kind ~= "COLON" then
                評価中止()
            end
            評価前進(子)
            local 終端位置 = 評価区間を探す(子, { endfor = true })
            if not 終端位置 then
                評価中止()
            end
            local 本体列 = 評価区間字句列(子.字句列, 子.位置, 終端位置)
            子.位置 = 終端位置 + 1
            while true do
                評価歩(環)
                local 成功, 結果 = pcall(function()
                    return 評価文列実行(環, 評価子(本体列), {})
                end)
                if 成功 then
                    -- 1周を終えたら続行する（無限ループは步数上限で止める）
                elseif type(結果) == "table" and 結果.__静的評価脱出 then
                    break
                else
                    error(結果, 0)
                end
            end
        elseif 字句.text == "exitif" or 字句.text == "exitunless" then
            local 否定 = 字句.text == "exitunless"
            評価前進(子)
            local 条件値 = 下位式解析群.式(環, 子)
            if type(条件値) ~= "boolean" then
                評価中止()
            end
            if (否定 and not 条件値) or (not 否定 and 条件値) then
                評価脱出()
            end
        elseif 字句.text == "if" then
            評価前進(子)
            local 実行済み = false
            while true do
                -- 条件を ':' まで読む
                local 括弧深, 開始深 = 0, 0
                local 条件列 = {}
                local 見つけた = false
                while 子.位置 <= #子.字句列 do
                    local 字2 = 評価現在(子)
                    if 字2.kind == "LPAREN" or 字2.kind == "LBRACKET"
                            or 字2.kind == "LBRACE" then
                        括弧深 = 括弧深 + 1
                    elseif 字2.kind == "RPAREN" or 字2.kind == "RBRACKET"
                            or 字2.kind == "RBRACE" then
                        括弧深 = 括弧深 - 1
                    elseif 括弧深 == 0 and 字2.text == "if" then
                        開始深 = 開始深 + 1
                    elseif 括弧深 == 0 and 字2.text == "fi" then
                        if 開始深 == 0 then
                            評価中止()
                        end
                        開始深 = 開始深 - 1
                    elseif 括弧深 == 0 and 開始深 == 0
                            and 字2.kind == "COLON" then
                        見つけた = true
                        break
                    end
                    条件列[#条件列 + 1] = 字2
                    評価前進(子)
                end
                if not 見つけた then
                    評価中止()
                end
                評価前進(子) -- ':'
                local 終端位置 = 評価区間を探す(子,
                    { ["elseif"] = true, ["else"] = true, fi = true })
                if not 終端位置 then
                    評価中止()
                end
                local 本体列 = 評価区間字句列(子.字句列, 子.位置, 終端位置)
                子.位置 = 終端位置
                local 語 = 評価現在(子).text
                評価前進(子)
                if not 実行済み then
                    local 条件値 = 評価text式(環, 条件列)
                    if type(条件値) ~= "boolean" then
                        評価中止()
                    end
                    if 条件値 then
                        評価文列実行(環, 評価子(本体列), {})
                        実行済み = true
                    end
                end
                if 語 == "fi" then
                    break
                elseif 語 == "else" then
                    if 評価現在(子).kind ~= "COLON" then
                        評価中止()
                    end
                    評価前進(子)
                    local 終端2 = 評価区間を探す(子, { fi = true })
                    if not 終端2 then
                        評価中止()
                    end
                    if not 実行済み then
                        評価文列実行(環,
                            評価子(評価区間字句列(子.字句列, 子.位置, 終端2)), {})
                        実行済み = true
                    end
                    子.位置 = 終端2 + 1
                    break
                end
                -- elseif へ続く
            end
        elseif 字句.kind == "IDENT" and 環.解析器.makroj[字句.text]
                and 評価可能方式(環.解析器.makroj[字句.text])
                and (評価次(子).kind == "ASSIGN"
                    or 評価次(子).kind == "EQUALS") then
            評価中止() -- マクロ名への代入は対象外
        elseif 字句.kind == "IDENT"
                and (評価次(子).kind == "ASSIGN"
                    or 評価次(子).kind == "EQUALS") then
            -- 代入（連鎖可）
            local 名前列 = {}
            while true do
                名前列[#名前列 + 1] = 評価現在(子).text
                評価前進(子) -- 名前
                評価前進(子) -- := / =
                local 次字句 = 評価現在(子)
                local 次次 = 評価次(子)
                if not (次字句.kind == "IDENT"
                        and (次次.kind == "ASSIGN" or 次次.kind == "EQUALS")) then
                    break
                end
            end
            local 値 = 下位式解析群.式(環, 子)
            for _, 名前 in ipairs(名前列) do
                評価変数へ書く(環, 名前, 値)
            end
        elseif 字句.kind == "IDENT"
                and 評価可能方式(環.解析器.makroj[字句.text]) then
            -- 文位置のマクロ呼出し
            local 名前字句 = 評価前進(子)
            評価マクロ呼出し(環, 子, 名前字句.text,
                環.解析器.makroj[名前字句.text])
        else
            -- 式文。字句列の末尾に達すれば最終式として値を返す。
            local 値 = 下位式解析群.式(環, 子)
            if 子.位置 > #子.字句列 then
                return 値, 環.局所
            end
            if 評価現在(子).kind == "SEMICOLON" then
                評価前進(子)
                if 子.位置 > #子.字句列 then
                    return 値, 環.局所
                end
            else
                評価中止()
            end
        end
    end
end

-- マクロ呼出しを静的に評価する。成功時は {tipo, valo} と書戻しを返す。
function 解析器:マクロを静的評価(名前, 方式, 引数値表, 字句引数表)
    if not 評価可能方式(方式) then
        return nil
    end
    local 環 = {
        解析器 = self,
        値 = {},
        局所 = {},
        text値 = {},
        步数 = 0,
        深さ = 0,
    }
    for 名, 値字 in pairs(self.文字列値) do
        環.値[名] = { tipo = "String", valo = 値字 }
    end
    for i, 引数 in ipairs(方式.parametroj) do
        環.局所[引数.nomo] = true
        if 引数.kind == "text" then
            環.text値[引数.nomo] = (字句引数表 and 字句引数表[引数.nomo]) or {}
        elseif 引数.kind == "suffix" then
            return nil
        else
            local 値 = 引数値表 and 引数値表[i]
            if 値 == nil then
                return nil
            end
            環.値[引数.nomo] = { tipo = 値の型(値), valo = 値 }
        end
    end
    local 成功, 結果値, 局所集合 = pcall(function()
        return 評価本体を実行(環, 方式.korpaj_jxetonoj)
    end)
    if not 成功 then
        return nil
    end
    -- 局所・引数以外への文字列書込みは呼出し側の文字列値へ反映する
    for 名, 項目 in pairs(環.値) do
        if not 環.局所[名] and not (局所集合 and 局所集合[名]) then
            if 項目.tipo == "String" then
                self.文字列値[名] = 項目.valo
            end
        end
    end
    if 結果値 == nil then
        return nil
    end
    local 型 = 値の型(結果値)
    if not 型 then
        return nil
    end
    return { tipo = 型, valo = 結果値 }
end

-- ---------------------------------------------------------------------------
-- 公開 API
-- ---------------------------------------------------------------------------

local function 診断変換(誤り, ファイル名)
    local 字句 = 誤り.token or {}
    return {
        ["kind"] = 誤り.kind or "error",
        ["file"] = 字句.file or ファイル名,
        ["line"] = 字句.line or 1,
        ["column"] = 字句.column or 1,
        ["message"] = 誤り.message or tostring(誤り),
        ["token"] = 字句.text or "",
    }
end

--- 通常の MetaPost 原始文を検査する。
--- @param source string 検査対象のバイト列（変換しない）
--- @param options table|nil { file = <表示名>, precise = <精密型モード> }
--- @return table result { verdict, diagnostics, source, file, precise }
function モジュール.check(原始文, 選択肢)
    選択肢 = 選択肢 or {}
    local ファイル名 = 選択肢.file or "<source>"
    local 解析実例
    local 追従設定 = 選択肢.follow_input
    if 追従設定 == nil then
        追従設定 = 選択肢.base_dir ~= nil
    end
    local 成功, 誤り = pcall(function()
        解析実例 = 解析器.new(原始文, 選択肢.precise, {
            base_dir = 選択肢.base_dir,
            follow_input = 追従設定,
        })
        解析実例:全体解析()
    end)
    local 結果 = {
        ["verdict"] = "ok",
        ["diagnostics"] = {},
        ["source"] = 原始文,
        ["file"] = ファイル名,
        ["precise"] = 選択肢.precise or false,
        ["env"] = 解析実例 and 解析実例.medio or {},
    }
    if not 成功 then
        if type(誤り) == "table" and 誤り.modulo then
            結果.verdict = 誤り.verdict
            結果.diagnostics = { 診断変換(誤り, ファイル名) }
        else
            結果.verdict = "error"
            結果.diagnostics = { {
                kind = "internal error",
                file = ファイル名,
                line = 1,
                column = 1,
                message = tostring(誤り),
                token = "",
            } }
        end
    end
    return 結果
end

--- ファイルを読み検査する。読み込み失敗は verdict="io-error" で返す。
--- @param options table|nil { precise = <精密型モード> }
function モジュール.check_file(経路名, 選択肢)
    local 扱い, 開誤り = io.open(経路名, "rb")
    if not 扱い then
        return {
            ["verdict"] = "io-error",
            ["diagnostics"] = { {
                ["kind"] = "io error",
                ["file"] = 経路名,
                ["line"] = 1,
                ["column"] = 1,
                ["message"] = tostring(開誤り),
                ["token"] = "",
            } },
            ["source"] = nil,
            ["file"] = 経路名,
            ["precise"] = 選択肢 and 選択肢.precise or false,
            ["env"] = {},
        }
    end
    local 原始文 = 扱い:read("*a")
    扱い:close()
    if 原始文 == nil then
        原始文 = ""
    end
    選択肢 = 選択肢 or {}
    local 基底ディレクトリ = 経路名:match("^(.*)/[^/]*$") or "."
    return モジュール.check(原始文, {
        file = 経路名,
        precise = 選択肢.precise,
        base_dir = 基底ディレクトリ,
        follow_input = 選択肢.follow_input ~= false,
    })
end

--- 診断を `file:line:column: kind: message` 形式で書く。
function モジュール.format_diagnostic(診断)
    return string.format("%s:%d:%d: %s: %s",
        診断.file, 診断.line, 診断.column,
        診断.kind, 診断.message)
end

モジュール.Parser = 解析器
モジュール.deklar_tipoj = 宣言型表

return モジュール
