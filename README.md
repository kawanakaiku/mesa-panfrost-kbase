# mesa-panfrost-kbase

Mesa の panfrost (Arm の Mali の OpenGL・GLES ドライバー) を、Android の Mali の公式カーネルドライバー
(kbase、`/dev/mali0`) の上で動くように組んだもの。Hangover (Android で Windows のプログラムを動かすアプリ) の
「ダウンロードの部品」として配る。

このリポジトリに元の場所と組み方を記載する。パッチは非公開のリポジトリで管理し、組んだ so は release の ZIP として配る。

## 中身 (release の zip)

`mesa-panfrost-kbase-<版>-arm64.zip` の中の `mesa-panfrost-kbase-<版>/`:

| ファイル | 中身 |
|---|---|
| `libEGL_panfrost.so` | Mesa の EGL (surfaceless、Android の窓に描く直しあり)。`libgallium_panfrost.so` を同じ場所から読む (DT_RUNPATH `$ORIGIN`) |
| `libgallium_panfrost.so` | Mesa の gallium (panfrost だけ) と OpenGL・GLES の本体 (約 21MB) |
| `libd3dadapter9_panfrost.so` | Gallium Nine (Direct3D 9) の d3dadapter9。panfrost を中に持つ (約 15MB)。Wine の d3d9nine が読む (kbase3 から) |
| `libd3d11_panfrost.so` | Hangover の Mesa の D3D10/11 の gallium の frontend。panfrost を中に持つ (約 17MB)。Wine の d3d11gallium が読む (kbase3 から) |
| `LICENSE-mesa.rst` | Mesa のライセンス (主に MIT) |
| `THIRD-PARTY-NOTICES.txt` | Direct3D フロントエンドに含まれる第三者コードの著作権とライセンス (kbase12 から) |
| `BUILD-INFO.txt` | 元の commit、組んだ道具、各 so の sha256 |

依存は Android の `liblog`・`libnativewindow`・`libm`・`libdl`・`libc` だけ。
Arm の Mali の blob (libGLES_mali.so など) やほかの物は入っていない。

## 対象

- Arm の kbase の Job Manager (JM) の版 (`KBASE_IOCTL_VERSION_CHECK` が UK 11.x) を持つ端末。確かめたのは
  Mali-T880 (Midgard、kbase r26p0 = UK 11.11、Android 9) の 1 台だけ。
  - 移植の元は r32p1 (UK 11.31) 向け。11.11〜11.31 の間は、VERSION_CHECK で返った版で、
    MEM_EXEC_INIT の有無と job の atom の形 (48・64 バイト) を切り替える (patches/0001)。
  - CSF の kbase (Mali-G310・G610 など、UK 1.x) には対応しない。
- API 28 (Android 9) の emutls で組んでいるので、Android 9 から読める。
  Android 10 以降でも、アプリのデータに置いた so は `dlopen` (mmap の実行) で読める
  (Android 10 から止められるのは、アプリのデータのファイルの execve と、書き換えた所の実行 (execmod))。

## 元とパッチ

- 元: https://github.com/JimVulkan/mali-panfrost の commit `8af067e0a48a977334838c97f4a992bbfa100f69`
  (Mesa 26.3.0-devel に kbase の層 `src/panfrost/lib/kmod/kbase_kmod.c` を足した移植、MIT)。`config.sh` に書いてある。
- `patches/` (Hangover の調べ `docs/research/a80panfrost` で作ったもの。12-09 から非公開の repo `kawanakaiku/mesa-panfrost-kbase-patches` に置き、GitHub Actions が読むだけの deploy key (secret `PATCHES_DEPLOY_KEY`) で取って組む。この repo には無い):
  1. `0001` kbase: UK 11.11 (r26p0、Midgard T880) に合わせる (VERSION_CHECK の返りの版、MEM_EXEC_INIT、48 バイトの atom)。API 28 (emutls) で組めるように直す。
  2. `0002` panfrost/v5 (Midgard): スレッドの記憶域の指し先を 2 語から 64 ビットで組む (kbase の SAME_VA の番地は 4GB を超える)。
  3. `0003` kbase: 取り込んだ dma-buf (窓の画像) を STICKY_RESOURCE_MAP で GPU に写したままにする (r22・r26 の kbase は job の間しか写さない)。
  4. `0004` egl/surfaceless: Android の窓 (ANativeWindow) に描く。
  5. `0005` egl/surfaceless: 窓の交換を別のスレッドで行う形を選べるようにする (`HANGOVER_EGL_WINDOW_ASYNC=1`、既定は同期)。
