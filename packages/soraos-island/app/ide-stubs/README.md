# clangd stubs

`KWindowEffects`, `LayerShellQt/Shell` and `LayerShellQt/Window` are Linux-only
headers (KF6WindowSystem and layer-shell-qt) that `main.cpp` includes. They are
not available on macOS, so these minimal declarations exist solely so clangd can
type-check the island sources there. They are not referenced by `CMakeLists.txt`
and are never compiled into the package.
