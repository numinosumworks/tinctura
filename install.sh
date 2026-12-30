#!/bin/sh
# Installs Tinctura from a signed release:
#   curl -fsSL https://github.com/numinosumworks/tinctura/releases/latest/download/install.sh | sudo sh
# Options go after `sudo sh -s --`: [--version 1.2.3] [--listen ADDRESS:PORT] [--data DIR]
# It checks the signature and the checksum before anything runs. The program does the rest.
set -eu
umask 077
PATH=$PATH:/usr/sbin:/usr/bin:/sbin:/bin

releases=https://github.com/numinosumworks/tinctura/releases
protocol==https
# The public halves of the owner's key and the spare, the same as RELEASE_KEYS in src/release.blood.
key_1=
key_2=

# The same form as the errors of the program. No text here needs escaping.
stop() {
    printf '{"v":1,"ok":false,"code":"%s","cause":"%s","next":[{"action":"%s","needs":"owner"}]}\n' "$1" "$2" "$3"
    exit 2
}

has_all() {
    for feature in $2; do case " $1 " in *" $feature "*) ;; *) return 1 ;; esac; done
}

# The archive for this processor. The normal programs need features that older ones do not have.
archive_kind() {
    case $(uname -m) in
        x86_64)
            flags=$(sed -n 's/^flags[[:space:]]*: //p' /proc/cpuinfo | sed -n 1p)
            if has_all "$flags" 'avx avx2 bmi1 bmi2 f16c fma abm movbe'; then echo linux-x86_64; else echo linux-x86_64-older; fi ;;
        aarch64)
            flags=$(sed -n 's/^Features[[:space:]]*: //p' /proc/cpuinfo | sed -n 1p)
            if has_all "$flags" 'asimd aes sha2 crc32 atomics asimddp'; then echo linux-arm64; else echo linux-arm64-older; fi ;;
    esac
}

fetch() {
    curl -fsSL --proto "$protocol" --retry 2 --connect-timeout 20 --max-time 600 --max-filesize 50000000 -o "$2" "$1" 2> /dev/null ||
        stop DOWNLOAD_FAILED "Cannot download $1" 'check the internet connection and the version, then run the script again'
}

main() {
    version=
    # Everything else goes to the program, which checks it.
    count=$#
    while [ "$count" -gt 0 ]; do
        if [ "$1" = --version ]; then
            [ "$count" -ge 2 ] || stop WRONG_USE 'Use: install.sh [--version 1.2.3] [--listen ADDRESS:PORT] [--data DIR]' 'run the script again'
            version=$2
            shift 2
            count=$((count - 2))
        else
            set -- "$@" "$1"
            shift
            count=$((count - 1))
        fi
    done
    if [ -n "$version" ]; then
        printf '%s\n' "$version" | grep -Eqx '[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}' && [ "$(printf '%s' "$version" | grep -c '')" = 1 ] ||
            stop WRONG_USE 'The version is not a number such as 1.2.3' 'run the script again'
    fi

    [ "$(id -u)" = 0 ] || stop NOT_ADMINISTRATOR 'Only an administrator can install Tinctura' 'run the script with sudo'
    [ "$(uname -s)" = Linux ] && kind=$(archive_kind) && [ -n "$kind" ] ||
        stop SYSTEM_NOT_SUPPORTED 'Tinctura runs on Linux with an x86-64 or arm64 processor' 'use another server'
    [ -d /run/systemd/system ] || stop NO_SYSTEMD 'This system does not use systemd' 'use another server'
    for tool in curl tar gzip sha256sum ssh-keygen mktemp; do
        command -v "$tool" > /dev/null || stop TOOL_MISSING "The program $tool is missing" "install $tool, then run the script again"
    done

    folder=$(mktemp -d "${TMPDIR:-/tmp}/tinctura-install.XXXXXX")
    trap 'rm -rf "$folder"' EXIT
    trap 'exit 2' HUP INT TERM

    # The list says which version is the newest. All else comes from that version, so that a release
    # that is published in this moment cannot mix two of them.
    if [ -n "$version" ]; then from=$releases/download/v$version; else from=$releases/latest/download; fi
    fetch "$from/SHA256SUMS" "$folder/SHA256SUMS"
    if [ -z "$version" ]; then
        version=$(sed -n "s/^[0-9a-f]\{64\}  tinctura-\([0-9.]*\)-$kind\.tar\.gz\$/\1/p" "$folder/SHA256SUMS" | sed -n 1p)
    fi
    archive=tinctura-$version-$kind.tar.gz
    fetch "$releases/download/v$version/SHA256SUMS.sig" "$folder/SHA256SUMS.sig"

    : > "$folder/keys"
    for key in "$key_1" "$key_2"; do [ -z "$key" ] || printf 'tinctura namespaces="tinctura-release" %s\n' "$key" >> "$folder/keys"; done
    ssh-keygen -Y verify -f "$folder/keys" -I tinctura -n tinctura-release -s "$folder/SHA256SUMS.sig" < "$folder/SHA256SUMS" > /dev/null 2>&1 ||
        stop RELEASE_NOT_SIGNED 'The release has no right signature of the owner. Nothing was installed' 'tell the owner of Tinctura'

    sed -n "/^[0-9a-f]\{64\}  $archive\$/p" "$folder/SHA256SUMS" > "$folder/one"
    [ "$(grep -c '' "$folder/one")" = 1 ] ||
        stop DOWNLOAD_CHANGED "The signed list does not name $archive. Nothing was installed" 'run the script again'
    fetch "$releases/download/v$version/$archive" "$folder/$archive"
    (cd "$folder" && sha256sum -c one > /dev/null 2>&1) ||
        stop DOWNLOAD_CHANGED "The checksum of $archive is wrong. Nothing was installed" 'run the script again'

    tar -xzf "$folder/$archive" -C "$folder" tinctura
    "$folder/tinctura" version > /dev/null 2>&1 ||
        stop INSTALL_STOPPED 'The program does not run from the temporary folder, which may not allow programs. Nothing was installed' 'run the script again with a folder that allows them: sudo TMPDIR=/root sh'
    "$folder/tinctura" install "$@"
}

# The last line, so that a download that was cut runs nothing.
main "$@"
