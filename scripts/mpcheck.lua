-- 通常の .mp 向け検査 CLI
--
--   luametatex --luaonly scripts/mpcheck.lua [--precise] FILE.mp ...
--
-- 終了コード: 0 = 適格 / 1 = 不適格 / 2 = 不明 / 3 = 入出力・使用法エラー
-- 複数ファイルは「不適格 > 入出力 > 不明 > 適格」の優先順位で返す。

local スクリプトパス = (arg and arg[0]) or "scripts/mpcheck.lua"
local スクリプトディレクトリ = スクリプトパス:match("^(.*)/[^/]*$") or "."
local 検査器 = dofile(スクリプトディレクトリ .. "/../src/mpcheck.lua")

local ファイル列 = {}
local 精密 = false
for i = 1, #(arg or {}) do
    if arg[i] == "--precise" then
        精密 = true
    else
        ファイル列[#ファイル列 + 1] = arg[i]
    end
end

if #ファイル列 == 0 then
    io.stderr:write("usage: mpcheck [--precise] FILE.mp [...]\n")
    os.exit(3)
end

local 終了コード = 0
-- 優先順位は error > io-error > unknown > ok とする。
local 優先順位 = { ok = 0, unknown = 1, ["io-error"] = 2, error = 3 }
local 最高順位 = 0
local コード表 = { ok = 0, error = 1, unknown = 2, ["io-error"] = 3 }

for _, パス in ipairs(ファイル列) do
    local 結果 = 検査器.check_file(パス, { precise = 精密 })
    for _, 診断 in ipairs(結果.diagnostics) do
        print(検査器.format_diagnostic(診断))
    end
    local ラベル = ({ ok = "ok", error = "not-ok", unknown = "unknown",
        ["io-error"] = "io-error" })[結果.verdict]
    print(パス .. ": " .. ラベル)
    if 優先順位[結果.verdict] > 最高順位 then
        最高順位 = 優先順位[結果.verdict]
        終了コード = コード表[結果.verdict]
    end
end

os.exit(終了コード)
