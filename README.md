# upsilon-flake
Nix flake for [Upsilon](https://github.com/UpsilonNumworks/Upsilon).

## Run simulator
```sh
nix run github:NyanCatForEver/upsilon-flake#simulator
```

## Build simulator
```sh
nix build github:NyanCatForEver/upsilon-flake#simulator
```

The built executable will be in ``result/bin/``:
```sh
$ ls result/bin/
epsilon
```

## Build device firmware
```sh
nix build github:NyanCatForEver/upsilon-flake#device-n0110-bootloader
```

The built firmware will be in ``result/``:
```sh
$ ls result/
bootloader.bin  epsilon.onboarding.A.bin  epsilon.onboarding.B.bin  flasher.light.bin  flasher.verbose.bin
bootloader.dfu  epsilon.onboarding.A.dfu  epsilon.onboarding.B.dfu  flasher.light.dfu  flasher.verbose.dfu
```

Replace ``n0110-bootloader`` with one of these, depending on your calculator model:
```
n0100
n0110
n0110-bootloader (recommended)
n0115-bootloader
```

## Enter a build environment
```sh
nix develop github:NyanCatForEver/upsilon-flake
```

## Use Omega instead of Upsilon
Append this argument to ``nix build`` / ``nix run`` / ``nix develop`` commands: ``--override-input upsilon git+https://github.com/Omega-Numworks/Omega?submodules=1``

## Use a local repo
Append one of these arguments to ``nix build`` / ``nix run`` / ``nix develop`` commands: ``--override-input upsilon git+file:/path/to/repo?submodules=1`` or ``--override-input upsilon path:/path/to/repo``
