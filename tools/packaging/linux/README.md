<!-- This directory holds the Linux packaging: .deb, .rpm and Flatpak builders for the desktop app, and .deb and .rpm builders for the server. -->

# Linux packaging

The scripts and files here repackage the Linux release tarballs; see `../README.md` for what each
one does and where the packages install Koalino. `server/` holds the server packages' systemd
units, user and settings files (#191).

The desktop entry has a `new-recording` action (#228): New recording in the launcher's right-click menu runs
`koalino --record`, which a running Koalino receives as a command.
