# Sourced alongside compiler/macos/tools.sh by the Linux builders.
# Compile and reproduce the capacity-only step before using it. Preserve
# both the intermediate source and image in the build directory.
build_bridge() {
    echo 'Rebuilding the larger bootstrap compiler with B2' >&2
    cp "$1" "$work/b2"
    check_product "$b2_hash" b2
    chmod 700 "$work/b2"
    sed -f compiler/c/bridge.sed compiler/b.apace > "$work/bridge.apace"
    check_product 8bf2f5affdcc778b73e9fcae15f8fcfdf135d63e69029a11f2f7a031de6d4963 bridge.apace
    compile "$work/b2" "$work/bridge.apace" "$work/bridge"
    check_product f82b4e5c6be1fa602bd939fe288b9eaa862fa210e6b7f134d0d59a58aecab112 bridge
    chmod 700 "$work/bridge"
    compile "$work/bridge" "$work/bridge.apace" "$work/rebuilt"
    cmp "$work/bridge" "$work/rebuilt" >&2
    rm "$work/rebuilt"
}