- 版 kbase2 で足したもの (Hangover の調べ `docs/research/a80pfperf`。Mali-T880 で th15 (wined3d) 30 → 60 fps、重いフラグメントの fill 6.1 → 8.6 fps):
  6. `0006` kbase: fence-trigger の soft atom に sync の stream (`KBASE_IOCTL_STREAM_CREATE`) を渡す。旧 Android sync の kernel (r2x) はこれが無いと
     sync file を出さない。提出ごとの選択肢の読み (Android の property) を 1 回に。`PAN_KBASE_STATS=1` で GPU の埋まりを出す。
  7. `0007` egl/surfaceless: 窓の交換を、そのコマの sync file 付きの `queueBuffer` に (CPU は GPU を待たない。`HANGOVER_EGL_WINDOW_FENCE=0` で前の形)。
  8. `0008` panfrost: Midgard (v4〜v7) で、依存で出す batch を queue に留め、後の batch を見て、すぐ clear される深度・ステンシルを書き出さず読み直さない。
     深度・ステンシルは触ったときから追う。clear だけの batch の深度の clear を次の batch へ移し、後でまた clear される色の clear は捨てる。
     `PAN_DEFER_SUBMIT=0`・`PAN_LAZY_ZS=0`・`PAN_FOLD_CLEAR=0` で前の形。`PAN_BATCH_STATS=1` でパスの数・読み直し・GPU の時間を出す。
  9. `0009` egl/surfaceless・panfrost: 交換した窓の buffer の中身を捨てる (EGL_BUFFER_DESTROYED)。次のコマの初めに前のコマを読み直さない
     (`HANGOVER_EGL_WINDOW_DISCARD=0` で前の形)。
  10. `0010` panfrost/midgard: 展開すると分岐が消えるループは 128 回まで展開する (`max_unroll_iterations_aggressive`)。
- 版 kbase3 で足したもの (Hangover の調べ `docs/research/a80gs`。Mali-T880 で Direct3D 9 (Nine)・Direct3D 11 (FL 10_1) を描く):
  11. `0011` panfrost: geometry shader の真似 (vertex → compute → tiler) を Midgard (v5) にも。テッセレーションは v6・v7 のまま。
  12. `0012` panfrost/kbase: 共有の BO を dma-buf (`/dev/dma_heap/system` か ION) から取って export できるようにする (Nine の present の buffer を Wine に渡す)。
      `PAN_KBASE_SHARED_DMABUF=0` で止める。
  13. `0013` gallium: Hangover の Mesa から Nine と D3D10/11 の frontend を持ってくる (`D3D11FE_FL10_NO_GS=1` で GS の段なしでも FL 10_0)。
  14. `0014` panfrost/midgard: GS の真似の compute shader の直し (T880)。LD/ST のアドレス引数を使う直前に写す、64 ビットの写し、
      NIR register の store の写し、GS の draw の stack の大きさ。
  15. `0015` d3d11: driver が BC (DXT) を読めないとき RGBA8 に展開して真似る、DSV なしの DSA、GLSL の型の表の参照。
