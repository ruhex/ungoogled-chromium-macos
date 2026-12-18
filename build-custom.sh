#!/usr/bin/env bash

set -euxo pipefail

# Custom privacy build script for ungoogled-chromium-macos (Apple Silicon)
# Reuses official tarball download (-d), applies custom_patches/, and signs ad-hoc.

_root_dir="$(dirname "$(greadlink -f "$0")")"
_download_cache="$_root_dir/build/download_cache"
_src_dir="$_root_dir/build/src"
_main_repo="$_root_dir/ungoogled-chromium"

_arch="arm64"
_skip_prepare=false
_sdk_path=""

while getopts ':ds:h' OPTION; do
  case "$OPTION" in
    s)
      _sdk_path="$OPTARG"
      ;;
    d)
      _skip_prepare=true
      ;;
    h)
      echo "Usage: $0 [-d] [-s SDK_PATH] [arm64|x86_64]"
      echo "  -d             Skip source unpack/patching (incremental rebuild)"
      echo "  -s SDK_PATH    Use a specific macOS SDK path"
      exit 0
      ;;
    *)
      echo "Usage: $0 [-d] [-s SDK_PATH] [arm64|x86_64]" >&2
      exit 1
      ;;
  esac
done

shift "$(($OPTIND -1))"
_arch=${1:-arm64}

# Auto-select MacOSX26.5.sdk if default SDK uses arm64e.x1 TBD targets incompatible with LLVM 23 lld
if [[ -z "$_sdk_path" ]]; then
  _default_sdk="$(xcrun --show-sdk-path 2>/dev/null || true)"
  if [[ -n "$_default_sdk" ]] && grep -q "arm64e\.x1" "$_default_sdk/usr/lib/libSystem.tbd" 2>/dev/null; then
    for _candidate in \
      /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
      /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk \
      /Library/Developer/CommandLineTools/SDKs/MacOSX15*.sdk; do
      if [[ -f "$_candidate/SDKSettings.json" ]] && ! grep -q "arm64e\.x1" "$_candidate/usr/lib/libSystem.tbd" 2>/dev/null; then
        _sdk_path="$(greadlink -f "$_candidate")"
        break
      fi
    done
  fi
fi

if [[ -n "$_sdk_path" ]]; then
  export SDKROOT="$_sdk_path"
fi

if ! $_skip_prepare; then
  rm -rf "$_src_dir/out" || true
  mkdir -p "$_download_cache" "$_src_dir"

  # 1. Download & unpack Chromium lite tarball
  python3 "$_root_dir/retrieve_and_unpack_resource.py" -d -g "$_arch"

  mkdir -p "$_src_dir/out/Default"

  # 2. Prune binaries, apply upstream + macOS + custom privacy patches, domain substitution
  python3 "$_main_repo/utils/prune_binaries.py" "$_src_dir" "$_main_repo/pruning.list"
  python3 "$_main_repo/utils/patches.py" apply "$_src_dir" \
    "$_main_repo/patches" \
    "$_root_dir/patches" \
    "$_root_dir/custom_patches"
  python3 "$_main_repo/utils/domain_substitution.py" apply \
    -r "$_main_repo/domain_regex.list" \
    -f "$_main_repo/domain_substitution.list" \
    "$_src_dir"

  # 3. Unpack platform-specific LLVM/Rust/Node toolchain AFTER pruning
  mkdir -p "$_src_dir/third_party/llvm-build/Release+Asserts"
  mkdir -p "$_src_dir/third_party/rust-toolchain/bin"
  python3 "$_root_dir/retrieve_and_unpack_resource.py" -p "$_arch"
fi

mkdir -p "$_src_dir/out/Default"

# 4. Generate args.gn with custom local overrides
cat "$_main_repo/flags.gn" "$_root_dir/flags.macos.gn" "$_root_dir/flags.custom.gn" > "$_src_dir/out/Default/args.gn"
if [[ -n "$_sdk_path" ]]; then
  mkdir -p "$_src_dir/out/Default/sdk"
  ln -sfn "$_sdk_path" "$_src_dir/out/Default/sdk/selected_macos_sdk"
  echo 'mac_sdk_path = "//out/Default/sdk/selected_macos_sdk"' >> "$_src_dir/out/Default/args.gn"
fi
if [[ "$_arch" == "arm64" ]]; then
  echo 'target_cpu = "arm64"' >> "$_src_dir/out/Default/args.gn"
else
  echo 'target_cpu = "x64"' >> "$_src_dir/out/Default/args.gn"
fi

cd "$_src_dir"

# 5. Fix ESBuild
_esbuild_version="$(/opt/homebrew/bin/esbuild --version)"
_esbuild_module="$_root_dir/build/esbuild-node/node_modules/esbuild"
if [[ ! -f "$_esbuild_module/package.json" ]] || \
    [[ "$(node -p 'require(process.argv[1]).version' "$_esbuild_module/package.json")" != "$_esbuild_version" ]]; then
  npm install --prefix "$_root_dir/build/esbuild-node" --no-save --package-lock=false --no-bin-links --ignore-scripts --omit=optional --no-audit --no-fund "esbuild@$_esbuild_version"
fi
rm -rf third_party/devtools-frontend/src/node_modules/esbuild
ln -s "$_esbuild_module" third_party/devtools-frontend/src/node_modules/esbuild

# 6. Bootstrap GN, Rust bindgen, and Crubit
if [[ ! -x out/Default/gn ]]; then
  CXX=clang++ ./tools/gn/bootstrap/bootstrap.py -o out/Default/gn --skip-generate-buildfiles
fi
if [[ ! -x third_party/rust-toolchain/bin/bindgen ]]; then
  ./tools/rust/build_bindgen.py --skip-test
fi
if [[ ! -x third_party/rust-toolchain/crubit/bin/cc_bindings_from_rs ]]; then
  "$_root_dir/build_crubit.sh"
fi

# 7. Configure and compile Chromium (chrome target only for speed & disk savings)
./out/Default/gn gen out/Default --fail-on-unused-args
ninja -C out/Default chrome

# 8. Ad-hoc sign and package into DMG
MACOS_AD_HOC_SIGNING=1 CHROMIUM_SRC_DIR="$_src_dir" "$_root_dir/sign_and_package_app.sh"
