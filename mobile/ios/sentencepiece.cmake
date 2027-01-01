# The SentencePiece CLI expects a helper from ios-cmake. We use CMake's
# built-in toolchain and build only the library, so skip CLI bundle IDs.
function(set_xcode_property)
endfunction()