- 版 kbase4 で足したもの (Hangover の調べ `docs/research/a80gs`。A80Pro で Nine と Direct3D 11 の描画を作品で確かめて見つけた不具合):
  16. `0016` panfrost/kbase: 既定の ION の heap (0・25) で確保できないときは、heap を 1 つずつ試して、確保できたものを覚える
      (MediaTek の ION には 0 と 25 が無く、共有の BO が作れず Nine が提示できなかった)。
  17. `0017` panfrost: load_first_vertex (Vulkan の BaseVertex) を sysval で渡す。D3D10/11 の frontend は SV_VertexID を
      VertexIndex - BaseVertex で作るので、Midgard では頂点の位置が消えていた。
  18. `0018`〜`0020` nine: 提示の buffer を提示の側 (Hangover の wineandroid) が AHardwareBuffer で確保し、Nine がそれに
      直接描く (CPU の写しをしない)。Hangover の Wine (12.0-rc1 から) の提示の取り決めと組むため、Hangover の Mesa から写した。
  19. `0021` nine: pipe->set_context_param を、driver が持つときだけ呼ぶ (panfrost には無く、最初の Present で落ちていた)。
  20. `0022` panfrost: UBO 0 が本物の buffer でも push の値を CPU の写像から読む (Nine はシェーダーの定数を const uploader の
      buffer で渡し、push が NULL + offset を読んで、Nine のシェーダーの定数が全部 0 かごみになっていた)。
  21. `0023` panfrost・nine: Midgard の Direct3D 9 の深度の bias。panfrost は GL のため固定小数の深度の offset_units を 2 倍に
      しており、Nine の bias が 2 倍効いていた。panfrost が offset_units_unscaled を受け (T880 で測った刻み)、Nine は Midgard で使う。
  22. `0024` panfrost: half_pixel_center = 0 (Direct3D 9 の整数の画素の中心) を受け、下げた viewport の offset を半画素ずらす
      (右端の 1 列が描かれていなかった)。
- 版 kbase5 で足したもの (Hangover の調べ `docs/research/a80nine`。A80Pro で Nine が wined3d より遅かった訳。どれも環境変数を 0 にすると前の形):
  23. `0025` nine: D3DSWAPEFFECT_DISCARD の Present の後に back buffer を invalidate する (wined3d と同じ。tiler が前のコマを読み戻さない)。
      `NINE_DISCARD_BACK=0` で止める。
  24. `0026` panfrost: 描き先に付いている面の一部の範囲の clear を、今の render pass の中で四角形として描く (Nine の viewport の範囲の
      深度の Clear が深度だけの別の pass になり、次の pass が色と深度を読み戻していた。th15 で 1 コマ 11 pass → 6)。`PAN_CLEAR_IN_PASS=0`。
  25. `0027` panfrost: 何も書き戻さない clear だけの pass を提出しない。`PAN_SKIP_DEAD_PASS=0`。
  26. `0028` panfrost: 同じ形式 (UNORM (sRGB を除く)・整数の色、MSAA なし) のテクスチャーどうしの resource_copy_region を GPU の blit に
      (前は両方を map して CPU で写し、GPU を待っていた。Nine の拡大なしの StretchRect・D3D8 の CopyRects。th06 が 40 → 60 fps)。
      `PAN_GPU_COPY_REGION=0`。
- 版 kbase6 で足したもの (Hangover の調べ `docs/research/ninemain`・`ninepfauto`。A80Pro の Nine の主スレッドの重さとコマの山):
  27. `0029` nine: Nine を Hangover の Mesa (b55aeadda) に揃える。0013 で持ってきた所 (Hangover の ae6d150d5) から後の Nine の変更を、この repo の
      0014〜0028 の上にまとめた (違いは 0025 の NINE_DISCARD_BACK だけ)。主なもの: `NINE_CSMT_AUTO=1` (描画の重いコマが続くと途中から CSMT。
      Hangover のアプリが panfrost の Nine で既定にする)、`NINE_FRAMESTATS=1` (コマの統計)、`NINE_MAX_PENDING`・`NINE_CSMT_FOLLOW`、
      零コピーの提示の ring の futex の待ち、CSMT の worker の Present、swvp の shader を固定機能で描く、DYNAMIC の buffer の部分 Lock の直し。
      `p_defines.h` には Nine が見る caps (immediate_buffer_writes・context_thread_handover) と context の param だけを足した (panfrost は立てない)。
  28. `0030` panfrost/kbase: BO の cache の間も CPU の map を残す (返すときの munmap と使い直しの mmap をやめる。kbase には evictable が無く、
      中身は解放まで残る)。`PAN_BO_KEEP_MAP=0` で前の形。
