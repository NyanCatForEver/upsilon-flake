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

  src,

  platform ? "simulator",
  model ? null,
  flavor ? if platform == "simulator" then null else "onboarding",

  languageGroups ?
    if model == "n0100" then map lib.singleton availableLanguages else lib.singleton availableLanguages,

  username ? null,
  theme ? {
    src = null;
    name = null;
  },
}:

let
  upsilon = lib.hasInfix "UPSILON_VERSION" (builtins.readFile "${src}/build/config.mak");
  simulator = platform == "simulator";

  host =
    with stdenv.hostPlatform;
    if isDarwin then
      "macos"
    else if isLinux then
      "linux"
    else
      throw "Unsupported system: ${stdenv.hostPlatform.system}";

  formats =
    if simulator then
      lib.singleton (if host == "macos" then "app" else "bin")
    else
      [
        "bin"
        "dfu"
      ];

  withBootloader = !simulator && lib.hasSuffix "-bootloader" model;
  bootModel = lib.removeSuffix "-bootloader" model;

  outDir = "output/release/${platform}/${if simulator then host else model}";
  bootOutDir = "output/release/${platform}/${bootModel}";

  languageSuffix =
    let
      unorderedEq = a: b: (lib.sort lib.lessThan a) == (lib.sort lib.lessThan b);
    in
    languages:
    lib.optionalString (
      !unorderedEq languages availableLanguages
    ) ".${lib.concatStringsSep "." languages}";

  baseEpsilonTargets =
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

  epsilonTargets = map ({ target, format }: "${target}.${format}") (
    lib.cartesianProduct {
      target = baseEpsilonTargets;
      format = formats;
    }
  );

  bootloaderTargets = lib.optionals withBootloader (map (format: "bootloader.${format}") formats);
  flasherTargets = lib.optionals (!simulator) (
    map ({ target, format }: "${target}.${format}") (
      lib.cartesianProduct {
        target = (lib.singleton "flasher.light") ++ (lib.optional upsilon "flasher.verbose");
        format = formats;
      }
    )
  );

  files =
    map
      (
        {
          target,
          languages,
          format,
        }:
        "${target}${languageSuffix languages}.${format}"
      )
      (
        lib.cartesianProduct {
          target = baseEpsilonTargets;
          languages = languageGroups;
          format = formats;
        }
      );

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
  version = src.shortRev or src.dirtyShortRev or "dirty";
  inherit src;

  postPatch =
    let
      defaultTheme = if upsilon then "upsilon_light" else "omega_light";
      ifNeedsDefault = script: ''
        if [ ! -f ${theme.src}/${defaultTheme}.json ]; then
          ${script}
        fi
      '';
    in
    lib.optionalString ((theme.src or null) != null) ''
      ${ifNeedsDefault ''
        tmp=$(mktemp -d)
        mv themes/themes/local/${defaultTheme}{,.json} $tmp
      ''}

      rm -r themes/themes/local
      cp -r ${theme.src} themes/themes/local

      ${ifNeedsDefault ''
        chmod u+w themes/themes/local
        mv $tmp/${defaultTheme}{,.json} themes/themes/local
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

      buildBoot =
        let
          make = make' [ "MODEL=${bootModel}" ];
        in
        lib.concatStringsSep "\n" [
          (make flasherTargets)
          (make bootloaderTargets)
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
            );
        in
        mapToLines (
          languages:
          let
            suffix = languageSuffix languages;
          in
          make [ "EPSILON_I18N=${lib.concatStringsSep " " languages}" ] epsilonTargets
          + lib.optionalString (suffix != "") (
            mapToLines (
              baseTarget:
              mapToLines (
                format: "mv ${outDir}/${baseTarget}.${format} ${outDir}/${baseTarget}${suffix}.${format}"
              ) formats
            ) baseEpsilonTargets
          )
          + ''
            rm ${outDir}/apps/i18n.{o,cpp}
          ''
        ) languageGroups;
    in
    ''
      runHook preBuild
      ${lib.optionalString (!simulator) buildBoot}
      ${build}
      runHook postBuild
    '';

  installPhase =
    if simulator then
      with stdenv.hostPlatform;
      if isDarwin then
        ''
          mkdir -p $out/{Applications,bin}
          ${mapToLines (file: ''
            cp -r ${outDir}/${file} $out/Applications/
            ln -s $out/Applications/${file}/Contents/MacOS/Epsilon $out/bin/${lib.removeSuffix ".app" file}
          '') files}
        ''
      else if isLinux then
        ''
          mkdir -p $out/bin
          ${mapToLines (file: "cp ${outDir}/${file} $out/bin/${lib.removeSuffix ".bin" file}") files}
        ''
      else
        throw "Unsupported system: ${stdenv.hostPlatform.system}"
    else
      ''
        mkdir -p $out
        ${mapToLines (file: "cp ${bootOutDir}/${file} $out/") (flasherTargets ++ bootloaderTargets)}
        ${mapToLines (file: "cp ${outDir}/${file} $out/") files}
      '';

  enableParallelBuilding = true;

  meta = {
    mainProgram = "${lib.head baseEpsilonTargets}${languageSuffix (lib.head languageGroups)}";
  };
}
