{
  description = "CrowdSec Cloudflare bouncer with per-zone Worker request limit settings";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      # https://github.com/crowdsecurity/cs-cloudflare-worker-bouncer/pull/136
      rev = "879986b325f6c34c510a7c5a0b8f99ba47d9063f";
    in
    {
      packages = nixpkgs.lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          bouncer =
            target:
            target.buildGoModule {
              pname = "crowdsec-cloudflare-worker-bouncer";
              version = rev;
              src = pkgs.fetchzip {
                name = rev;
                url = "https://codeload.github.com/crowdsecurity/cs-cloudflare-worker-bouncer/tar.gz/${rev}";
                extension = "tar.gz";
                hash = "sha256-fKKGPlZpx3iDhkShQQ7LdOTUy5BwxX4vK/U3Cqqd3Rg=";
              };
              vendorHash = "sha256-pH5aMXfsTP3C7jsE2lmU9b4DqzhTXwJeZjTsOEE4v2c=";
              env.CGO_ENABLED = 0;
              subPackages = [ "." ];
              preBuild = ''
                export HOME="$TMPDIR"
              '';
              ldflags = [
                "-s"
                "-w"
                "-linkmode=internal"
                "-X github.com/crowdsecurity/go-cs-lib/version.Version=h8s"
                "-X github.com/crowdsecurity/go-cs-lib/version.Tag=${rev}"
              ];
              # buildGoModule populates vendor during configure.
              postConfigure = ''
                chmod u+w vendor/github.com/cloudflare/cloudflare-go{,/workers.go,/workers_routes.go}
                patch -p1 --fuzz=0 < ${./fail-open.patch}
                cp ${./fail_open_test.go} pkg/cloudflare/fail_open_test.go
              '';
              checkPhase = ''
                go test ./pkg/...
              '';
              postInstall = ''
                ${pkgs.file}/bin/file "$out/bin/$pname" | grep 'statically linked'
              '';
            };
        in
        {
          amd64 = bouncer pkgs.pkgsCross.gnu64;
          arm64 = bouncer pkgs.pkgsCross.aarch64-multiplatform;
          ca = pkgs.cacert;
        }
      );
    };
}
