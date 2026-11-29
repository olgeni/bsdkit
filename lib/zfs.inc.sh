# -*- mode: sh -*-

BSDKIT_ZFS_INCLUDED="yes"

# Drop ZFS read-only properties from `zfs get` output, leaving only
# settable properties on stdout. Fields are split on tabs, as `zfs get
# -H` prints them, since values and dataset names may contain spaces.
filter-properties() {
    awk -F '\t' '
BEGIN {
  read_only["available"] = 1;
  read_only["casesensitivity"] = 1;
  read_only["clones"] = 1;
  read_only["compressratio"] = 1;
  read_only["createtxg"] = 1;
  read_only["creation"] = 1;
  read_only["defer_destroy"] = 1;
  read_only["encryption"] = 1;
  read_only["encryptionroot"] = 1;
  read_only["filesystem_count"] = 1;
  read_only["guid"] = 1;
  read_only["keyformat"] = 1;
  read_only["keylocation"] = 1;
  read_only["keystatus"] = 1;
  read_only["logicalreferenced"] = 1;
  read_only["logicalused"] = 1;
  read_only["mlslabel"] = 1;
  read_only["mounted"] = 1;
  read_only["normalization"] = 1;
  read_only["objsetid"] = 1;
  read_only["origin"] = 1;
  read_only["pbkdf2iters"] = 1;
  read_only["receive_resume_token"] = 1;
  read_only["redact_snaps"] = 1;
  read_only["refcompressratio"] = 1;
  read_only["referenced"] = 1;
  read_only["snapshot_count"] = 1;
  read_only["snapshots_changed"] = 1;
  read_only["type"] = 1;
  read_only["used"] = 1;
  read_only["usedbychildren"] = 1;
  read_only["usedbydataset"] = 1;
  read_only["usedbyrefreservation"] = 1;
  read_only["usedbysnapshots"] = 1;
  read_only["userrefs"] = 1;
  read_only["utf8only"] = 1;
  read_only["version"] = 1;
  read_only["volblocksize"] = 1;
  read_only["written"] = 1;
}

{
  if (!read_only[$2]) {
    print;
  }
}
'
}

# An awk function that single-quotes a word for sh, so generated `zfs`
# commands survive values and dataset names with spaces, quotes or
# other shell metacharacters. Prepend it to an awk program that runs
# with -v q="'".
ZFS_AWK_QUOTE='
function quote(s,    r, i) {
  r = "";
  while ((i = index(s, q)) > 0) {
    r = r substr(s, 1, i - 1) q "\\" q q;
    s = substr(s, i + 1);
  }
  return q r s q;
}
'

# Read filtered `zfs get -H` output and print a `zfs inherit -S` command
# for each property, reverting it to its received value.
print-inherit-received() {
    awk -F '\t' -v q="'" "${ZFS_AWK_QUOTE}"'
{
  print "zfs inherit -S " quote($2) " " quote($1);
}
'
}

# Read filtered `zfs get -s received -H` output and print a `zfs set`
# command for each property, making the received value local. A
# mountpoint loses the /altroot prefix of a pool imported with -R
# /altroot.
print-set-received() {
    awk -F '\t' -v q="'" "${ZFS_AWK_QUOTE}"'
{
  value = $3;

  if ($2 == "mountpoint") {
    if (value == "/altroot") {
      value = "/";
    } else if (index(value, "/altroot/") == 1) {
      value = substr(value, length("/altroot") + 1);
    }
  }

  print "zfs set " quote($2 "=" value) " " quote($1);
}
'
}

# Undo a failed move of a directory onto a new dataset: destroy the
# dataset if it was created and move <directory>.orig back. Used by the
# bsdkit-zfs-migrate-* scripts.
restore-directory() {
    local _pool=$1
    local _directory=$2

    if zfs list -H -o name ${_pool}${_directory} > /dev/null 2>&1; then
        zfs destroy -r ${_pool}${_directory} || return 1
    fi

    if [ ! -e ${_directory}.orig ]; then
        return 0
    fi

    # Only an empty mount point directory may be in the way; mv would
    # otherwise move .orig into it.
    if [ -d ${_directory} ]; then
        rmdir ${_directory} || return 1
    fi

    mv ${_directory}.orig ${_directory}
}