- 版 kbase7 で足したもの (Hangover の調べ `docs/research/pfkbase7`。Nine を Hangover の Mesa 37270885f に揃える):
  29. `0031` nine: Hangover の Mesa の b55aeadda から 37270885f までの Nine の変更 (Nine の中だけ): 零コピーの back buffer の回しで前のコマの中身を
      保つ (zcpreserve。th06 の枠など、ゲームが描かない所に数コマ前の絵が出ていた。`NINE_ZC_PRESERVE=0` で前の形)、
      NOOVERWRITE の部分 Lock を 64 KiB まで全体の map に戻す (virgl だけ変わった所を送る、Wine の test_map_partial_range の Test 4・5)、
      swvp の定数の束ね直しの詰め・state block の bool の定数の直し。
  30. `0032` nine: 0025 (NINE_DISCARD_BACK) と zcpreserve の合わせ。零コピーの回しでは、出したコマは次の back buffer へ写す元なので Present の後に
      invalidate せず、写し (または全体の Clear) が済んだ次の回しで invalidate する (panfrost の CPU の写しはタイル・AFBC の valid の無い level を読まない。
      写しの batch が残る間の invalidate は panfrost が中身を忘れない)。零コピーでない swapchain は前と同じく Present の後に。
- 版 kbase8 の分 (Hangover の調べ `docs/research/a80d3d12`。D3D12 の frontend。kbase8 は出さず、kbase9 に含めた):
  31. `0033` d3d11, d3d12fe: D3D10/11 の frontend を Hangover の Mesa (4ebc88dba) に揃え、Mesa の D3D12 の frontend (d3d12fe、DXIL を
      dxil-spirv で SPIR-V に) を足す。`libd3d11_panfrost.so` が `d3d12fe_*` も出す (Hangover の Wine の d3d12gallium が開く)。
      meson の選択肢 `gallium-d3d12fe`。Midgard (T880) は FL 11_0 を名乗るが、テッセレーション (HS・DS) と BC6H・BC7 は無い
      (テッセレーションの PSO は作れない、BC7 の資源は作れない)。GS は panfrost の真似。(kbase9 の案で、meson.build の `gallium-d3d12fe` の読みが d3d11 の `if` の中に入っていたのを外へ出した)
  32. `0034` d3d11: ESSL 3.20 に届かない driver では、動的な添字の texture の配列を要素ごとに読んで選ぶ。Midgard の compiler は
      texture・sampler の番号を命令の語からしか取らず、添字 (texture offset) を捨てて 0 番を読んでいた
      (D3D12 の descriptor table を NonUniformResourceIndex で読むと左右とも t[0])。
- 版 kbase9 で足したもの (Hangover の調べ `docs/research/a80fl11`・`a80midra`。Midgard で FL 11_0、Godot の D3D12):
  33. `0035` d3d11, d3d12fe: BC4・BC5・BC6H・BC7 を、資源の作りと書き込みのときに CPU で展開して真似する
      (driver が圧縮の形を持たないとき。BC4・BC5 は R8・RG8 の UNORM/SNORM、BC6H は RGBA16F、BC7 は RGBA8 (sRGB も))。
  34. `0036` panfrost: Midgard (v5、kbase だけ) のテッセレーション。vertex・TCS を別の job chain で先に流して待ち、分割は
      poly の tessellator (OpenCL C) を clang で CPU 用に組んだもので行い、TES (GS の真似の compute)・tiler を batch に足す。
      既定は D3D12 のプロセス (`WINE_D3D12GALLIUM_DRIVER=panfrost`) だけ有効、`PAN_MIDGARD_TESS=0/1` で上書き。
  35. `0037` panfrost/midgard: `pack_64_2x32` を半分ずつの split から作る (64 ビットの imov で出すと上の 32 ビットが消え、
      kbase の SAME_VA (4 GB より上) のポインターを compute で読むと GPU が落ちる)。
  36. `0038` panfrost: Midgard の vertex shader に storage buffer を 16 (D3D11 の StructuredBuffer・ByteAddressBuffer の SRV。
      Godot の D3D12 の VS が使い、PSO が作れなかった)。
  37. `0039` panfrost/midgard: レジスター割り当てで同じ class が続けて足りないとき、候補をまとめて分ける・spill する
      (作業のレジスターは 4 回ごとに 1 つ増やし 16 個まで、特別な class は 32 回までは 1 つずつ、その後 2・4…256 個)。回ごとに shader 全体の
      生存と干渉を作り直すので、Godot の大きい compute shader は ld/st の class (r26・r27 だけ) の分けを 1 つずつ約 1000 回して、
      T880 で 1 つに約 3 分かかり `Gave up allocating registers` になっていた → 約 70 回。32 回までに割り当てが済む shader は前と同じ
      (特別な class を 3 回目からまとめると、d3d11test の GS の真似の 1 つの出力が壊れた。訳は未特定)。
  38. `0040` d3d11: driver が `indirect_temp_addr` を持たないとき (Midgard)、関数の中の配列の動的な添字を if の木に展開する
      (GL の state tracker と同じ)。Godot の D3D12 の VS (頂点番号で引く表) で `Unhandled intrinsic load_deref` だった。
  39. `0041` panfrost/midgard: `demote`・`demote_if` (D3D の discard。Midgard は helper を残せないので discard と同じ) と
      `ddx/ddy_coarse・_fine` (微分の処理は扱えたが命令の振り分けに無かった) を受ける。Godot の D3D12 の FS で `Unhandled intrinsic` だった。

