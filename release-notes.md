Mesa の panfrost (kbase の Mali 用の OpenGL・GLES ドライバー) の Android (arm64、API 28) 向けの配布物。Hangover の部品 `panfrost` が取って `files/components/panfrost/` に置く。

- 元: https://github.com/JimVulkan/mali-panfrost の 8af067e0a48a977334838c97f4a992bbfa100f69 に、非公開の `patches/` を当てたもの。手順は README と `build.sh`。
- 中身: `libEGL_panfrost.so`・`libgallium_panfrost.so`・`libd3dadapter9_panfrost.so` (Gallium Nine)・`libd3d11_panfrost.so` (D3D10/11)・Mesa のライセンス (`LICENSE-mesa.rst`、主に MIT)・`libd3d11_panfrost.so` の中の第三者のコードの表示 (`THIRD-PARTY-NOTICES.txt`、kbase12 から)・`BUILD-INFO.txt`。Mesa 以外の物 (Arm の Mali の blob など) は入っていない。
- 対象: Arm の kbase の JM の版 (UK 11.11〜11.31) の Mali。確かめたのは Mali-T880 (kbase r26p0、Android 9) の 1 台。

kbase2 (kbase1 から): 窓の交換に sync file を渡す (CPU が GPU を待たない)、Midgard ですぐ clear される深度・ステンシルの書き出しと読み直しをやめる、
clear だけの batch を次の batch にまとめる、交換した窓の buffer を読み直さない、分岐の消えるループを 128 回まで展開する。
Mali-T880 (A80Pro) で th15 (wined3d) 30 → 60 fps、wglbench の fill 6.1 → 8.6 fps (端末の素の glbench)。

kbase3 (kbase2 から): Direct3D 9 を Gallium Nine、Direct3D 10/11 を Hangover の gallium の frontend で描く so を足した (どちらも panfrost を中に持つ)。
Midgard でも geometry shader を compute で真似て、Mali-T880 で Direct3D 11 の feature level 10_1 を名乗る (BC (DXT) は RGBA8 に展開して真似る)。
kbase の共有の BO を dma-buf で export する。

kbase4 (kbase3 から): MediaTek の ION (既定の heap 0・25 が無い) でも共有の BO を作れるようにした (Nine の提示)。
D3D10/11 の SV_VertexID (VertexIndex - BaseVertex) の BaseVertex を Midgard でも渡す (頂点の位置が消えていた)。
Nine: Hangover の Wine 12.0-rc1 の提示 (写しなしの AHardwareBuffer) に合わせ、panfrost で最初の Present に落ちていたのを直した。
Nine on panfrost (Midgard) の描画: シェーダーの定数、深度の bias、画素の中心を直した (Wine を通さない ninetest で 33 項目すべて OK)。

kbase5 (kbase4 から): Nine on panfrost の速さ。D3DSWAPEFFECT_DISCARD の Present の後に back buffer を invalidate、描き先の一部の範囲の clear を今の pass の中で、
何も書き戻さない clear だけの pass を出さない、同じ形式のテクスチャーどうしの写し (Nine の StretchRect) を CPU でなく GPU の blit で。
Mali-T880 (A80Pro) の Nine で、th06 40 → 60 fps (1 コマの CPU 21 → 11.5 ms)、th15 55 → 59 fps、d3dbench D3D9 351 → 376 fps (どれも Hangover の提示の直しと合わせて)。

kbase6 (kbase5 から): Nine を Hangover の Mesa の Nine に揃えた (描画の重いコマが続くと途中から CSMT にする `NINE_CSMT_AUTO`、コマの統計 `NINE_FRAMESTATS` など。
Hangover のアプリは panfrost の Nine で `NINE_CSMT_AUTO=1` を既定にする)。kbase の BO の cache の間も CPU の map を残す (返すときの munmap と使い直しの mmap をやめる)。

kbase7 (kbase6 から): Nine を Hangover の Mesa 37270885f に揃えた。零コピーの back buffer の回しで前のコマの中身を保つ (th06 の枠など、ゲームが
描かない所に数コマ前の絵が出ていたのを直す。A80Pro の試しのプログラムで枠の点滅 684 → 0 コマ)、NOOVERWRITE の部分 Lock を 64 KiB まで全体の map に、
swvp の定数の束ね直しの詰め。Present の後の back buffer の invalidate (kbase5) は、零コピーの回しでは写しが済んだ後に。

kbase9 (kbase7 から。kbase8 は出していない): Direct3D 12 の frontend (d3d12fe、Hangover の Wine の d3d12gallium が開く。`libd3d11_panfrost.so` が出す)。
D3D10/11 の frontend を Hangover の Mesa に揃え、動的な添字の texture の配列を要素ごとに読む (Midgard は添字を捨てていた)。
Mali-T880 (Midgard) で feature level 11_0: BC4〜BC7 を CPU で展開して真似る、テッセレーション (分割は CPU)、vertex shader の storage buffer、
compute の 64 ビットのポインターの直し。Midgard のレジスター割り当てで足りない class の値をまとめて分ける・spill する
(Godot 4.7 の D3D12 の大きい compute shader が 1 つ約 3 分かかり割り当てに失敗していた)、関数の中の配列の動的な添字の展開、Midgard の demote と粗い微分。
Godot 4.7.2 (D3D12、Forward Mobile) が A80Pro (Mali-T880) で描ける。

