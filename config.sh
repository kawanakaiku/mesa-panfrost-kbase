# 組む元と版。build.sh とワークフローが読む。
# 元: JimVulkan/mali-panfrost (Mesa 26.3.0-devel に kbase (Arm の Mali の公式カーネルドライバー) の層を足した移植、MIT)
MESA_REPO=https://github.com/JimVulkan/mali-panfrost
MESA_COMMIT=8af067e0a48a977334838c97f4a992bbfa100f69
# 配布の版 (タグは v$VERSION)。パッチや組み方を変えたら末尾の数を上げる
VERSION=26.3.0-kbase12
# Android の API (emutls。Android 9 から読める)
ANDROID_API=28