- 版 kbase10 で足したもの (Hangover の調べ `docs/research/d11fmtpv`・`ddwinblt`。D3D10/11 の形式の写し・clip/cull・Map、Nine の窓の提示):
  40. `0042` d3d11: 同じ族 (同じ大きさの typeless の仲間) の形式どうしの CopyResource・CopySubresourceRegion をビットのまま写す
      (Wine の test_format_compatibility。panfrost は形式が違えば CPU の生のビットの写し)。
  41. `0043` d3d11: SV_ClipDistance・SV_CullDistance の数を合わせ、clip の平面を有効にする。
  42. `0044` d3d11: cull distance を持たない driver では SV_CullDistance を捨てる (clip だけ残す)。
  43. `0045` d3d11: vec4 にまとめる下げ (compact_arrays の無い driver) のために clip・cull の配列に gl_ClipDistance・gl_CullDistance の名前を付ける。
  44. `0046` d3d11: runtime が断る Map の種類 (資源の CPU の権限と合わないもの) を断る。
  45. `0047` d3d11: CPU の権限を持つ DEFAULT の資源は Map しない (runtime と同じ)。
  46. `0048` d3d11: DEFAULT の buffer の CPU の権限を Map の照らしのために残す。
  47. `0049` d3d11: WRITE_NO_OVERWRITE の Map は buffer だけ。
      (0046〜0049 で Wine の test_resource_access が d3d10core 88 → 0、d3d11 386 → 0 件の失敗)
  48. `0050` d3d11: 名前を付けるのは clip・cull の varying (VS の出力・FS の入力) だけにする。VS の入力 (VERT_ATTRIB_GENERIC2 = 17) を
      clip と取り違え、入力が 3 つ以上の vertex shader の作成が落ちていた (0045 の直し)。
  49. `0051` panfrost: cull distance の印 (panfrost_lower_cull_vs) を -1/1024 から -2^-64 に。負の頂点のそばの角の画素が消えていた。
      (0043〜0045・0050・0051 で Wine の test_clip_distance・test_combined_clip_and_cull_distances が 4・16 → 0 件の失敗)
  50. `0052` d3d11: GPU の timestamp のクエリが無い driver では、TIMESTAMP を CPU の時刻で、DISJOINT を 1 GHz の fence のクエリで
      (panfrost は GPU の timestamp を持つので変わらない。virgl などのため)。
  51. `0053` nine: Present の pSourceRect の範囲だけを出す (窓の形の dxwrapper (Dd7to9) は back buffer をデスクトップ全体の大きさで作り、
      描いた範囲を pSourceRect で渡す。前は全体を縮めて出していた)。
  52. `0054` panfrost: AFBC の資源の CPU の読み戻し (GetRenderTargetData など) を、CPU のキャッシュありの dma-buf (ION) の staging を通す
      (kbase の普通の BO は CPU のキャッシュが無く、読みが遅い)。`PAN_READ_CACHED=0` で前の道。
  53. `0055` panfrost: 0054 のキャッシュありの読みの staging を、GPU の写しの前と待ちの後に CPU のキャッシュを番地で掃除・無効化する
      (`util_flush_inval_range`、aarch64 は DC CIVAC)。Android 9 の Linux 4.4 の ION では `DMA_BUF_IOCTL_SYNC` の無効化が効かず、
      前に読んだ同じページの古い行を読んでいた (Wine の d3d11 の clip・cull の試験で 1 回に 1〜11 画素が消しの色のまま)。
      CPU のキャッシュ操作の無い構成ではキャッシュの無い staging のまま。
  54. `0056` panfrost: 0054 のキャッシュありの読み戻しを、既定では Nine の so (`libd3dadapter9_panfrost.so`) だけで使う。
      D3D11・D3D12 の so (`libd3d11_panfrost.so`) では、Godot の Direct3D 12 (Wine が毎コマ同じく読み戻す) が Mali-T880 で約 24 → 20 fps に落ちた
      (読み戻しそのものは速く、時間はカーネルの中に移っていた) ので、前の道を既定にする。どちらも `PAN_READ_CACHED=0/1` で切り替えられる。
      (0053〜0056 で dxwrapper の窓の Direct3D 7 の試しが Mali-T880 で約 30 → 53 fps)

