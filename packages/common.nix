{pkgs}: let
  inherit (pkgs.stdenv) isLinux;
in {
  profiles = rec {
    # Essential CLI tools - always installed on all machines including Pi
    corePackages = with pkgs;
      [
        ansible
        bat
        btop
        curl
        eza
        fd
        figlet
        gh
        git
        gitleaks
        grove
        jq
        jrnl
        jujutsu
        lazyjj
        less
        markdown-oxide # LSP for notes
        marksman # LSP for notes
        pike
        presenterm
        ripgrep
        slides
        tick
        tree
        unzip
        vivid
        watch
        wen
        wget
        which
      ]
      ++ pkgs.lib.optionals isLinux [
        helix # Darwin installs at system level
        vault # Darwin installs at system level
      ]
      ++ pkgs.lib.optionals (!isLinux) [
        # GNU `timeout` alone, unprefixed — vetinari runs every gate under it and
        # macOS ships none. Not all of coreutils: GNU `date` would shadow the BSD
        # one, and review.fish relies on BSD `date -v`.
        (pkgs.runCommand "gnu-timeout" {} ''
          mkdir -p $out/bin
          ln -s ${pkgs.coreutils}/bin/timeout $out/bin/timeout
        '')
      ];

    # Development tools - compilers, LSPs, formatters
    devPackages = with pkgs;
      [
        bash-language-server
        mosh
        nixd
        clang-tools
        delve
        devbox
        devenv
        go
        golangci-lint
        golangci-lint-langserver
        gopls
        gotools
        lldb_20
        gnumake
        alejandra # the Nix formatter this repo uses — don't install competing formatters
        nodejs_24
        openssl
        openssl.dev
        pandoc
        pkg-config
        prettier
        python3
        python312Packages.pdf2docx
        rustup
        sccache # shared rustc cache; see RUSTC_WRAPPER in home-manager/base.nix
        typst
        uv
        zig
        zls
      ]
      ++ pkgs.lib.optionals isLinux [
        # Linux needs a C compiler in the profile — rustup/cargo, pkg-config,
        # and gnumake all need a `cc` to link against. macOS gets one from the
        # Xcode Command Line Tools instead, so gcc there was pure duplication.
        gcc
        pkgs.libgcc # Linux only
        # CLI clients only — the docker daemon comes from the distro
        # (apt/systemd), not Home Manager, which can't manage services as root
        docker
        docker-compose
      ];

    # Heavy/specialized - resource-intensive packages
    heavyPackages = with pkgs; [
      asciinema # terminal-session recorder (.cast)
      exiftool
      imagemagick
      # notebook server + python kernel; lowPrio because its bundled python
      # env collides with python3 in devPackages (plain python3 wins on PATH)
      (lib.lowPrio jupyter)
      pngcheck
      pngcrush
      pngquant
    ];

    # Convenience: full = everything (default behavior for workstations)
    fullPackages =
      corePackages
      ++ devPackages
      ++ heavyPackages;
  };
}
