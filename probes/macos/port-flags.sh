# port-flags.sh: compiler flags of the Mac port for the checks in this folder; sourced, sets R, B, P (tools/macos/paths.sh), E and FLAGS
. "$(dirname "${BASH_SOURCE[0]}")/../../tools/macos/paths.sh"; E=$P/External
[ -d "$E/lua" ] || { echo "The outside libraries are missing: run tools/macos/build-native.sh first" >&2; exit 1; }
FLAGS=(-xc++ -std=c++23 -arch arm64 -mmacosx-version-min=14.0 -fms-extensions -fdeclspec -ferror-limit=0 -Wno-everything
  -D_LIBCPP_ABI_VARIANT_INDEX_TYPE_OPTIMIZATION -D_UNICODE -DUNICODE -DENABLE_UI -DENABLE_SDL -DNS_STATIC_LIBRARY -DNDEBUG -DOSI_EOCAPP
  -DBG3SE_MACOS -DGLM_FORCE_ALIGNED_GENTYPES -D_MSC_EXTENSIONS -DIMGUI_DISABLE_OBSOLETE_FUNCTIONS -DLUA_USE_MACOSX
  -isystem "$E/glm" -isystem "$E/NoesisGUI-NativeSDK-win-3.1.7-Indie/Include" -isystem "$E/rapidjson/include" -isystem "$E/SDL/include" -isystem "$E/imgui"
  -isystem "$E/lua/src" -isystem "$E/optick/src" -isystem "$E/protobuf/src" -isystem "$E/protobuf-build/_deps/absl-src"
  -isystem "$E/protobuf/third_party/utf8_range" -isystem "$B/prism/generated/include" -isystem "$R/external/prism/include"
  -I "$P/macos/compat" -I "$P/BG3Extender" -I "$P" -I "$P/macos")
