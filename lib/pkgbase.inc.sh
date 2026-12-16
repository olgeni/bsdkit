# -*- mode: sh -*-

BSDKIT_PKGBASE_INCLUDED="yes"

: ${BSDKIT_PKGBASE_REPO_FILE:="/usr/local/etc/pkg/repos/FreeBSD.conf"}
: ${BSDKIT_PKGBASE_SITE:="pkg+https://pkg.FreeBSD.org"}

get-pkgbase-abi() {
    # Build the pkg ABI for a target version, e.g. 15.1 -> FreeBSD:15:amd64
    #
    # The architecture field is taken from the running (or target) system
    # rather than constructed, because pkg's arch names do not always match
    # uname's (arm64 -> aarch64).

    local _version=$1
    local _destdir=${2:-}
    _destdir=${_destdir%/}

    local _major=${_version%%.*}

    local -a _pkg
    _pkg=(pkg)

    if [ -n "${_destdir}" ]; then
        _pkg=(pkg -r ${_destdir})
    fi

    local _abi=$(${_pkg[@]} config ABI) || return 1
    local _arch=${_abi##*:}

    echo "FreeBSD:${_major}:${_arch}"
}

get-pkgbase-repo-url() {
    # 15.1 -> pkg+https://pkg.FreeBSD.org/FreeBSD:15:amd64/base_release_1
    #
    # The ABI is written out literally rather than left as ${ABI}, and the
    # minor as base_release_N rather than ${VERSION_MINOR}, so the repository
    # is pinned to the target release instead of silently following whatever
    # the running system happens to be.

    local _version=$1
    local _destdir=${2:-}

    local _minor=${_version#*.}
    local _abi=$(get-pkgbase-abi ${_version} ${_destdir}) || return 1

    echo "${BSDKIT_PKGBASE_SITE}/${_abi}/base_release_${_minor}"
}

get-pkgbase-fingerprints() {
    # Print the fingerprints directory that verifies base packages for a
    # major version, as seen from inside destdir: pkgbase-N where the
    # release ships one (15 and later), the ports keys otherwise (14).

    local _major=$1
    local _destdir=${2:-}
    _destdir=${_destdir%/}

    if [ -d "${_destdir}/usr/share/keys/pkgbase-${_major}" ]; then
        echo "/usr/share/keys/pkgbase-${_major}"
    elif [ -d "${_destdir}/usr/share/keys/pkg" ]; then
        echo "/usr/share/keys/pkg"
    else
        return 1
    fi
}

set-pkgbase-repo-url() {
    # Point the FreeBSD-base repository at a given URL, editing the existing
    # configuration file in place. Other repository blocks are preserved
    # byte-for-byte, and keys inside the FreeBSD-base block other than url
    # and enabled are kept.
    #
    # An empty URL means the stock repository: the block is reduced to
    # "enabled: yes" (plus any key bsdkit does not manage), and url,
    # fingerprints, mirror_type and signature_type come from
    # /etc/pkg/FreeBSD.conf. That file belongs to the base system and
    # follows it across upgrades. Only for files pkg merges with
    # /etc/pkg: a directory passed with -R needs the full block.

    local _file=$1
    local _url=$2
    local _major=$3

    # FreeBSD 15 and later sign the base repositories with their own
    # per-major keys. 14.x has no such directory and signs base packages
    # with the ports keys, so callers targeting 14 pass the path here.
    local _fingerprints=${4:-/usr/share/keys/pkgbase-${_major}}

    if [ ! -f "${_file}" ] && [ -z "${_url}" ]; then
        mkdir -p "${_file:h}"

        cat > "${_file}" << EOF
FreeBSD-base: {
    enabled: yes
}
EOF
        return 0
    fi

    if [ ! -f "${_file}" ]; then
        mkdir -p "${_file:h}"

        cat > "${_file}" << EOF
FreeBSD-base: {
    mirror_type: "srv",
    signature_type: "fingerprints",
    fingerprints: "${_fingerprints}",
    url: "${_url}",
    enabled: yes
}
EOF
        return 0
    fi

    local _tmpfile=$(mktemp -t bsdkit-pkgbase.XXXXXX)

    awk -v url="${_url}" -v fingerprints="${_fingerprints}" '
        function flush_block(   i, n, entries, entry, key) {
            printf "FreeBSD-base: {\n"

            n = split(buffer, entries, /[,\n]/)

            for (i = 1; i <= n; i++) {
                entry = entries[i]
                gsub(/^[ \t]+|[ \t]+$/, "", entry)

                if (entry == "")
                    continue

                key = entry
                sub(/[ \t]*:.*$/, "", key)
                gsub(/"/, "", key)

                # url, enabled and fingerprints are all derived from the
                # target release, so they are regenerated rather than
                # carried over from whatever the file said before.
                if (key == "url" || key == "enabled" || key == "fingerprints")
                    continue

                if (url == "" && (key == "mirror_type" || key == "signature_type"))
                    continue

                seen_key[key] = 1
                printf "    %s,\n", entry
            }

            if (url == "") {
                printf "    enabled: yes\n"
                printf "}\n"
                return
            }

            # The block must be self-contained: when pkg is pointed at a
            # repository directory with -R it does not merge with
            # /etc/pkg/FreeBSD.conf, so any key omitted here is simply lost.
            # Dropping signature_type/fingerprints would silently disable
            # signature verification.
            if (!("mirror_type" in seen_key))
                printf "    mirror_type: \"srv\",\n"

            if (!("signature_type" in seen_key))
                printf "    signature_type: \"fingerprints\",\n"

            printf "    fingerprints: \"%s\",\n", fingerprints

            printf "    url: \"%s\",\n", url
            printf "    enabled: yes\n"
            printf "}\n"
        }

        !inblock && !done && $0 ~ /^[ \t]*"?FreeBSD-base"?[ \t]*:/ {
            inblock = 1
            depth = 0
            seen = 0
            first = 1
            buffer = ""
        }

        inblock {
            opens = gsub(/\{/, "{")
            closes = gsub(/\}/, "}")

            depth += opens - closes

            if (opens > 0)
                seen = 1

            line = $0

            # On the opening line, drop everything up to and including the
            # brace, so the block name is not mistaken for a preserved entry.
            if (first) {
                sub(/^[^{]*\{/, "", line)
                first = 0
            }

            if (seen && depth <= 0) {
                sub(/\}[^}]*$/, "", line)
                buffer = buffer "\n" line

                flush_block()

                inblock = 0
                done = 1
                next
            }

            buffer = buffer "\n" line
            next
        }

        { print }

        END {
            if (!done) {
                buffer = ""
                flush_block()
            }
        }
    ' "${_file}" > ${_tmpfile} || { rm -f ${_tmpfile}; return 1 }

    if ! cmp -s ${_tmpfile} "${_file}"; then
        cat ${_tmpfile} > "${_file}"
    fi

    rm -f ${_tmpfile}
}

pkgbase-repo-fields() {
    # Read "pkg -vv" on stdin and print the FreeBSD-base url, fingerprints
    # and enabled ("yes" or "no"), one per line. Nothing when pkg does not
    # list the repository, which it does when no file gives it a url.
    awk '
        /^Repositories:/ { inrepos = 1; next }
        inrepos && $1 == "FreeBSD-base:" { inblock = 1; next }
        inblock && $1 == "}" { exit }
        inblock && ($1 == "url" || $1 == "fingerprints" || $1 == "enabled") {
            value = $0
            sub(/^[^:]*:[ \t]*/, "", value)
            sub(/,[ \t]*$/, "", value)
            gsub(/"/, "", value)
            field[$1] = value
        }
        END {
            if ("url" in field)
                printf "%s\n%s\n%s\n", field["url"], field["fingerprints"], field["enabled"]
        }
    '
}

point-pkgbase-repo() {
    # Point FreeBSD-base at url in file, the overlay pkg merges with
    # /etc/pkg/FreeBSD.conf: reduced to "enabled: yes" when url and
    # fingerprints are what the stock file gives, pinned otherwise.
    # The rest of the arguments are the pkg command for the target,
    # such as "pkg -c /jail".

    local _file=$1
    local _url=$2
    local _major=$3
    local _fingerprints=$4
    shift 4

    local -a _stock
    _stock=( "${(@f)$("$@" -o REPOS_DIR=/etc/pkg/ -vv 2> /dev/null | pkgbase-repo-fields)}" ) || _stock=()

    if [ ${#_stock[@]} -ge 2 ] && [ "${_stock[1]}" = "${_url}" ] && [ "${_stock[2]}" = "${_fingerprints}" ]; then
        set-pkgbase-repo-url "${_file}" "" ${_major}
    else
        set-pkgbase-repo-url "${_file}" "${_url}" ${_major} "${_fingerprints}"
    fi
}

mounted-dataset() {
    # Print the ZFS dataset mounted at a path, if any.
    zfs list -H -o mounted,mountpoint,name 2> /dev/null \
        | awk -v m="$1" '$1 == "yes" && $2 == m && !n++ { print $3 }' || true
}

separate-src-filesystem() {
    # True if the running system's /usr/src is a filesystem of its own
    # outside the root dataset and its children: a boot environment does
    # not clone it, and the root's recursive snapshot does not cover it.
    is-mount-point /usr/src || return 1

    local _root_dataset=$(mounted-dataset /)
    local _src_dataset=$(mounted-dataset /usr/src)

    [ -z "${_root_dataset}" ] || [ -z "${_src_dataset}" ] || [[ ${_src_dataset} != ${_root_dataset}/* ]]
}

src-tree-state() {
    # Report what /usr/src under root holds:
    #   packaged  - FreeBSD-src is installed: pkg keeps it up to date
    #   vcs       - a git or svn checkout, not for the packages to touch
    #   shared    - a nullfs mount (a jail given the host's tree), which
    #               belongs to whoever shares it
    #   unmanaged - a source tree no package owns (src.txz, an old copy)
    #   absent    - no source tree
    # The rest of the arguments are the pkg command for the root, such as
    # "pkg -c /mnt".

    local _root=${1%/}
    shift

    local _srcdir=${_root}/usr/src

    if "$@" info -e FreeBSD-src > /dev/null 2>&1; then
        echo "packaged"
    elif [ -e ${_srcdir}/.git ] || [ -e ${_srcdir}/.svn ]; then
        echo "vcs"
    elif [ "$(mount -p | awk -v d="${_srcdir}" '$2 == d { t = $3 } END { print t }')" = "nullfs" ]; then
        echo "shared"
    elif [ -f ${_srcdir}/Makefile ]; then
        echo "unmanaged"
    else
        echo "absent"
    fi
}

remove-unowned-src() {
    # Delete the files under root/usr/src that no package owns, once the
    # src packages are installed over an older tree: files dropped since
    # that release, and local changes that were only ever tests. The paths
    # removed go to list, one per line. Directories left empty go too,
    # unless a package owns them. The rest of the arguments are the pkg
    # command for the root.

    setopt localoptions pipefail

    local _root=${1%/}
    local _list=$2
    shift 2

    local _srcdir=${_root}/usr/src

    if [ ! -d ${_srcdir} ]; then
        : > ${_list}
        return 0
    fi

    local _owned=$(mktemp -t bsdkit-src.XXXXXX)

    {
        "$@" query -a '%Fp' && "$@" query -a '%D'
    } | awk 'index($0, "/usr/src/") == 1' | LC_ALL=C sort -u > ${_owned} || { rm -f ${_owned}; return 1 }

    # An empty or partial answer from pkg would make the whole tree look
    # unowned.
    if ! grep -qx /usr/src/Makefile ${_owned}; then
        rm -f ${_owned}
        : > ${_list}
        return 1
    fi

    # find does not follow symlinks, so every path is a real one beneath
    # the tree. One path per line: a name with a newline in it would split
    # into a line that names another file. -xdev keeps both walks on the
    # filesystem of the tree: whatever is mounted inside it (a nullfs in a
    # jail, a dataset of its own) is not the src packages' to clean up.
    find ${_srcdir} -xdev \( -type f -o -type l \) ! -path $'*\n*' \
        | sed -e "s|^${_root}||" | LC_ALL=C sort -u \
        | LC_ALL=C comm -23 - ${_owned} > ${_list} || { rm -f ${_owned}; return 1 }

    local _file

    while IFS= read -r _file; do
        rm -f "${_root}${_file}" || { rm -f ${_owned}; return 1 }
    done < ${_list}

    # Deepest first, so a parent is tried after its children are gone;
    # rmdir refuses the ones that still hold something.
    find ${_srcdir} -xdev -mindepth 1 -type d ! -path $'*\n*' \
        | sed -e "s|^${_root}||" | LC_ALL=C sort -u \
        | LC_ALL=C comm -23 - ${_owned} | LC_ALL=C sort -r \
        | while IFS= read -r _file; do
            rmdir "${_root}${_file}" 2> /dev/null || true
        done

    rm -f ${_owned}
}