kbase10 (kbase9 から): D3D10/11 の frontend: 同じ族の形式どうしの写しをビットのまま、clip・cull distance を Midgard でも (vec4 の下げで
vertex shader の入力を clip と取り違えて落ちていたのも直した、cull の印を小さく)、Map の種類の照らしを runtime と同じに、
GPU の timestamp が無い driver では CPU の時刻で。Mali-T880 で Wine の d3d10core・d3d11 の test_format_compatibility・
test_resource_access・test_clip_distance・test_combined_clip_and_cull_distances の失敗が 0 件 (kbase9 は合わせて約 900 件)。
Nine: Present の pSourceRect の範囲だけを出す。panfrost: AFBC の CPU の読み戻しをキャッシュありの dma-buf から (CPU のキャッシュは番地で保守する。既定は Nine だけ、D3D11・D3D12 は `PAN_READ_CACHED=1` で)。
dxwrapper の窓の Direct3D 7 が Mali-T880 で約 30 → 53 fps。

kbase11 (kbase10 から): Nine の D3DSWAPEFFECT_COPY の提示で、GPU の書き終わりの前にバッファーを渡していたのを直した
(kbase の dma-buf には暗黙の柵が無い)。Nine は提示の待ちの印を最初の Present で必ず渡し、kbase の panfrost は印が 0 のとき flush_resource で書き終わりを待つ。
表示のバッファーの ring に blit する COPY のコマは、DISCARD と同じく threadpool で柵を待ってから渡す (`NINE_COPY_ASYNC=0` で前の形)。
印の覚えは device の文脈ごと、Reset は提示の task を待ってから。
Mali-T880 (A80Pro) の COPY の提示の試しで、前のコマの塊が残るコマが 0 に。dxwrapper の窓の Direct3D 7 は前と同じ約 53 fps。

kbase12 (kbase11 から): 配布の zip に `THIRD-PARTY-NOTICES.txt` を足した。`libd3d11_panfrost.so` (D3D10/11・12 の frontend) が含む dxbc-spirv・dxil-spirv と、その中の SPIR-V の headers・bc-decoder・glslang の SPIR-V の builder の著作権の表示とライセンスの文 (MIT・BSD-3-Clause)。kbase9 からこれらを含んでいたのに、表示を添えていなかった。ライブラリーの中身は kbase11 と同じ源から組む。

kbase13 (kbase12 から): Nine で、別のバッファーに写して提示する DISCARD のうち、アプリが使う色の描画先が 1 枚の場合に、その描画内容を保持できるようにした。Hangover が A80Pro の Nine に `NINE_KEEP_BACK_BUFFER=1` を渡し、紅魔郷の右 HUD の部分描画を保つ。

kbase14 (kbase13 から): Nine・D3D10/11/12 の frontend を Hangover の Mesa (3c9535a90b) に合わせた (kbase13 の後に Hangover 側で入った Nine 31 本・D3D10/11/12 68 本の直し)。部品だけの直し (Nine の DISCARD の後の invalidate、panfrost の CPU キャッシュの読み戻し) は当て直した。Mali-T880 (A80Pro) の d3dbench D3D9・D3D11、D3D12 の bench、th06・th15 の遊びの場面は kbase13 と同等以上。

kbase15 (kbase14 から): Nine・D3D10/11/12 の frontend を Hangover の Mesa (fe4ffe8cbf) に合わせた (kbase14 の後に Hangover 側で入った Nine 18 本・D3D10/11/12 46 本の直し。並べた FL がどれも届かないときに 11_0・11_1 を名乗る既定を含む)。本体の frontend が使う gallium の口 3 つ (blit_rotate・rotate・invalidate_depth_stencil、panfrost は設定しない) を足した。Mali-T880 (A80Pro) で AviUtl2 の D3D11 が wined3d に落ちずに描け、d3dbench D3D9・D3D11、D3D12 の bench、Chromium (ANGLE D3D11)、th15 の遊びの場面は kbase14 と同等。

kbase16 (kbase15 から): Nine・D3D10/11/12 の frontend を Hangover の Mesa (2671959c13) に合わせた (kbase15 の後に Hangover 側で入った Nine 2 本・D3D10/11 11 本の直し: logic op・独立 blend を持たない driver では blend state を作る時点で断る、重なる写しを一時の資源を通す、超えた typed UAV を SSBO の影に、D3DFMT_L16 の代わりの形式など)。本体の frontend が見る gallium の logicop の cap を足し、Midgard (Mali-T6xx〜T8xx) は logicop を申告しないようにした (誤って描く代わりに作る時点で断る)。Mali-T880 (A80Pro) の AviUtl2・Chromium・th15 の遊びの場面・d3dbench D3D9 は kbase15 と同じ、d3dbench D3D11 は約 3% 低い。

kbase17 (kbase16 から): Hangover Mesa 1f2af03c78 の Nine・D3D10/11/12 に同期。UAV・SRV の影の扱いと、入力署名だけの DXBC での入力レイアウト作成を更新。

kbase18 (kbase17 から): Hangover の mesa ffc7758c34 の frontend に合わせた (D3D11 の UAV 影の copy shader の sampler・typed buffer UAV の影・暗黙 LOD の影読みなど。Mali-T では暗黙 LOD の影読みを既定で切る)

kbase19 (kbase18 から): Hangover の mesa 777def5bae (muse55〜59・dualsrc の直しを含む) の frontend に合わせた

kbase20 (kbase19 から): Panfrost: 全部が再開インデックスの indexed 描画で頂点数が約 43 億になり A80Pro が落ちる件の直し (空の範囲の描画を捨てる)