- 版 kbase11 で足したもの (Hangover の調べ `docs/research/a80ninefence`・`pfkbase11`。Nine の提示の柵):
  55. `0057` nine: `PIPE_CONTEXT_PARAM_DISABLE_PRESENT_WAIT_FENCE` を最初の Present で必ず一度渡す
      (前は値が初めの偽から変わるときだけ渡したので、COPY の swapchain は一度も渡さなかった)。
  56. `0058` panfrost: kbase では、frontend が上の印を 0 で渡したとき、flush_resource でその resource を書く batch を出して書き終わりを待つ
      (kbase の dma-buf には暗黙の柵が無く、Nine の COPY の提示は GPU の書き終わりの前にバッファーを渡していた。
      Mali-T880 の窓 640x480 で 160 コマに 1〜2 コマ、前のコマの塊が残った。Wine の CPU の写しの道では 100 枚中 73 枚)。
      印を渡さない frontend (EGL の窓の道、柵をバッファーと一緒に渡す 0007) は前のまま。`PAN_KBASE_PRESENT_WAIT=0` で待たない、`=1` で印が無くても待つ。
  57. `0059` nine: COPY でも、表示のバッファーの ring に blit するコマは threadpool で柵を待ってから渡す (DISCARD と同じ)。
      次の present() の始めで前のコマの task を待つ。0058 の flush_resource の待ちでは CPU と GPU が重ならず
      窓の Direct3D 7 が約 53 → 39 fps に落ちたので、ring を通るコマはこちらの道 (約 54 fps)。ring を通らない COPY は前のまま (0058 で待つ)。
      `NINE_COPY_ASYNC=0` で前の形。
  58. `0060` nine: 0057 の印の覚えを swapchain ごとでなく device の pipe context ごとにする (同じ device の別の swapchain が
      印を変えると、COPY の swapchain が待ちを頼み直さなかった)。Reset (Resize) は Wine の提示の設定を変える前に threadpool の task を待ち、
      WASSTILLDRAWING で残ったコマを忘れる (次の Present が描く)。COPY の `D3DPRESENT_DONOTWAIT` は前のコマの task を待たずに WASSTILLDRAWING を返す。

- 版 kbase13 で足したもの
  59. `0061` nine: アプリから見える色の描画先が 1 枚で、別のバッファーに写して提示する DISCARD では、色の描画先を保持できるようにする。
      A80Pro の Hangover が `NINE_KEEP_BACK_BUFFER=1` を設定すると有効になり、紅魔郷の右 HUD が部分描画で黒く欠ける問題を防ぐ。
      提示用バッファーの回転と深度の破棄は既存の手順を使う。

## 組み方

```sh
NDK=/path/to/android-ndk-r30 LLVM=/usr/lib/llvm-22 ./build.sh [<作業の場所> [<出力の場所>]]
```

- 要るもの: Android NDK r30、LLVM 22 (llvm-config と clang の lib)、libclc 22、LLVMSPIRVLib 22 (SPIRV-LLVM-Translator)、
  meson・ninja、python3 の mako・yaml・packaging、bison・flex、patchelf、zip、git、pkg-config。
  Debian sid の deb (`llvm-22-dev libclang-22-dev libclang-cpp22-dev libclc-22-dev libllvmspirvlib-22-dev`) でそろう。
