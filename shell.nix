# nixpkgs を特定のリビジョンに固定する（CI 導入時に決定。計画 §0）。
# 更新する場合は rev を上げ、`nix-shell --pure` で試験が通ることを確認する。
let
  nixpkgs = builtins.fetchGit {
    url = "https://github.com/NixOS/nixpkgs";
    rev = "91c9a64ce2a84e648d0cf9671274bb9c2fb9ba60";
  };
  pkgs = import nixpkgs { };
in
pkgs.mkShell {
  buildInputs = with pkgs; [
    ghostscript
    poppler-utils
    (texlive.combine {
      inherit (texlive)
        scheme-infraonly
        luatex
        pdftex
        context
        pdfcrop
        ;
    })
  ];
}
