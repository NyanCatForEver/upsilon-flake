let
  availableLanguages = [
    "en"
    "fr"
    "nl"
    "pt"
    "it"
    "de"
    "es"
    "hu"
  ];
in
{
  lib,
  stdenv,

  gcc-arm-embedded-13,
  pkg-config,
  python3,
  freetype,

  libpng,
  libjpeg,
  libX11,
  libxext,

  version,
  src,

  platform ? "simulator",
  model ? null,
  flavor ? if platform == "simulator" then null else "onboarding",
  format ?
    if platform == "simulator" then
      with stdenv.hostPlatform;
      if isDarwin then
        "app"
      else if isLinux then
        "bin"
      else
        throw "Unsupported system: ${stdenv.hostPlatform.system}"
    else
      "dfu",

  languages ?
    if model == "n0100" then map lib.singleton availableLanguages else lib.singleton availableLanguages,

  username ? null,
  theme ? {
    src = null;
    name = null;
  },
}:

let
  simulator = platform == "simulator";

  withBootloader = !simulator && lib.hasSuffix "-bootloader" model;
  baseModel = lib.removeSuffix "-bootloader" model;

  langSuffix =
    let
      unorderedEq = a: b: (lib.sort lib.lessThan a) == (lib.sort lib.lessThan b);
    in
    langs:
    lib.optionalString (!unorderedEq langs availableLanguages) ".${lib.concatStringsSep "." langs}";

  epsilonTargets =
    let
      target = "epsilon" + lib.optionalString (flavor != null) ".${flavor}";
    in
    if withBootloader then
      [
        "${target}.A"
        "${target}.B"
      ]
    else
      [ target ];

  bootloaderBinaries = lib.optional withBootloader "bootloader.${format}";
  flasherBinaries = lib.optionals (!simulator) (
    map (target: "${target}.${format}") [
      "flasher.light"
      "flasher.verbose"
    ]
  );
in
stdenv.mkDerivation {
  pname = lib.concatStringsSep "-" (
    [
      "upsilon"
      platform
    ]
    ++ lib.optional (!simulator) model
  );

  inherit version src;

  postPatch = lib.optionalString (theme.src or null != null) ''
    local_themes="themes/themes/local"

    if [ ! -f ${theme.src}/upsilon_light.json ]; then
      tmp=$(mktemp -d)
      mv $local_themes/upsilon_light{,.json} $tmp
    fi

    rm -r $local_themes
    cp -r ${theme.src} themes/themes/local

    if [ ! -f ${theme.src}/upsilon_light.json ]; then
      chmod u+w $local_themes
      chmod -R u+w $local_themes/upsilon_light || true
      rm -r $local_themes/upsilon_light{,.json} || true
      mv $tmp/upsilon_light{,.json} $local_themes
    fi
  '';

  nativeBuildInputs = [
    gcc-arm-embedded-13
    pkg-config
    python3
    freetype
  ];

  buildInputs = lib.optionals simulator [
    libpng
    libjpeg
    libX11
    libxext
  ];

  buildPhase =
    let
      make' =
        flags: targets:
        lib.optionalString (targets != [ ]) ''
          make -j$NIX_BUILD_CORES $makeFlags "''${makeFlagsArray[@]}" PLATFORM=${platform} ${lib.escapeShellArgs flags} ${lib.escapeShellArgs targets}
        '';
    in
    ''
      runHook preBuild
    ''
    + (
      let
        make = make' [ "MODEL=${baseModel}" ];
      in
      lib.optionalString (!simulator) (
        lib.concatStringsSep "\n" [
          (make flasherBinaries)
          (make bootloaderBinaries)
        ]
      )
    )
    + (
      let
        make =
          flags:
          make' (
            lib.optional (!simulator) "MODEL=${model}"
            ++ lib.optional (username != null) "OMEGA_USERNAME=${username}"
            ++ lib.singleton "THEME_REPO=local"
            ++ lib.optional (theme.name != null) "THEME_NAME=${theme.name}"
            ++ flags
          ) (map (target: "${target}.${format}") epsilonTargets);
        subdir =
          if simulator then
            with stdenv.hostPlatform;
            if isDarwin then
              "macos"
            else if isLinux then
              "linux"
            else
              throw "Unsupported system: ${stdenv.hostPlatform.system}"
          else
            model;
      in
      lib.concatStringsSep "\n" (
        map (
          langs:
          let
            suffix = langSuffix langs;
          in
          make [ "EPSILON_I18N=${lib.concatStringsSep " " langs}" ]
          + lib.optionalString (suffix != "") (
            lib.concatStringsSep "\n" (
              map (target: ''
                mv output/release/${platform}/${subdir}/${target}.${format} output/release/${platform}/${subdir}/${target}${suffix}.${format}
              '') epsilonTargets
            )
          )
          + ''
            rm output/release/${platform}/${subdir}/apps/i18n.{o,cpp}
          ''
        ) languages
      )
    )
    + ''
      runHook postBuild
    '';

  installPhase =
    if simulator then
      with stdenv.hostPlatform;
      if isDarwin then
        ''
          mkdir -p $out/{Applications,bin}
        ''
        + lib.concatStringsSep "\n" (
          map (
            langs:
            let
              suffix = langSuffix langs;
            in
            lib.concatStringsSep "\n" (
              map (target: ''
                cp -r output/release/simulator/macos/${target}${suffix}.${format} $out/Applications/
                ln -s $out/Applications/${target}${suffix}.${format}/Contents/MacOS/Epsilon $out/bin/${target}${suffix}
              '') epsilonTargets
            )
          ) languages
        )
      else if isLinux then
        ''
          mkdir -p $out/bin
        ''
        + lib.concatStringsSep "\n" (
          map (
            langs:
            let
              suffix = langSuffix langs;
            in
            lib.concatStringsSep "\n" (
              map (target: ''
                cp output/release/simulator/linux/${target}${suffix}.${format} $out/bin/${target}${suffix}
              '') epsilonTargets
            )
          ) languages
        )
      else
        throw "Unsupported system: ${stdenv.hostPlatform.system}"
    else
      ''
        mkdir -p $out
      ''
      + lib.concatStringsSep "\n" (
        map (file: "cp output/release/${platform}/${file} $out/") (
          map (file: "${model}/${file}") (
            map (target: "${target}.${format}") (
              lib.concatMap (
                target:
                map (
                  langs:
                  let
                    suffix = langSuffix langs;
                  in
                  "${target}${suffix}"
                ) languages
              ) epsilonTargets
            )
          )
          ++ (map (file: "${baseModel}/${file}") (flasherBinaries ++ bootloaderBinaries))
        )
      );

  enableParallelBuilding = true;

  meta = {
    mainProgram = "epsilon${langSuffix (lib.head languages)}";
  };
}
