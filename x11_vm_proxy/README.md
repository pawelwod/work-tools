# X11 GUI w VM LXD

Uruchamianie aplikacji graficznych z VM Ubuntu na pulpicie hosta przez proxy `socat`.

## Uwagi

- Port `6010` odpowiada display `:10`.
- Dostęp do proxy jest ograniczony do IP VM.
- Nie jest używany mechanizm `ssh -X`.
- Konfiguracja zakłada sesję X11 na hoście. Wayland wymaga osobnej weryfikacji XWayland i Xauthority.
- W razie problemów z uruchamianiem aplikacji sprawdź zmienne środowiskowe: `DISPLAY`, `XAUTHORITY` oraz `GDK_BACKEND`. Szczególnie istotne jest `GDK_BACKEND=x11`.

## Wymagania

**Host:** Ubuntu z sesją X11, `openssh-client`, `socat`, `xauth`.

```bash
sudo apt install openssh-client socat xauth
```

**VM:** Ubuntu, SSH, `xauth`, `x11-apps`.

```bash
sudo apt install openssh-server xauth x11-apps
```

## Konfiguracja hosta

W `~/.ssh/config`:

```sshconfig
Host sandbox-vm-gui.local
    HostName 10.207.182.110
    User ubuntu
    HostKeyAlias sandbox-vm-gui.local
    PermitLocalCommand yes
    LocalCommand x11-proxy-start.sh "%n" "%r"
```

Umieść `x11-proxy-start.sh` w `PATH` i nadaj mu uprawnienia:

```bash
chmod +x ~/bin/x11-proxy-start.sh
```

Dostosuj parametry X11 w skrypcie:

```bash
PORT=6010
XDISPLAY=:0
AUTH="/run/user/1000/gdm/Xauthority"
XSOCKET="/tmp/.X11-unix/X0"
```

## Konfiguracja VM

Skrypt automatycznie kopiuje do katalogu domowego VM:

- `.Xauthority` – uwierzytelnianie X11,
- `.bash_aliases` – zmienne środowiskowe `DISPLAY`, `XAUTHORITY` i `GDK_BACKEND`.

## Uruchamianie

Połącz się z VM:

```bash
ssh sandbox-vm-gui.local
```

Proxy uruchomi się automatycznie. Test:

```bash
xclock
```