- 手順 (`build.sh`):
  1. 元の commit を取り、`patches/` を当てる。
  2. PC 用の道具 (`mesa_clc`・`vtn_bindgen2`・`panfrost_compile`) を PC の LLVM で組む (panfrost の内部のシェーダーの事前コンパイル用)。
  3. 端末用に `aarch64-linux-android28-clang` で組む (`-Dgallium-drivers=panfrost -Dplatforms= -Degl-native-platform=surfaceless -Dllvm=disabled`)。
  4. strip し、名前を `libEGL_panfrost.so`・`libgallium_panfrost.so`・`libd3dadapter9_panfrost.so`・`libd3d11_panfrost.so` に変えて
     (Hangover の Mesa と分ける) zip にする (`-Dgallium-nine=true -Dgallium-d3d11=true -Dgallium-d3d12fe=true`)。
- GitHub Actions (`.github/workflows/build.yml`) が Debian sid のコンテナーで同じ `build.sh` を流す。`v<版>` のタグでは release を作る。
- 手動の組み (`workflow_dispatch`) は、入力 `patches_ref` (非公開の patches の枝・タグ・commit、既定 main) と `version` (zip の版、空なら `config.sh`) を取り、成果物 (artifact) だけを作る。`build.sh` は環境変数 `PANFROST_VERSION` で版を上書きできる。
- kbase14 から、Nine・D3D10/11/12 の frontend は Hangover の Mesa に丸ごと合わせる patch (`0100`) を Hangover の `scripts/panfrost-sync.sh` が作り直し、この部品だけの直しをその後ろ (`0101`〜) に当てる。

## 配布の物 (release)

