export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
mkdir -p .build
flags=(-swift-version 5 -target arm64-apple-macos14.0 -sdk "$(xcrun --show-sdk-path)" -parse-as-library)
