#!/bin/sh

set -e -u -o pipefail

mkdir -p /root/.ssh

echo 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMNPW7mEm47dypwLebwlbfshn3lyslAS8p6zktyIieX2' >> /root/.ssh/authorized_keys

mkdir -p /usr/local/etc/pkg/repos/

cat << EOF > /usr/local/etc/pkg/repos/FreeBSD.conf
FreeBSD: {
    enabled: no
}
FreeBSD-ports: {
    enabled: no
}
FreeBSD-ports-kmods: {
    enabled: no
}
FreeBSD-base: {
    enabled: no
}
EOF

# Same key as keys/pkg-repo.pub, inlined because bsdkit is not cloned yet.
mkdir -p /usr/local/etc/pkg/keys/

cat << EOF > /usr/local/etc/pkg/keys/bsdkit.pub
-----BEGIN PUBLIC KEY-----
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEA4ggiUZbEU94rTuHPwsGf
KutgR+CzhndQTfX+FWIrGsmJPUF0+4jKSb8UBtQmGwTj4TBwWC03e0gYFkxjrMfR
6lyQHDCrv4T4CXzLpgx0rUp7aLk9V83WGOwR7VJOJ1OYox5yUo7W7AHnTbScceze
ty/bEnadhc3u3k4h+vNZleIuh+Q4Mz96Fd0+2FVhpobH+IDmsi5dlbJk3p0NpI3x
q0isrLaVy/x2qYDS5Jd5khL8JlhJxGUDSTnKXwPwzhc1zre4gwqsEPLMdME+0FlV
JXq72UNaO1FN+YL6xSJlfz5sSJIa4Gugn5SuGcbBcBd7NFrkATrdSYQfTPVbVVaG
l7Lpk1KZLrF+vptIlZJqySQamZ0AX1hXNXsGDHQ/2CiVvpt4CLWNH5184d6loF0r
55pMWnkKFc/JXLKePN0KMx1BobrkG0iwFcX3QMKFlvx+xxtGSGpfJ5E2Z7vrbTrj
zPNMQbLOMD+oAN1LRHzpKtDLsTKYq6c4yMbra0S2rHX2hue8UAcrVOSaxMMXW2xa
mfpPjuZqwtTDQWZKCvCknp/AMhK6FAxlIFAttkHo9PJLRsSlJpJsM0bz7HNd4h6z
LtEk0BCKaNCHLOlZeEGh9Am5YdGLn38SXs6GTU32MsPGM+dgFruC6tGYb1krlLZ1
6d6afgckuUJJJoroXH20r+UCAwEAAQ==
-----END PUBLIC KEY-----
EOF

cat << EOF > /usr/local/etc/pkg/repos/bsdkit.conf
bsdkit: {
    url: "https://hub.olgeni.com/FreeBSD/packages-\${ABI}-default-nox11",
    signature_type: "pubkey",
    pubkey: "/usr/local/etc/pkg/keys/bsdkit.pub"
}
EOF

pkg update --force

pkg install --yes zsh git

/usr/local/bin/git clone https://gitlab.com/olgeni/bsdkit.git/ /usr/local/bsdkit

ln -s /usr/local/bsdkit/bsdkit /usr/local/sbin/bsdkit

/usr/local/sbin/bsdkit configure