| 版 | zip | sha256 | 組んだ所 |
|---|---|---|---|
| [v26.3.0-kbase9](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase9) | `mesa-panfrost-kbase-26.3.0-kbase9-arm64.zip` (12,317,522 B) | `9e597d791e9640d62d688609589184b3a97cfae391d314d2b20bae288b602ab2` | GitHub Actions ([run 47867187716](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47867187716)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase10](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase10) | `mesa-panfrost-kbase-26.3.0-kbase10-arm64.zip` (12,323,859 B) | `244087aba371fa6d1574571c19fbe1e0eab48a46d3ee5fccf16d0b8a857d1971` | GitHub Actions ([run 47981923180](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47981923180)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase11](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase11) | `mesa-panfrost-kbase-26.3.0-kbase11-arm64.zip` (12,324,732 B) | `91f3057547106179656d72310ddc88954babf3e33d1147b803431b71da5237b4` | GitHub Actions ([run 48019501601](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/48019501601)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase14](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase14) | `mesa-panfrost-kbase-26.3.0-kbase14-arm64.zip` (12,386,918 B) | `7e97beee48bc765df1da2f0956efcc01ab61ad237b8461b8e4528b3dba5169a3` | GitHub Actions ([run 49070127047](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/49070127047)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase15](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase15) | `mesa-panfrost-kbase-26.3.0-kbase15-arm64.zip` (12,412,556 B) | `3a48fe8b55310dd6f67777a03fa6293b2ab09fd50de8d317b22338bf61b61b13` | GitHub Actions ([run 49392920248](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/49392920248)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase16](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase16) | `mesa-panfrost-kbase-26.3.0-kbase16-arm64.zip` (12,420,360 B) | `1b8c2c3cde09d154eb77c440386cdb711128b1cd0ea93475ab3dba3be15a9337` | GitHub Actions ([run 49435238967](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/49435238967)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase17](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase17) | `mesa-panfrost-kbase-26.3.0-kbase17-arm64.zip` (12,442,317 B) | `920e2980670d12abc7f7d916fff04af3410f01e48e10a851ff42af2363782281` | GitHub Actions ([run 49636977296](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/49636977296)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase18](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase18) | `mesa-panfrost-kbase-26.3.0-kbase18-arm64.zip` (12,450,644 B) | `c4853cc9d88d7da3583a1c61771196f99877cb5cee46fed74d6b0f8fafc7e64f` | GitHub Actions ([run 49729158718](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/49729158718)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase13](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase13) | `mesa-panfrost-kbase-26.3.0-kbase13-arm64.zip` (12,334,122 B) | `148e505739b75b77c2a5783f37a48512b70e1c93df1cb5c3e0efb3da300bfafc` | GitHub Actions ([run 48714408145](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/48714408145)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase12](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase12) | `mesa-panfrost-kbase-26.3.0-kbase12-arm64.zip` (12,333,863 B) | `9ed6113692d698bab16fddd27a8948acbfb45d10dfc59bcd44da64e26c68a30e` | GitHub Actions ([run 48321181226](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/48321181226)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase7](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase7) | `mesa-panfrost-kbase-26.3.0-kbase7-arm64.zip` (11,745,911 B) | `d520e00b89c6f105eb9912b35a8cc712ee29122f22dbfbd19dd42069b2537b5e` | GitHub Actions ([run 47756643698](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47756643698)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase6](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase6) | `mesa-panfrost-kbase-26.3.0-kbase6-arm64.zip` (11,743,689 B) | `23241a721e8440c99b445099773e735af9621dd8fa3fa5ef5b7d0467db275fa0` | GitHub Actions ([run 47718954955](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47718954955)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase5](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase5) | `mesa-panfrost-kbase-26.3.0-kbase5-arm64.zip` (11,727,035 B) | `57eddc643153466032b421640b143bcb33c352ed61e00df5e4526968e1699d26` | GitHub Actions ([run 47625134517](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47625134517)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase4](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase4) | `mesa-panfrost-kbase-26.3.0-kbase4-arm64.zip` (11,721,639 B) | `7191f888953461fa9ce90eeb2bef2683c10a9c6a2d7752801982a2d92e845874` | GitHub Actions ([run 47579588436](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47579588436)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase3](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase3) | `mesa-panfrost-kbase-26.3.0-kbase3-arm64.zip` (11,705,706 B) | `ca4cd3c72d95bdb19b8fe1c7f9d708a08cf92754675eefd5eac0a43137b5e7a3` | GitHub Actions ([run 47564099410](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47564099410)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase2](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase2) | `mesa-panfrost-kbase-26.3.0-kbase2-arm64.zip` (5,192,622 B) | `9ebd8c810384b10ced2746754fd9a8ceb644a2ea29f8efc0147c55b86965f067` | GitHub Actions ([run 47515248361](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47515248361)、Debian sid・LLVM 22.1.8・NDK r30) |
| [v26.3.0-kbase1](https://github.com/kawanakaiku/mesa-panfrost-kbase/releases/tag/v26.3.0-kbase1) | `mesa-panfrost-kbase-26.3.0-kbase1-arm64.zip` (5,183,439 B) | `9185b32149b8f87030b6e6caca79aecd9f21300358aeb78df3746991cc144cfc` | GitHub Actions ([run 47424129563](https://github.com/kawanakaiku/mesa-panfrost-kbase/actions/runs/47424129563)、Debian sid・LLVM 22.1.8・NDK r30) |

- release の zip は Actions で組んだもの (PC で組んだものは上げていない)。
- 中の so の sha256 は zip の `BUILD-INFO.txt` にある。`libEGL_panfrost.so` は組むたびに同じ (kbase1 `c00527bc…`、kbase2〜kbase5 `abecb652…`、kbase6 は `p_defines.h` を変えたので別の値、kbase7 は `1314c57c…`)。
  `libgallium_panfrost.so` は組むたびに少し違う (同じ手順の Actions の 2 回・PC で 3 通り)。Hangover は zip の sha256 で照らす。

## 使い方 (Hangover)

Hangover の「部品の追加」に `panfrost` として出る (対象の端末だけ)。入れるとアプリのデータの
`files/components/panfrost/` に置かれ、OpenGL の選びに `panfrost` が出る。
Wine の OpenGL は `WINE_EGL_LIBRARY`・`WINE_GL_LIBRARY` にこの `libEGL_panfrost.so` の絶対の道を入れて読む
(`MESA_LOADER_DRIVER_OVERRIDE=panfrost`、`MESA_KBASE_NODE=/dev/mali0`)。

## ライセンス

- この repo のスクリプト・ワークフロー・パッチ: MIT (`LICENSE`)。
- 配布の so: Mesa のライセンス (主に MIT、zip の `LICENSE-mesa.rst`)。
