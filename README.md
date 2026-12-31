# qubes-packages

Signed packages for Qubes OS, for Qubes Update: [Fata Morgana](https://github.com/arkenoi/fata-morgana)
and [Liteqube](https://github.com/arkenoi/liteqube). **Nothing is published yet.**

| | |
|---|---|
| `shared/make.sh` | makes `arkenoi-qubes-repo`, the package that knows this repository's address and key: a deb for Debian templates, an rpm for dom0 |
| `key-qube.sh` | in dom0: makes the qube without a network that has the key, and signs there |
| `first-release.sh` | in dom0, once: the key, `arkenoi-qubes-repo` with it, and the first signed packages, in one go |
| `sign.sh` | runs in that qube: signs new packages, checks the ones that are there, writes the lists |
| `publish.sh` | in a qube with a network: brings the result to GitHub, and what is there back |
| `add.sh` | in dom0 of whoever wants our packages: adds the repository to a template and to dom0 |
| `test/run.sh` | all of it with a throwaway key, in containers with Debian and Fedora |

A release:

    publish.sh get SITE                       # what is published now; not the first time
    key-qube.sh sign QUBE NEW-PACKAGES SITE   # in dom0; asks first
    publish.sh put SITE.signed-NUMBER

**In a template.** apt stops all updates when one of its servers does not
answer. So `arkenoi-qubes-repo` fetches and checks our lists itself, each time
before apt refreshes its own, and apt only sees what is in
`/var/lib/arkenoi-qubes-repo`. If anything fails, our packages stay as they were
and Debian's updates go on.

**In dom0.** Each rpm is signed. rpm has to know the key before the repository is
there, since Qubes throws away all of dom0's updates when one of them has an
unknown key; the package refuses to install otherwise.
