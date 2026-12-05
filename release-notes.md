Mesa の panfrost (kbase の Mali 用の OpenGL・GLES ドライバー) の Android (arm64、API 28) 向けの配布物。Hangover の部品 `panfrost` が取って `files/components/panfrost/` に置く。

- 元: https://github.com/JimVulkan/mali-panfrost の 8af067e0a48a977334838c97f4a992bbfa100f69 に、この repo の `patches/` を当てたもの。手順は README と `build.sh`。
- 中身: `libEGL_panfrost.so`・`libgallium_panfrost.so`・Mesa のライセンス (`LICENSE-mesa.rst`、主に MIT)・`BUILD-INFO.txt`。Mesa 以外の物 (Arm の Mali の blob など) は入っていない。
- 対象: Arm の kbase の JM の版 (UK 11.11〜11.31) の Mali。確かめたのは Mali-T880 (kbase r26p0、Android 9) の 1 台。

kbase2 (kbase1 から): 窓の交換に sync file を渡す (CPU が GPU を待たない)、Midgard ですぐ clear される深度・ステンシルの書き出しと読み直しをやめる、
clear だけの batch を次の batch にまとめる、交換した窓の buffer を読み直さない、分岐の消えるループを 128 回まで展開する。
Mali-T880 (A80Pro) で th15 (wined3d) 30 → 60 fps、wglbench の fill 6.1 → 8.6 fps (端末の素の glbench)。
