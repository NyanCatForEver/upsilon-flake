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

  languageGroups ?
    if model == "n0100" then map lib.singleton availableLanguages else lib.singleton availableLanguages,

  username ? null,
  theme ? {
    src = null;
    name = null;
  },
}:

let
  simulator = platform == "simulator";

  host =
    with stdenv.hostPlatform;
    if isDarwin then
      "macos"
    else if isLinux then
      "linux"
    else
      throw "Unsupported system: ${stdenv.hostPlatform.system}";

  withBootloader = !simulator && lib.hasSuffix "-bootloader" model;
  baseModel = lib.removeSuffix "-bootloader" model;

  outDir = "output/release/${platform}/${if simulator then host else model}";
  baseOutDir = "output/release/${platform}/${baseModel}";

  languageSuffix =
    let
      unorderedEq = a: b: (lib.sort lib.lessThan a) == (lib.sort lib.lessThan b);
    in
    languages:
    lib.optionalString (
      !unorderedEq languages availableLanguages
    ) ".${lib.concatStringsSep "." languages}";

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

  variants = map ({ target, languages }: "${target}${languageSuffix languages}") (
    lib.cartesianProduct {
      target = epsilonTargets;
      languages = languageGroups;
    }
  );

  bootloaderBinaries = lib.optional withBootloader "bootloader";
  flasherBinaries = lib.optionals (!simulator) [
    "flasher.light"
    "flasher.verbose"
  ];

  mapToLines =
    text: list:
    lib.concatStringsSep "\n" (
      map (x: ''
        ${text x}
      '') list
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

  postPatch =
    let
      ifNeedsDefault = script: ''
        if [ ! -f ${theme.src}/upsilon_light.json ]; then
          ${script}
        fi
      '';
    in
    lib.optionalString (theme.src or null != null) ''
      ${ifNeedsDefault ''
        tmp=$(mktemp -d)
        mv themes/themes/local/upsilon_light{,.json} $tmp
      ''}

      rm -r themes/themes/local
      cp -r ${theme.src} themes/themes/local

      ${ifNeedsDefault ''
        mv $tmp/upsilon_light{,.json} themes/themes/local
      ''}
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

      buildBase =
        let
          make = make' [ "MODEL=${baseModel}" ];
        in
        lib.concatStringsSep "\n" [
          (make (map (target: "${target}.${format}") flasherBinaries))
          (make (map (target: "${target}.${format}") bootloaderBinaries))
        ];

      build =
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
        in
        mapToLines (
          languages:
          let
            suffix = languageSuffix languages;
          in
          make [ "EPSILON_I18N=${lib.concatStringsSep " " languages}" ]
          + lib.optionalString (suffix != "") (
            mapToLines (
              target: "mv ${outDir}/${target}.${format} ${outDir}/${target}${suffix}.${format}"
            ) epsilonTargets
          )
          + ''
            rm ${outDir}/apps/i18n.{o,cpp}
          ''
        ) languageGroups;
    in
    ''
      runHook preBuild
      ${lib.optionalString (!simulator) buildBase}
      ${build}
      runHook postBuild
    '';

  installPhase =
    if simulator then
      with stdenv.hostPlatform;
      if isDarwin then
        ''
          mkdir -p $out/{Applications,bin}
          ${mapToLines (variant: ''
            cp -r ${outDir}/${variant}.${format} $out/Applications/
            ln -s $out/Applications/${variant}.${format}/Contents/MacOS/Epsilon $out/bin/${variant}
          '') variants}
        ''
      else if isLinux then
        ''
          mkdir -p $out/bin
          ${mapToLines (variant: ''
            cp ${outDir}/${variant}.${format} $out/bin/${variant}
          '') variants}
        ''
      else
        throw "Unsupported system: ${stdenv.hostPlatform.system}"
    else
      ''
        mkdir -p $out
        ${mapToLines (variant: ''
          cp ${baseOutDir}/${variant}.${format} $out/
        '') (flasherBinaries ++ bootloaderBinaries)}
        ${mapToLines (variant: ''
          cp ${outDir}/${variant}.${format} $out/
        '') variants}
      '';

  enableParallelBuilding = true;

  meta = {
    mainProgram = "epsilon${languageSuffix (lib.head languageGroups)}";
  };
}
